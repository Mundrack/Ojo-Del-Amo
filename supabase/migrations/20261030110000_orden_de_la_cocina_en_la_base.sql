-- =====================================================================
-- El orden de la cocina en la base y la revisión de los platos (D52 y D95;
-- F-263 y F-267; 30-oct).
--
-- F-263 (sonda revision-2026-10-29/sondas/ordenes-estados-concurrencia-1):
-- con orders.update_status, o con la sesión del dueño, un PATCH de `status`
-- saltaba pasos (nueva → entregado), ponía estados de otro tipo (una mesa
-- «en camino») o retrocedía (entregado → retirada, que dejaba correr
-- close_not_picked_up dos veces). orders_action_guard v10 solo frenaba
-- cancelar, volver a «nueva», volver a «preparando» desde entregado, listo
-- o en camino, y reactivar lo cerrado; el orden por tipo vivía solo en el
-- navegador (nextKitchen, components/admin/order-card/order-card-meta.ts).
--
-- 1) order_kitchen_next(p_status, p_type) · el paso siguiente de la cocina
--    por tipo, la tabla de la tarjeta como un solo literal JSON (la unitaria
--    tests/unit/orden-de-la-cocina.test.ts lo compara celda a celda con
--    nextKitchen). Sin EXECUTE para public ni anon; sí para authenticated,
--    porque la llama orders_action_guard, que es SECURITY INVOKER y en el
--    PATCH corre como authenticated (como order_has_invoice).
-- 2) orders_action_guard v11 · la v10 (20261028017000) con un bloque más,
--    después de la regla de «Volver a la cocina» (F-46): por la API, un
--    cambio de estado que no sea el paso siguiente de su tipo da P0001 con
--    un texto para el personal. Las reglas de la v10 siguen igual y van
--    antes (sus 42501 no cambian). Las RPC SECURITY DEFINER y service_role
--    no pasan por el guardián: cada una tiene su motivo y su bitácora. El
--    disparador trg_orders_action_guard no cambia (las mismas columnas).
--
-- F-267 (sonda ordenes-estados-concurrencia-6): la precondición del PATCH
-- de la tarjeta (`.eq("status", from)`) solo mira el estado. Una mesa en
-- «preparando» a la que otra pantalla le acaba de agregar un plato (F-247),
-- una cortesía o un rehacer sigue en «preparando», y una pantalla vieja la
-- marcaba «Entregada» con el plato nuevo sin preparar.
--
-- 3) orders.items_revision · sube cada vez que cambia lo que la cocina
--    prepara de un pedido: una línea nueva o cambiada en order_items (salvo
--    lo que es solo dinero: lo pagado por el anticipo, el precio y el
--    subtotal), o un plato rehecho, una cortesía o un plato quitado en
--    order_adjustments. La tarjeta la manda en la precondición
--    (`.eq("items_revision", la que vio)`): si cambió, 0 filas, el aviso de
--    siempre y la recarga. Nadie la escribe por la API: authenticated solo
--    cambia `status` (D51), así que nace sin privilegio de UPDATE.
-- 4) orders_items_revision_bump() · el disparador (SECURITY DEFINER,
--    interno) de AFTER INSERT OR UPDATE ON order_items y AFTER INSERT ON
--    order_adjustments, una sola regla para todas las RPC que cambian
--    platos, sin tocar ninguna. Sin DELETE a propósito: ninguna función
--    borra líneas ni ajustes de un pedido (invariante 12 de docs/03: quitar
--    un plato lo deja «quitada»); solo se van con el pedido entero, al
--    borrarlo con service_role o SQL, y entonces no hay pantalla que avisar.
--
-- Idempotente (create or replace, add column if not exists, drop trigger
-- if exists + create trigger) y no destructiva: no cambia datos (la columna
-- nace en 0) ni privilegios de tabla. Se revierte con una migración nueva
-- que vuelva a la v10 de orders_action_guard, borre order_kitchen_next, los
-- dos disparadores y orders_items_revision_bump (la columna puede quedar).
-- Pruebas: scripts/sql/verificar-columnas-protegidas.sql §8 y §9 y
-- tests/unit/orden-de-la-cocina.test.ts.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) La tabla del paso siguiente (la de la tarjeta)
-- ---------------------------------------------------------------------
-- STABLE y no IMMUTABLE: el cast entre el enum y el texto (enum_in, enum_out)
-- es STABLE en Postgres.
create or replace function public.order_kitchen_next(p_status public.order_status, p_type public.order_type)
returns public.order_status
language sql
stable
set search_path = public
as $$
  select coalesce(t -> p_status::text ->> p_type::text, t -> p_status::text ->> '*')::public.order_status
    from (select '{"nueva":{"*":"preparando"},"preparando":{"restaurante":"entregado","reserva":"entregado","para_llevar":"retirada","domicilio":"motorizado"},"retirada":{"*":"entregado"},"motorizado":{"*":"entregado"}}'::jsonb as t) j;
$$;

revoke all on function public.order_kitchen_next(public.order_status, public.order_type) from public, anon;
grant execute on function public.order_kitchen_next(public.order_status, public.order_type) to authenticated;

comment on function public.order_kitchen_next(public.order_status, public.order_type) is
  'D52 (F-263, 30-oct): el paso siguiente de la cocina por tipo de pedido, la misma tabla de nextKitchen (components/admin/order-card/order-card-meta.ts): nueva → preparando; preparando → entregado en mesa y reserva, → retirada en para llevar, → motorizado en domicilio; retirada y motorizado → entregado; de entregado y cancelada, ninguno (null). La unitaria orden-de-la-cocina.test.ts compara las dos. La exige orders_action_guard (SECURITY INVOKER) a quien cambia el estado por la API, por eso authenticated la ejecuta; no lee datos.';

-- ---------------------------------------------------------------------
-- 2) El guardián del PATCH: la cocina avanza en orden
-- ---------------------------------------------------------------------
create or replace function public.orders_action_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  -- D52 (F-263): cómo ve el personal cada estado y cada tipo, para el mensaje.
  c_labels constant jsonb := '{"nueva": "Nueva", "preparando": "Preparando", "motorizado": "En camino", "retirada": "Lista para retirar", "entregado": "Entregada"}';
  c_types  constant jsonb := '{"restaurante": "en mesa", "para_llevar": "para llevar", "domicilio": "a domicilio", "reserva": "de reserva"}';
  v_next   public.order_status;
begin
  if current_user <> 'authenticated' then
    return new;
  end if;
  -- La clave de idempotencia (DR42) la pone create_order al crear el pedido;
  -- después no cambia.
  if new.client_ref is distinct from old.client_ref then
    raise exception 'La referencia del pedido no cambia después de crearlo.' using errcode = '42501';
  end if;
  -- 6.1 B: la cuenta de la reserva la pone create_order; después no cambia.
  if new.reservation_account_id is distinct from old.reservation_account_id then
    raise exception 'La cuenta de la reserva de un pedido no cambia.' using errcode = '42501';
  end if;
  if old.status = 'cancelada' and new.status is distinct from 'cancelada'
     and old.reservation_account_id is not null
     and exists (select 1 from public.reservation_accounts a
                   join public.reservations r on r.id = a.reservation_id
                  where a.id = old.reservation_account_id and r.status <> 'abierta') then
    -- F-219: tampoco la de una reserva cerrada (su anticipo ya se devolvió o retuvo).
    raise exception 'Esta cuenta es de una reserva que ya no está abierta: no se reactiva.' using errcode = '42501';
  end if;
  -- F-18: ninguna semilla queda exenta; todo lo de abajo vale también para
  -- el dueño.
  -- 3.5 (P4): cancelar pide el motivo y la contraseña (cancel_order o
  -- void_order); también al dueño (R35). La columna de la cancelación no se
  -- cambia a mano.
  if new.status = 'cancelada' and old.status is distinct from 'cancelada' then
    raise exception 'Cancelar pide el motivo y la contraseña: usa «Cancelar pedido».'
      using errcode = '42501';
  end if;
  if new.cancel_kind is distinct from old.cancel_kind
     or new.cancel_reason_code is distinct from old.cancel_reason_code
     or new.cancelled_by is distinct from old.cancelled_by then
    raise exception 'La cancelación solo la registra «Cancelar pedido».'
      using errcode = '42501';
  end if;
  -- Revisión de B6.7 (F-101): la cuenta de una reserva que se juntó con otra
  -- no se reactiva: sus platos ya están en la otra cuenta.
  if old.status = 'cancelada' and new.status is distinct from 'cancelada'
     and old.cancel_reason_code is not distinct from 'account_merged' then
    raise exception 'Esta cuenta se juntó con otra de la reserva: no se reactiva (sus platos están en la otra cuenta).'
      using errcode = '42501';
  end if;
  -- Un pedido anulado o con el dinero devuelto no se reactiva: se crea otro.
  if old.status = 'cancelada' and new.status is distinct from 'cancelada'
     and (old.cancel_kind = 'void' or old.payment_status = 'reembolsada') then
    raise exception 'Un pedido anulado o con el dinero devuelto no se reactiva: crea un pedido nuevo.'
      using errcode = '42501';
  end if;
  -- P4c: deshacer una cancelación vale los primeros 30 minutos; después el
  -- stock y las cuentas de ese rato ya se movieron: un pedido nuevo.
  if old.status = 'cancelada' and new.status is distinct from 'cancelada'
     and old.state_changed_at < now() - interval '30 minutes' then
    raise exception 'Pasaron más de 30 minutos desde que se canceló: crea un pedido nuevo.'
      using errcode = '42501';
  end if;
  -- Revisión de P4: la cocina no «des-empieza». Por la API un pedido no vuelve
  -- a «nueva» (salvo deshacer una cancelación).
  if new.status = 'nueva' and old.status not in ('nueva', 'cancelada') then
    raise exception 'Un pedido que la cocina ya empezó no vuelve a «Nueva».' using errcode = '42501';
  end if;
  -- F-46 (B6.6, Q-B6.4): volver a la cocina un pedido entregado, listo o en
  -- camino pide el motivo: «Volver a la cocina» (reopen_order), no un PATCH.
  if new.status = 'preparando' and old.status in ('entregado', 'retirada', 'motorizado') then
    raise exception 'Volver un pedido a la cocina pide el motivo: usa «Más» → «Volver a la cocina».'
      using errcode = '42501';
  end if;
  -- D52 (F-263): por la API la cocina avanza solo al paso que la tarjeta
  -- ofrece para su tipo (order_kitchen_next, la misma tabla que nextKitchen
  -- del panel). Cancelar, volver a la cocina, despachar y «No retirado» van
  -- por sus RPC (las reglas de arriba dicen cuál); deshacer una cancelación
  -- lo decide order_status_guard. Es P0001 y no 42501: no falta un permiso,
  -- es el orden de la cocina, y el panel muestra este texto tal cual
  -- (friendlyError deja pasar solo P0001).
  if new.status is distinct from old.status and old.status <> 'cancelada' then
    v_next := public.order_kitchen_next(old.status, old.order_type);
    if new.status is distinct from v_next then
      if v_next is null then
        raise exception 'Un pedido entregado ya no cambia de estado desde aquí. Si falta entregar algo, usa «Más» → «Volver a la cocina».'
          using errcode = 'P0001';
      end if;
      raise exception 'La cocina va en orden: un pedido % pasa de «%» a «%», no a «%». Para lo demás (cancelar, volver a la cocina, despachar o «No lo retiraron») usa «Más».',
        c_types ->> old.order_type::text, c_labels ->> old.status::text,
        c_labels ->> v_next::text, c_labels ->> new.status::text
        using errcode = 'P0001';
    end if;
  end if;
  -- B6.6 (R1): «No retirado» lo marca solo close_not_picked_up.
  if new.not_picked_up_at is distinct from old.not_picked_up_at then
    raise exception '«No retirado» se marca con «Más» → «No lo retiraron».' using errcode = '42501';
  end if;
  if new.payment_status is distinct from old.payment_status then
    if new.payment_status = 'pagada' then
      raise exception 'El cobro se registra con «Cobrar», que pide el comprobante.' using errcode = '42501';
    elsif old.payment_status = 'pagada' and new.payment_status = 'pendiente' then
      raise exception 'Revertir un cobro va en dos pasos: la caja lo pide y un gerente lo autoriza.'
        using errcode = '42501';
    end if;
    raise exception 'El estado del cobro solo lo cambian las acciones del panel.' using errcode = '42501';
  end if;
  if new.payment_method is distinct from old.payment_method and public.order_has_invoice(old.id) then
    raise exception 'Este pedido ya tiene factura: su forma de pago ya no cambia.' using errcode = '42501';
  end if;
  -- F-130 (B9.3): la forma de pago de un pedido cobrado no cambia por la API:
  -- de ella dependen lo que espera el turno de caja y si una devolución sale
  -- del cajón. Si se registró mal, se revierte el cobro en dos pasos («Me
  -- equivoqué de forma de pago») y se cobra de nuevo.
  if new.payment_method is distinct from old.payment_method and old.payment_status = 'pagada' then
    raise exception 'Este pedido ya está cobrado: su forma de pago no cambia. Si se registró mal, revierte el cobro y cóbralo de nuevo.'
      using errcode = '42501';
  end if;
  return new;
end $$;

revoke all on function public.orders_action_guard() from public, anon, authenticated;

comment on function public.orders_action_guard() is
  'Guardián del PATCH de orders (SECURITY INVOKER: solo mira a authenticated, también al dueño). Rechaza lo que solo hacen las RPC: cambiar client_ref o la cuenta de la reserva, cobrar y revertir, cancelar y anular, escribir la cancelación a mano, reactivar lo anulado, devuelto, juntado, de una reserva cerrada o cancelado hace más de 30 minutos, volver a «nueva», volver a la cocina (F-46), «No retirado» y la forma de pago de un pedido cobrado o facturado (42501). D52 (F-263, 30-oct): por la API la cocina avanza solo al paso siguiente de su tipo (order_kitchen_next); lo demás da P0001 con un texto para el personal.';

-- ---------------------------------------------------------------------
-- 3) La revisión de los platos del pedido (D95, F-267)
-- ---------------------------------------------------------------------
-- Nace en 0 en todos los pedidos (default constante: no reescribe la tabla).
-- authenticated no tiene UPDATE de tabla desde D51, así que la columna nace
-- sin privilegio de escritura por la API; la lectura es la de la tabla.
alter table public.orders
  add column if not exists items_revision integer not null default 0
  check (items_revision >= 0);

comment on column public.orders.items_revision is
  'D95 (F-267, 30-oct): sube cada vez que cambia lo que la cocina prepara del pedido (una línea nueva o cambiada en order_items, salvo lo que es solo dinero, o un plato rehecho, una cortesía o un plato quitado en order_adjustments); la tarjeta la manda en la precondición de la cocina. La escribe solo el disparador orders_items_revision_bump: por la API authenticated solo cambia status (D51).';

-- ---------------------------------------------------------------------
-- 4) El disparador que la sube, una sola regla para todas las RPC
-- ---------------------------------------------------------------------
create or replace function public.orders_items_revision_bump()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  -- Lo que es solo dinero de una línea: lo que pagó el anticipo de la
  -- reserva (reservation_apply_advance lo reparte al verificar un pago), el
  -- precio y el subtotal. No cambia lo que la cocina prepara: verificar un
  -- anticipo no obliga a la cocina a recargar. Una columna nueva cuenta.
  c_money constant text[] := array['prepaid', 'unit_price', 'subtotal'];
begin
  if tg_op = 'UPDATE'
     and (to_jsonb(new) - c_money) = (to_jsonb(old) - c_money) then
    return null;
  end if;
  -- Como dueño de la tabla: los disparadores de orders sin lista de columnas
  -- (orders_staff_guard, orders_state_changed_at, orders_payment_timestamps)
  -- la dejan como estaba, y ningún otro mira items_revision.
  update public.orders set items_revision = items_revision + 1 where id = new.order_id;
  -- Una línea que pasa a otro pedido (las cuentas de una reserva) cambia los dos.
  if tg_op = 'UPDATE' and old.order_id is distinct from new.order_id then
    update public.orders set items_revision = items_revision + 1 where id = old.order_id;
  end if;
  return null;
end $$;

revoke all on function public.orders_items_revision_bump() from public, anon, authenticated;

comment on function public.orders_items_revision_bump() is
  'D95 (F-267, 30-oct): sube orders.items_revision cuando cambia lo que la cocina prepara de un pedido (AFTER INSERT OR UPDATE de order_items, salvo lo que es solo dinero, y AFTER INSERT de order_adjustments); si una línea pasa a otro pedido, sube los dos. Sin DELETE a propósito: ninguna función borra líneas ni ajustes. Interna (disparador).';

drop trigger if exists trg_order_items_revision on public.order_items;
create trigger trg_order_items_revision
  after insert or update on public.order_items
  for each row execute function public.orders_items_revision_bump();

drop trigger if exists trg_order_adjustments_revision on public.order_adjustments;
create trigger trg_order_adjustments_revision
  after insert on public.order_adjustments
  for each row execute function public.orders_items_revision_bump();
