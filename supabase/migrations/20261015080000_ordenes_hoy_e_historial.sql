-- =====================================================================
-- 2.3 · Órdenes de hoy e historial (fila 2.3 del plan de la fase 2 del
-- dueño, decidida por él; docs/10 «Fase 2 del dueño», docs/03 «Cambios de
-- 2.3» y docs/02).
--
-- Hasta aquí Panel → Órdenes no filtraba por fecha y «Ver órdenes más
-- antiguas» servía de historial, de 50 en 50, a todo el que tenía
-- orders.view. Desde aquí:
--   · Órdenes muestra lo de HOY (el día de Órdenes: de Quito, y cambia a
--     las 06:00, no a medianoche), lo de días anteriores que sigue abierto
--     (en cocina o sin pagar) y las reservas que vienen.
--   · El historial completo es un permiso nuevo, orders.history («Ver el
--     historial de órdenes»), y lo hace cumplir la BASE: con orders.view y
--     sin orders.history el personal solo LEE eso de su sucursal (el pedido
--     y sus tablas hijas); con orders.history, todos los de su sucursal. El
--     dueño ve todo, como antes. Lo tienen el dueño y el rol Contabilidad;
--     Encargado de caja y Empleado no.
--
--   1) El permiso en el catálogo y en el rol Contabilidad.
--   2) orders.state_changed_at: cuándo cambió por última vez el estado, el
--      cobro o la forma de pago. Sin ella la base rechazaría cobrar o cerrar
--      un pedido abierto de ayer: Postgres exige que la fila nueva de un
--      UPDATE siga cumpliendo la policy de lectura de quien la cambia
--      (docs/03, «Cambios de 2.3»).
--   3) orders_day_start(t) y order_visible_without_history(o): la regla, en
--      un solo lugar. La usan las policies y Panel → Órdenes (como columna
--      calculada de PostgREST), así la pantalla y la base no se separan.
--   4) Índices para que esa regla no recorra todos los pedidos.
--   5) Las policies de lectura de orders, order_items, order_events y
--      order_delivery: las vigentes de G03 (20261012150100; ninguna
--      migración posterior las redefinió) más la regla nueva.
--   6) De paso: el seguimiento viejo, track_orders (v1), sale de la API.
--
-- Lo que NO cambia: las funciones que suman pedidos (Finanzas, Marketing,
-- Contabilidad, Caja, create_order…) son SECURITY DEFINER y piden sus
-- propios permisos, así que no pasan por estas policies; el cliente sigue
-- viendo todos sus pedidos; la policy de UPDATE, el guardián del personal
-- (orders_staff_guard) y los demás triggers siguen iguales. El seguimiento
-- por enlace (track_orders_v2) tampoco pasa por la regla: responde a quien
-- tenga el uuid del pedido, sin permiso ni límite de antigüedad (docs/03).
-- Idempotente y no destructiva: no borra ni reescribe filas (la columna
-- nueva nace vacía y cuenta desde aquí).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) El permiso «Ver el historial de órdenes»
-- ---------------------------------------------------------------------
insert into public.permissions (key, area, sort_order) values ('orders.history', 'orders', 30)
on conflict (key) do nothing;
-- Decisión del dueño: además de él (que tiene todo), Contabilidad. Al
-- sumarlo, el disparador de G03b avisa en vivo a quienes tienen el rol.
insert into public.role_permissions (role_id, permission_key)
select r.id, 'orders.history' from public.roles r where r.system_key = 'accounting'
on conflict do nothing;

-- ---------------------------------------------------------------------
-- 2) orders.state_changed_at y su disparador
-- ---------------------------------------------------------------------
alter table public.orders add column if not exists state_changed_at timestamptz;
comment on column public.orders.state_changed_at is
  '2.3: cuándo cambió por última vez status, payment_status o payment_method (lo fija el disparador trg_orders_state_changed_at; el dueño puede corregirla). NULL = no cambió desde que se creó o desde la migración 20261015080000. Un pedido de días anteriores que cambió hoy sigue a la vista del personal sin orders.history hasta que cambia el día de Órdenes (las 06:00 de Quito, orders_day_start).';

-- Corre como quien hace el cambio (no necesita leer nada). Su nombre ordena
-- los disparadores BEFORE UPDATE de orders, que Postgres dispara por orden
-- alfabético: va DESPUÉS de trg_orders_staff_guard («staff» < «state»), así
-- el guardián compara lo que mandó el personal (si el personal intenta
-- escribir esta columna, el guardián lo rechaza) y no el valor que se pone
-- aquí. Si se cambia el nombre, que siga después del guardián.
create or replace function public.orders_state_changed_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- El dueño puede fijarla a mano (corregir un dato o sembrar la
  -- demostración con su fecha real); nadie más.
  if new.state_changed_at is distinct from old.state_changed_at then
    if public.is_admin() then
      return new;
    end if;
  end if;
  if new.status is distinct from old.status
     or new.payment_status is distinct from old.payment_status
     or new.payment_method is distinct from old.payment_method then
    new.state_changed_at := now();
  else
    new.state_changed_at := old.state_changed_at;
  end if;
  return new;
end $$;
revoke all on function public.orders_state_changed_at() from public, anon, authenticated;

drop trigger if exists trg_orders_state_changed_at on public.orders;
create trigger trg_orders_state_changed_at
  before update on public.orders
  for each row execute function public.orders_state_changed_at();

-- ---------------------------------------------------------------------
-- 3) La regla: hoy, abierto o reserva que viene
-- ---------------------------------------------------------------------
-- Estas dos funciones NO llevan «set search_path» a propósito, y no es un
-- descuido de la regla S4 (que es para las SECURITY DEFINER):
--   · Postgres no puede incrustar (inline) una función SQL con SET; sin
--     incrustar, la regla cuesta una llamada por fila. Medido en la base
--     local con 92 800 pedidos: 622 ms con SET y 93 ms incrustada; e
--     incrustada, el planificador usa los índices de abajo (BitmapOr) y
--     Órdenes lee solo los pedidos que muestra.
--   · Son SECURITY INVOKER: corren con los permisos de quien consulta, no
--     dan nada que no tenga.
--   · No dependen del search_path de la sesión: cada operador va como
--     operator(pg_catalog.…), cada función con su esquema y cada valor con
--     su tipo public.…, así que se leen igual con cualquier search_path.
-- authenticated conserva EXECUTE porque las evalúan las policies con su
-- rol (igual que permission_branches); anon no lee pedidos.

-- El día de Órdenes que contiene el instante p_at, como el instante en que
-- empieza: las 00:00 de Quito del día de (p_at − 6 horas). Es decir, el día
-- de Órdenes cambia a las 06:00, no a medianoche: hasta las 05:59 sigue a la
-- vista todo lo de ayer, y el turno de la noche puede corregir (revertir un
-- cobro, reactivar, cancelar) lo que cerró antes de las 00:00. Con el corte
-- a medianoche, a las 00:10 la base escondía al personal un pedido cerrado a
-- las 23:50 y su cambio no llegaba (revisión de 2.3). Las 6 horas son el
-- cambio de día (ORDERS_DAY_CHANGE_HOUR en lib/admin-orders-pure.ts; una
-- unitaria las compara). Ecuador continental no tiene horario de verano.
-- Recibe la hora para poder probar los bordes (verificar-ordenes-historial
-- .sql §1); la regla le pasa now(). IMMUTABLE: solo usa timezone y
-- date_trunc sobre timestamp sin zona, que lo son.
create or replace function public.orders_day_start(p_at timestamptz)
returns timestamptz
language sql
immutable
as $$
  select pg_catalog.timezone('America/Guayaquil',
           pg_catalog.date_trunc('day',
             pg_catalog.timezone('America/Guayaquil', p_at)
               operator(pg_catalog.-) '6 hours'::pg_catalog.interval))
$$;
revoke all on function public.orders_day_start(timestamptz) from public, anon;
grant execute on function public.orders_day_start(timestamptz) to authenticated;

-- ¿Ve este pedido quien tiene orders.view pero no orders.history? Sí si:
--   · se creó o cambió (state_changed_at) en el día de Órdenes de ahora;
--   · sigue abierto: no está cancelado y sigue en cocina (nueva, preparando,
--     en camino o listo para retirar) o sin pagar. Es la misma «activa» de
--     Panel → Órdenes (KITCHEN_OPEN y ACTIVE_OR en lib/admin-orders*.ts);
--   · es una reserva para hoy o para después, en cualquier estado (también
--     cancelada: el personal puede contestar «¿sigue en pie mi reserva?»).
-- Toma la fila entera para servir también de columna calculada de
-- PostgREST: Panel → Órdenes filtra con order_visible_without_history=eq.true.
-- Siempre responde true o false, nunca NULL (state_changed_at puede faltar).
create or replace function public.order_visible_without_history(o public.orders)
returns boolean
language sql
stable
as $$
  select o.created_at operator(pg_catalog.>=) public.orders_day_start(pg_catalog.now())
      or (o.state_changed_at is not null
          and o.state_changed_at operator(pg_catalog.>=) public.orders_day_start(pg_catalog.now()))
      or (o.status operator(pg_catalog.<>) 'cancelada'::public.order_status
          and (o.status operator(pg_catalog.=) any
                 ('{nueva,preparando,motorizado,retirada}'::public.order_status[])
               or o.payment_status operator(pg_catalog.<>) 'pagada'::public.payment_status))
      or (o.order_type operator(pg_catalog.=) 'reserva'::public.order_type
          and o.reservation_at operator(pg_catalog.>=) public.orders_day_start(pg_catalog.now()))
$$;
revoke all on function public.order_visible_without_history(public.orders) from public, anon;
grant execute on function public.order_visible_without_history(public.orders) to authenticated;

-- ---------------------------------------------------------------------
-- 4) Índices: uno por cada brazo de la regla que no tenía
-- ---------------------------------------------------------------------
-- created_at ya tiene orders_created_at_idx. Con estos tres, la regla se
-- resuelve con índices y no recorre el historial entero cada vez que
-- Órdenes se refresca. Tabla chica: se crean sin CONCURRENTLY.
create index if not exists orders_state_changed_at_idx
  on public.orders (state_changed_at) where state_changed_at is not null;
create index if not exists orders_open_created_idx
  on public.orders (created_at desc)
  where status <> 'cancelada'
    and (status in ('nueva', 'preparando', 'motorizado', 'retirada')
         or payment_status <> 'pagada');
create index if not exists orders_reservation_at_idx
  on public.orders (reservation_at) where order_type = 'reserva';

-- ---------------------------------------------------------------------
-- 5) Policies de lectura: las de G03 más la regla
-- ---------------------------------------------------------------------
-- Las hijas repiten la condición del pedido a la vista de todos (además de
-- que la subconsulta sobre orders ya pasa por la policy de orders), para
-- que quien revise una policy vea la regla entera. orders.history sin
-- orders.view también lee (es «ver el historial»), y lee la fila ENTERA:
-- que Gerencia → Órdenes no liste teléfono, dirección ni factura es cosa de
-- la pantalla, no de esta policy (docs/03). order_item_modifiers no cambia:
-- su policy pregunta por la fila de order_items, que ya pasa por esta regla.
drop policy if exists orders_select_own_admin_or_staff on public.orders;
create policy orders_select_own_admin_or_staff on public.orders for select to authenticated
  using (customer_id = (select auth.uid())
         or (select public.is_admin())
         or branch_id = any ((select public.permission_branches('orders.history'))::uuid[])
         or (branch_id = any ((select public.permission_branches('orders.view'))::uuid[])
             and public.order_visible_without_history(orders)));

drop policy if exists order_items_select_own_admin_or_staff on public.order_items;
create policy order_items_select_own_admin_or_staff on public.order_items for select to authenticated
  using ((select public.is_admin())
         or exists (select 1 from public.orders o
                     where o.id = order_items.order_id
                       and (o.customer_id = (select auth.uid())
                            or o.branch_id = any ((select public.permission_branches('orders.history'))::uuid[])
                            or (o.branch_id = any ((select public.permission_branches('orders.view'))::uuid[])
                                and public.order_visible_without_history(o)))));

drop policy if exists order_events_select_admin_or_staff on public.order_events;
create policy order_events_select_admin_or_staff on public.order_events for select to authenticated
  using ((select public.is_admin())
         or exists (select 1 from public.orders o
                     where o.id = order_events.order_id
                       and (o.branch_id = any ((select public.permission_branches('orders.history'))::uuid[])
                            or (o.branch_id = any ((select public.permission_branches('orders.view'))::uuid[])
                                and public.order_visible_without_history(o)))));

drop policy if exists order_delivery_staff_select on public.order_delivery;
create policy order_delivery_staff_select on public.order_delivery for select to authenticated
  using (exists (select 1 from public.orders o
                  where o.id = order_delivery.order_id
                    and (o.branch_id = any ((select public.permission_branches('orders.history'))::uuid[])
                         or (o.branch_id = any ((select public.permission_branches('orders.view'))::uuid[])
                             and public.order_visible_without_history(o)))));

-- ---------------------------------------------------------------------
-- 6) De paso: el seguimiento viejo (track_orders, v1) sale de la API
-- ---------------------------------------------------------------------
-- La web usa track_orders_v2 desde H06b y ya nada llama a la v1, que
-- devuelve lo mismo por uuid sin distinguir el límite de «no existe»
-- (scripts/funciones-publicas.json decía «se retira cuando ningún
-- navegador la use»). Revisión de 2.3: se le quita EXECUTE; la función
-- queda, así que volver atrás es un grant.
revoke execute on function public.track_orders(uuid[]) from public, anon, authenticated;
