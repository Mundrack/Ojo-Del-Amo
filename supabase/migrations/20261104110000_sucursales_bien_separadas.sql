-- =====================================================================
-- Las sucursales, bien separadas (D116; lote 5, 4-nov). La revisión del
-- frente encontró, con ensayos con rollback sobre la base del dueño y una
-- segunda sucursal armada en la transacción, lo que todavía se mezclaba
-- entre sucursales. Hoy la base del dueño tiene una sola sucursal y ningún
-- empleado: casi todo era latente, pero `module_sucursales` está encendido
-- y Gerencia → Sucursales ya deja abrir otra.
--
-- §1) «Nueva orden» elige la sucursal: `my_order_branches()` da las
--     sucursales abiertas donde la sesión registra pedidos (el dueño, todas;
--     el personal, las de `orders.create`), con sus mesas, su servicio y su
--     tope de consumidor final; y las del historial de Gerencia → Órdenes
--     (las mismas que deja leer la vista `order_history`).
--     Antes el panel nunca mandaba `branch_id`: todo iba a la principal y
--     quien tenía `orders.create` solo en otra sucursal recibía forbidden.
-- §2) La web avisa el servicio y el tope de la sucursal elegida:
--     `get_guided_config()` v3 da los dos por sucursal (antes solo el de la
--     principal, por `get_payment_options`).
-- §3) `save_branch` v5: con Facturación encendida, una sucursal no se abre
--     (ni recibe la web) sin el emisor de su entidad, su establecimiento y
--     el punto de emisión de cada caja que factura (antes cada venta quedaba
--     «sin comprobante»); no se cierra con reservas, pedidos o turnos de
--     caja abiertos; y moverla a una entidad cuyo establecimiento ya usa su
--     código responde `duplicate` con su mensaje (antes, un 23505 crudo).
-- §4) Revisar un turno o una alerta de caja pide el permiso donde está la
--     fila: `review_cash_session` (finance.view en la sucursal del turno) y
--     `review_cash_alert` (finance.view en todo el negocio, como su policy).
-- §5) El costo de ventas del día va a la sucursal del pedido (dentro de la
--     entidad del stock); el inventario sale de la principal, donde entran
--     las compras mientras el stock sea uno solo (D-2 de docs/29).
-- §6) Las horas de un feriado local se clasifican con la sucursal de ese
--     día (la de la historia, `employee_branch_on`), como el rol del mes; y
--     `calculate_payroll` carga y avisa los feriados locales (y la región)
--     de todas las sucursales donde estuvo su personal en el mes.
-- §7) La vista `order_history` suma la sucursal (id y nombre) al final.
--
-- Idempotente (create or replace; la vista solo agrega columnas al final) y
-- no destructiva: no cambia datos. Se revierte con una migración nueva que
-- vuelva a crear las versiones anteriores (las cita cada sección) y quite
-- `my_order_branches`, `branch_invoicing_gap` y `payroll_month_branches`.
-- =====================================================================

-- ---------------------------------------------------------------------
-- §1) my_order_branches() · las sucursales de «Nueva orden» (D116).
-- ---------------------------------------------------------------------
create or replace function public.my_order_branches()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not (public.is_admin() or public.has_permission('orders.create')
                                or public.has_permission('orders.history')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el personal de los pedidos ve sus sucursales.');
  end if;
  return jsonb_build_object(
    'ok', true,
    -- Donde puede registrar un pedido o una reserva: abiertas y con
    -- orders.create (la regla de create_order y create_reservation).
    'branches', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', b.id, 'name', b.name, 'address', b.address,
               'table_count', b.table_count, 'is_default', b.is_default,
               'service_charge_pct', public.service_charge_pct(b.id),
               'final_consumer_cap', public.sri_final_consumer_cap(b.id))
             order by b.is_default desc, b.name)
        from public.branches b
       where b.tenant_id = public.current_tenant_id() and b.status = 'active'
         and (public.is_admin() or b.id = any (public.permission_branches('orders.create')))), '[]'::jsonb),
    -- Las de Gerencia → Órdenes, para mostrar y filtrar la sucursal: las
    -- mismas que deja leer la vista order_history (el dueño, todas; el
    -- personal, las de orders.history; orders.view no abre el historial),
    -- en cualquier estado: un pedido viejo puede ser de una ya cerrada.
    'history', coalesce((
      select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name) order by b.is_default desc, b.name)
        from public.branches b
       where b.tenant_id = public.current_tenant_id()
         and (public.is_admin() or b.id = any (public.permission_branches('orders.history')))), '[]'::jsonb));
end $$;
revoke all on function public.my_order_branches() from public, anon;
grant execute on function public.my_order_branches() to authenticated;
comment on function public.my_order_branches() is
  'D116 (4-nov): las sucursales de «Nueva orden» (branches: abiertas y donde la sesión tiene orders.create; el dueño, todas las abiertas; con sus mesas, service_charge_pct y final_consumer_cap) y las del historial de Gerencia → Órdenes (history: id y nombre de las que deja leer la vista order_history, orders.history o el dueño, cualquier estado). Solo lectura; create_order y create_reservation vuelven a validar la sucursal.';

-- ---------------------------------------------------------------------
-- §2) get_guided_config() v3 · el servicio y el tope de cada sucursal.
--     La v2 es 20261029340000_web_agotado_y_plazo_del_permiso.sql:201.
-- ---------------------------------------------------------------------
create or replace function public.get_guided_config()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'ok', true,
    'branches', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', b.id, 'name', b.name, 'address', b.address,
               'table_count', b.table_count, 'is_default', b.is_default,
               -- D116: lo que create_order suma y pide en esa sucursal.
               'service_charge_pct', public.service_charge_pct(b.id),
               'final_consumer_cap', public.sri_final_consumer_cap(b.id))
             order by b.is_default desc, b.name)
        from public.branches b
       where b.tenant_id = public.current_tenant_id()
         and b.status = 'active' and b.web_orders), '[]'::jsonb),
    'specials_min_people', coalesce((
      select public.try_int(value #>> '{}') from public.app_settings
       where key = 'reservation_specials_min_people'), 20),
    -- F-338: el plazo que dice el permiso de salud (Configuración → Datos),
    -- la misma expresión de get_public_business_profile.
    'contact_retention_days', coalesce((
      select public.try_int(value #>> '{}') from public.app_settings
       where key = 'contact_retention_days'), 90)
  )
$$;
revoke all on function public.get_guided_config() from public;
grant execute on function public.get_guided_config() to anon, authenticated;
comment on function public.get_guided_config() is
  '6.1: lo público del pedido guiado (sucursales con web_orders y sus mesas, y reservation_specials_min_people). Desde F-338 (29-oct), también contact_retention_days, el plazo de Configuración → Datos que dice el permiso de salud de la web y del panel (90 sin ajuste, como get_public_business_profile). Desde D116 (4-nov), cada sucursal trae su service_charge_pct y su final_consumer_cap, para que «Tu pedido» avise lo de la sucursal elegida. Solo lectura.';

-- ---------------------------------------------------------------------
-- §3) save_branch v5 · abrir con Facturación lista, cerrar sin pendientes
--     y mover de entidad sin choque de códigos. La v4 es
--     20261027070000_reauth_ajustes_sensibles.sql:211.
-- ---------------------------------------------------------------------
-- Lo que le falta a una sucursal para facturar lo que vende, con
-- Facturación encendida (lo que prepare_invoice busca): el RUC y el emisor
-- de su entidad, su establecimiento y el punto de emisión (factura, del
-- ambiente del emisor) de cada caja que factura: toda caja «pos» activa y,
-- si recibe la web, su caja «Web». null si no le falta nada.
create or replace function public.branch_invoicing_gap(p_branch uuid, p_entity uuid, p_web boolean)
returns text
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_env smallint;
begin
  if not public.is_module_enabled('module_facturacion') then
    return null;
  end if;
  select s.environment into v_env
    from public.sri_issuer_settings s
    join public.legal_entities le on le.id = s.legal_entity_id
   where s.legal_entity_id = p_entity and le.ruc is not null;
  if v_env is null then
    return 'Con Facturación encendida, la entidad legal de la sucursal necesita su RUC y los datos del emisor (Configuración → Facturación) antes de abrirla.';
  end if;
  if not exists (select 1 from public.sri_establishments where branch_id = p_branch) then
    return 'Con Facturación encendida, la sucursal necesita su establecimiento del SRI (Configuración → Facturación) antes de abrirla.';
  end if;
  if exists (select 1 from public.cash_registers r
              where r.branch_id = p_branch and r.kind = 'pos' and r.active
                and not exists (select 1 from public.sri_emission_points sp
                                 where sp.cash_register_id = r.id and sp.environment = v_env
                                   and sp.doc_type = '01')) then
    return 'Con Facturación encendida, cada caja activa de la sucursal necesita su punto de emisión (Configuración → Facturación) antes de abrirla.';
  end if;
  if p_web and not exists (select 1 from public.cash_registers r
                             join public.sri_emission_points sp on sp.cash_register_id = r.id
                            where r.branch_id = p_branch and r.kind = 'web'
                              and sp.environment = v_env and sp.doc_type = '01') then
    return 'Con Facturación encendida, la caja «Web» de la sucursal necesita su punto de emisión (Configuración → Facturación) antes de recibir pedidos de la web.';
  end if;
  return null;
end $$;
revoke all on function public.branch_invoicing_gap(uuid, uuid, boolean) from public, anon, authenticated;
comment on function public.branch_invoicing_gap(uuid, uuid, boolean) is
  'D116 (4-nov): con module_facturacion encendido, lo que le falta a una sucursal para facturar lo que vende (lo que busca prepare_invoice): el RUC y el emisor de su entidad, su establecimiento y el punto de emisión de factura, del ambiente del emisor, de cada caja pos activa y, con p_web, de su caja Web. Devuelve el mensaje o null. Interna (la usa save_branch).';

create or replace function public.save_branch(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id      uuid := public.try_uuid(p->>'id');
  v_entity  uuid := public.try_uuid(p->>'legal_entity_id');
  v_unit    uuid := public.try_uuid(p->>'org_unit_id');
  v_name    text := btrim(coalesce(p->>'name', ''));
  v_address text := nullif(btrim(coalesce(p->>'address', '')), '');
  v_city    text := nullif(btrim(coalesce(p->>'city', '')), '');
  v_status  text := coalesce(nullif(p->>'status', ''), 'active');
  -- 6.1: las mesas y si recibe pedidos de la web; solo cambian si vienen.
  v_tables  int := public.try_int(p->>'table_count');
  -- B9.1 (S15): el motivo de mover la sucursal a otra entidad legal.
  v_reason  text := btrim(coalesce(p->>'reason', ''));
  v_moved   boolean;
  v_old     record;
  v_new     uuid;
  -- D116: si recibirá la web, lo que le falta para facturar, el código que
  -- choca en la entidad de destino y lo que queda abierto al cerrarla.
  v_web     boolean;
  v_gap     text;
  v_code    text;
  v_resv    int;
  v_orders  int;
  v_shifts  int;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia las sucursales.');
  end if;
  if char_length(v_name) not between 1 and 120
     or char_length(coalesce(v_address, '')) > 200 or char_length(coalesce(v_city, '')) > 80
     or v_status not in ('planned', 'active', 'temporarily_closed', 'closed')
     or (p->>'org_unit_id' is not null and p->>'org_unit_id' <> '' and
         (v_unit is null or not exists (select 1 from public.org_units
                                         where id = v_unit and tenant_id = public.current_tenant_id())))
     or (v_entity is not null and not exists (select 1 from public.legal_entities
                                               where id = v_entity and tenant_id = public.current_tenant_id())) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa el nombre, la dirección, el estado y la entidad legal de la sucursal.');
  end if;
  if (p ? 'table_count' and (v_tables is null or v_tables not between 1 and 200))
     or (p ? 'web_orders' and jsonb_typeof(p->'web_orders') is distinct from 'boolean') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las mesas van de 1 a 200, y «Recibe pedidos de la web» es sí o no.');
  end if;
  if exists (select 1 from public.branches
              where tenant_id = public.current_tenant_id()
                and lower(btrim(name)) = lower(v_name) and id is distinct from v_id) then
    return jsonb_build_object('ok', false, 'error', 'duplicate',
      'message', 'Ya hay una sucursal con ese nombre.');
  end if;
  if v_id is null then
    if not public.is_module_enabled('module_sucursales') then
      return jsonb_build_object('ok', false, 'error', 'module_disabled',
        'message', 'Para abrir otra sucursal enciende Sucursales en Configuración → Módulos.');
    end if;
    -- D116: con Facturación encendida, una sucursal nueva todavía no tiene
    -- establecimiento ni puntos de emisión: nace «por abrir».
    if v_status = 'active' and public.is_module_enabled('module_facturacion') then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Con Facturación encendida, crea la sucursal «por abrir», carga su establecimiento y sus puntos de emisión en Configuración → Facturación, y después ábrela.');
    end if;
    insert into public.branches (legal_entity_id, org_unit_id, name, address, city, status,
                                 table_count, web_orders)
    values (coalesce(v_entity, (select id from public.legal_entities
                                 where tenant_id = public.current_tenant_id() and is_default)),
            v_unit, v_name, v_address, v_city, v_status,
            coalesce(v_tables, 9), coalesce((p->>'web_orders')::boolean, false))
    returning id into v_new;
    insert into public.cash_registers (branch_id, name, kind)
    values (v_new, 'Caja principal', 'pos'), (v_new, 'Web', 'web');
    perform public.log_audit('branch.saved', 'branch', v_new::text,
      jsonb_build_object('name', v_name, 'status', v_status));
    return jsonb_build_object('ok', true, 'id', v_new);
  end if;
  select * into v_old from public.branches
   where id = v_id and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa sucursal no existe.');
  end if;
  -- La predeterminada atiende la web y los pedidos sin sucursal: no se cierra.
  if v_old.is_default and v_status <> 'active' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La sucursal principal no se puede cerrar: atiende los pedidos de la web.');
  end if;
  -- 6.1: la web sin local elegido va a la principal, así que ella siempre los recibe.
  if v_old.is_default and p ? 'web_orders' and not (p->>'web_orders')::boolean then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La sucursal principal siempre recibe los pedidos de la web.');
  end if;
  -- La factura del local y el turno de caja buscan una caja «pos» activa de
  -- la sucursal: no se abre sin una. (Las guardas de save_cash_register y
  -- delete_cash_register solo cuidan las ya abiertas; la principal nunca
  -- sale de 'active', así que esto no la toca.)
  if v_status = 'active' and v_old.status <> 'active'
     and not exists (select 1 from public.cash_registers
                      where branch_id = v_id and kind = 'pos' and active) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Activa una caja de la sucursal antes de abrirla.');
  end if;
  v_moved := v_entity is not null and v_entity is distinct from v_old.legal_entity_id;
  v_web := case when p ? 'web_orders' then (p->>'web_orders')::boolean else v_old.web_orders end;
  -- D116: con Facturación encendida, abrirla, darle la web o moverla de
  -- entidad pide lo que su factura necesita; si no, cada venta cobrada
  -- quedaría «sin comprobante» (not_configured).
  if v_status = 'active'
     and (v_old.status <> 'active' or (v_web and not v_old.web_orders) or v_moved) then
    v_gap := public.branch_invoicing_gap(v_id, coalesce(v_entity, v_old.legal_entity_id), v_web);
    if v_gap is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_gap);
    end if;
  end if;
  -- D116: deja de atender solo sin nada abierto en ella: las reservas
  -- abiertas, los pedidos sin terminar o sin cobrar (los de una reserva
  -- cuentan con su reserva) y los turnos de caja.
  if v_status <> 'active' and v_status is distinct from v_old.status then
    select count(*) into v_resv from public.reservations
     where branch_id = v_id and status = 'abierta';
    select count(*) into v_orders from public.orders
     where branch_id = v_id and reservation_account_id is null and status <> 'cancelada'
       and (status in ('nueva', 'preparando', 'motorizado', 'retirada') or payment_status = 'pendiente');
    select count(*) into v_shifts from public.cash_sessions
     where branch_id = v_id and status = 'open';
    if v_resv + v_orders + v_shifts > 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', format('Antes de cerrarla, termina o mueve lo que queda abierto en ella: reservas abiertas: %s · pedidos sin terminar o sin cobrar: %s · turnos de caja abiertos: %s.',
                          v_resv, v_orders, v_shifts),
        'open_reservations', v_resv, 'open_orders', v_orders, 'open_shifts', v_shifts);
    end if;
  end if;
  -- B9.1 (S15): mover la sucursal a otra entidad legal cambia quién factura
  -- lo que vende: pide la reautenticación fuerte y el motivo, como el
  -- régimen de la entidad.
  if v_moved then
    -- D116: su establecimiento pasa a la entidad de destino
    -- (sri_establishment_branch_trigger), donde los códigos son únicos.
    select e.code into v_code from public.sri_establishments e
     where e.branch_id = v_id
       and exists (select 1 from public.sri_establishments o
                    where o.legal_entity_id = v_entity and o.code = e.code and o.id <> e.id);
    if v_code is not null then
      return jsonb_build_object('ok', false, 'error', 'duplicate',
        'message', format('La entidad legal de destino ya tiene un establecimiento %s: cambia el código del establecimiento de esta sucursal en Configuración → Facturación antes de moverla.', v_code));
    end if;
    if v_reason = '' or not public.recent_strong_auth() then
      return public.reauth_required();
    end if;
    if char_length(v_reason) not between 3 and 300 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
    end if;
  end if;
  -- org_unit_id solo cambia si la clave viene en p (la ficha con Sucursales
  -- apagado no la manda); null explícito = sin nivel. Mover es de move_branch.
  begin
    update public.branches
       set name = v_name, address = v_address, city = v_city, status = v_status,
           org_unit_id = case when p ? 'org_unit_id' then v_unit else org_unit_id end,
           legal_entity_id = coalesce(v_entity, legal_entity_id),
           table_count = coalesce(v_tables, table_count),
           web_orders = case when p ? 'web_orders' then (p->>'web_orders')::boolean else web_orders end
     where id = v_id;
  exception when unique_violation then
    -- D116: otra persona guardó a la vez el mismo nombre o el mismo código.
    return jsonb_build_object('ok', false, 'error', 'duplicate',
      'message', 'Otra sucursal o establecimiento ya usa ese nombre o ese código: vuelve a cargar y revisa.');
  end;
  perform public.log_audit(
    case when v_status is distinct from v_old.status then 'branch.status_changed' else 'branch.saved' end,
    'branch', v_id::text,
    (case when v_status is distinct from v_old.status
      then jsonb_build_object('name', v_name, 'from', v_old.status, 'to', v_status)
      else jsonb_build_object('name', v_name) end)
    || jsonb_strip_nulls(jsonb_build_object('table_count', v_tables, 'web_orders', p->'web_orders'))
    || case when v_moved
            then jsonb_build_object('legal_entity_from', v_old.legal_entity_id,
                                    'legal_entity_to', v_entity, 'reason', v_reason)
            else '{}'::jsonb end);
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_branch(jsonb) from public, anon;
grant execute on function public.save_branch(jsonb) to authenticated;
comment on function public.save_branch(jsonb) is
  'G02/G02b: crea o edita una sucursal del negocio (solo el admin; una nueva pide module_sucursales y nace con sus cajas). La principal no se cierra. Desde 6.1, table_count (1 a 200) y web_orders cambian solo si vienen, y la principal siempre recibe los pedidos de la web. Desde D116 (4-nov), con Facturación encendida una sucursal no nace abierta ni se abre, recibe la web o cambia de entidad sin lo que su factura necesita (branch_invoicing_gap); no deja de atender con reservas abiertas, pedidos sin terminar o sin cobrar o turnos de caja abiertos (invalid_state con las tres cifras); y moverla a una entidad cuyo establecimiento ya usa su código responde duplicate. Registra cada cambio en la bitácora y responde {ok, id} o {ok:false, error, message}.';

-- ---------------------------------------------------------------------
-- §4) Revisar un turno o una alerta de caja, con el permiso donde está la
--     fila (D116). Las v1 son 20261012180000_g05_turnos_de_caja.sql:445 y
--     20261013010000_g05b_alertas_de_caja.sql:409.
-- ---------------------------------------------------------------------
create or replace function public.review_cash_session(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id   uuid := public.try_uuid(p->>'session_id');
  v_note text := btrim(coalesce(p->>'note', ''));
begin
  if not public.has_permission('finance.view') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para revisar los turnos de caja.');
  end if;
  if char_length(v_note) not between 3 and 500 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe qué se revisó.');
  end if;
  update public.cash_sessions
     set reviewed_by = auth.uid(), reviewed_at = now(),
         review_note = left(concat_ws(' · ', review_note, v_note), 500)
   where id = v_id and status = 'closed' and reviewed_at is null and tenant_id = public.current_tenant_id()
     -- D116: el permiso en la sucursal del turno, como cash_sessions_select
     -- (F-158): un turno que no puede leer no existe para quien llama.
     and public.has_permission('finance.view', branch_id)
     -- Nadie revisa su propio turno, salvo el dueño (negocio familiar).
     and (opened_by <> auth.uid() or public.is_admin());
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Ese turno no está cerrado, ya se revisó o es tuyo.');
  end if;
  perform public.log_audit('cash.session_reviewed', 'cash_session', v_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.review_cash_session(jsonb) from public, anon;
grant execute on function public.review_cash_session(jsonb) to authenticated;
comment on function public.review_cash_session(jsonb) is
  'G05: marca revisado un turno cerrado (con la nota). Desde D116 (4-nov), pide finance.view en la sucursal del turno, como la policy cash_sessions_select (F-158). Nadie revisa su propio turno, salvo el dueño.';

create or replace function public.review_cash_alert(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id   uuid := public.try_uuid(p->>'alert_id');
  v_note text := btrim(coalesce(p->>'note', ''));
begin
  -- D116: las alertas son de todo el negocio (cash_alerts_select pide
  -- finance.view en todo el negocio, F-158): revisarlas, igual.
  if not public.has_tenant_permission('finance.view') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para revisar las alertas de caja.');
  end if;
  if char_length(v_note) not between 3 and 500 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe qué se revisó.');
  end if;
  update public.cash_alerts
     set reviewed_by = auth.uid(), reviewed_at = now(), review_note = v_note
   where id = v_id and reviewed_at is null and tenant_id = public.current_tenant_id()
     -- Nadie revisa su propia alerta, salvo el dueño.
     and (person_id <> auth.uid() or public.is_admin());
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Esa alerta ya se revisó o es tuya.');
  end if;
  perform public.log_audit('cash.alert_reviewed', 'cash_alert', v_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.review_cash_alert(jsonb) from public, anon;
grant execute on function public.review_cash_alert(jsonb) to authenticated;
comment on function public.review_cash_alert(jsonb) is
  'G05b: marca revisada una alerta de caja (con la nota). Desde D116 (4-nov), pide finance.view en todo el negocio, como la policy cash_alerts_select (F-158). Nadie revisa su propia alerta, salvo el dueño.';

-- ---------------------------------------------------------------------
-- §5) acct_inventory_day_target v4 · el costo de ventas del día, por la
--     sucursal del pedido (D116). La v3 es
--     20261016050000_corregir_y_cortesia.sql:550.
-- ---------------------------------------------------------------------
create or replace function public.acct_inventory_day_target(p_id text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_day    date := public.try_date(p_id);
  v_branch uuid := public.default_branch_id();
  v_entity uuid := (select b.legal_entity_id from public.branches b where b.id = public.default_branch_id());
  v_method text := coalesce((select inventory_method from public.accounting_settings
                              where tenant_id = public.current_tenant_id()), 'periodic');
  v_tf     timestamptz;
  v_tt     timestamptz;
  v_cogs   numeric;
  v_loss   numeric;
  v_by     jsonb;
  v_lines  jsonb := '[]'::jsonb;
begin
  if v_day is null or v_method <> 'perpetual' then
    return null;
  end if;
  v_tf := v_day::timestamp at time zone 'America/Guayaquil';
  v_tt := (v_day + 1)::timestamp at time zone 'America/Guayaquil';
  -- Lo que salió (ventas y mermas) menos lo que volvió (devoluciones y
  -- ajustes hacia arriba), al costo de cada movimiento.
  -- R5 (P4c): la merma de un pedido (anulado o, desde P5, rehecho) y las
  -- cortesías (P5) son pérdida de servicio y van a «Cortesías y pérdidas de
  -- servicio»; lo demás, al costo de ventas.
  -- D116: lo de un pedido va a la sucursal del pedido si es de la entidad
  -- del stock (la de la principal, donde entran las compras mientras el
  -- stock sea uno solo: D-2 de docs/29); lo que no tiene pedido (los
  -- ajustes) y lo de una sucursal de otra entidad, a la principal, como
  -- hasta hoy. El inventario sale todo de la principal. Cada sucursal se
  -- redondea por separado y el inventario es la suma: el asiento cuadra.
  select coalesce(jsonb_agg(jsonb_build_object('branch', x.branch, 'cogs', x.cogs, 'loss', x.loss)
                            order by x.branch <> v_branch, x.branch), '[]'::jsonb)
    into v_by
    from (select s.branch,
                 coalesce(round(-sum(s.total_cost) filter (where not s.is_loss), 2), 0) as cogs,
                 coalesce(round(-sum(s.total_cost) filter (where s.is_loss), 2), 0) as loss
            from (select case when ob.legal_entity_id = v_entity then o.branch_id else v_branch end as branch,
                         m.total_cost,
                         ((m.kind = 'merma' and m.order_id is not null) or m.kind = 'cortesia') as is_loss
                    from public.inventory_movements m
                    left join public.orders o on o.id = m.order_id
                    left join public.branches ob on ob.id = o.branch_id
                   where m.tenant_id = public.current_tenant_id()
                     and m.kind in ('venta', 'merma', 'ajuste', 'devolucion', 'cortesia')
                     and m.at >= v_tf and m.at < v_tt) s
           group by s.branch) x;
  select coalesce(sum((b->>'cogs')::numeric), 0), coalesce(sum((b->>'loss')::numeric), 0)
    into v_cogs, v_loss
    from jsonb_array_elements(v_by) b;
  -- Las líneas en el orden de la v3 (costo, pérdidas, inventario), con la
  -- principal primero: con una sola sucursal el asiento no cambia.
  select v_lines || coalesce(jsonb_agg(jsonb_build_object('key', 'cost_of_sales_food',
                                                          'branch_id', (t.b->>'branch')::uuid,
                                                          'amt', (t.b->>'cogs')::numeric) order by t.n), '[]'::jsonb)
    into v_lines
    from jsonb_array_elements(v_by) with ordinality as t(b, n)
   where (t.b->>'cogs')::numeric <> 0;
  select v_lines || coalesce(jsonb_agg(jsonb_build_object('key', 'service_losses',
                                                          'branch_id', (t.b->>'branch')::uuid,
                                                          'amt', (t.b->>'loss')::numeric) order by t.n), '[]'::jsonb)
    into v_lines
    from jsonb_array_elements(v_by) with ordinality as t(b, n)
   where (t.b->>'loss')::numeric <> 0;
  if v_cogs + v_loss <> 0 then
    v_lines := v_lines || jsonb_build_array(
      jsonb_build_object('key', 'food_inventory', 'branch_id', v_branch, 'amt', -(v_cogs + v_loss)));
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'inventory',
    'group', 'inventory:' || v_branch, 'memo', 'Costo de ventas del {date}',
    'date', v_day, 'change_date', null, 'lines', v_lines,
    'state', jsonb_build_object('cogs', v_cogs, 'loss', v_loss, 'method', v_method));
end $$;
revoke all on function public.acct_inventory_day_target(text) from public, anon, authenticated;
comment on function public.acct_inventory_day_target(text) is
  'G16b v4 (D116, 4-nov): el costo de ventas y las pérdidas de servicio de un día (inventario perpetuo). Cada salida de un pedido va a la sucursal del pedido si es de la entidad de la principal (la del stock, D-2 de docs/29); lo que no tiene pedido y lo de una sucursal de otra entidad, a la principal, como en la v3. El inventario sale de la principal. Con una sola sucursal, el asiento es el de la v3. Interna.';

-- ---------------------------------------------------------------------
-- §6) Los feriados locales, con la sucursal de cada día (D116).
--     employee_hours_detail v3 y calculate_payroll v3; las v2 son
--     20261029250000_nomina_como_dice_la_ley.sql:217 y :391.
-- ---------------------------------------------------------------------
-- Las sucursales donde estuvo el personal del negocio entre dos fechas,
-- día por día con su historia (employee_branch_on, G09): la de hoy y las
-- de antes de un traslado dentro del rango.
create or replace function public.payroll_month_branches(p_tenant uuid, p_from date, p_to date)
returns table (branch_id uuid)
language sql stable security definer
set search_path = public
as $$
  select distinct x.branch_id
    from (select public.employee_branch_on(e.id, d::date) as branch_id
            from public.employees e
            cross join lateral generate_series(greatest(p_from, e.hired_on),
                                               least(p_to, coalesce(e.terminated_on, p_to)),
                                               interval '1 day') d
           where e.tenant_id = p_tenant and e.hired_on <= p_to
             and (e.terminated_on is null or e.terminated_on >= p_from)) x
   where x.branch_id is not null;
$$;
revoke all on function public.payroll_month_branches(uuid, date, date) from public, anon, authenticated;
comment on function public.payroll_month_branches(uuid, date, date) is
  'D116 (4-nov): las sucursales donde estuvo el personal del negocio entre p_from y p_to, día por día con su historia (employee_branch_on). calculate_payroll carga y avisa con ellas los feriados locales y las regiones del mes. Interna.';

create or replace function public.employee_hours_detail(p_employee uuid, p_from date, p_to date)
returns table (entry_id uuid, work_day date, entry_in timestamptz, entry_out timestamptz, inside boolean,
               minor boolean, ordinary numeric, night numeric, supplementary numeric,
               late_supplementary numeric, extraordinary numeric)
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_e        public.employees%rowtype;
  v_p        public.employee_payroll%rowtype;
  v_rest     smallint[];
  v_entry    record;
  v_day      date;
  v_cur_day  date;
  v_cur_week date;
  v_worked   numeric := 0;
  v_left     numeric;
  v_cap      numeric;
  v_minor    boolean := false;
  v_s1       boolean;
  v_s2       boolean;
  v_nf       int;
  v_nt       int;
  v_c        jsonb;
  v_hscope   text;
begin
  select * into v_e from public.employees where id = p_employee;
  if v_e.id is null then
    return;
  end if;
  select * into v_p from public.employee_payroll where employee_id = p_employee;
  v_rest := coalesce(v_p.rest_days, '{6,7}');
  -- D116: el ámbito de feriados ya no es uno para todo el rango (el de la
  -- sucursal de hoy): se toma cada día, abajo.
  for v_entry in
    select t.id, t.clock_in, t.clock_out, (t.clock_in at time zone 'America/Guayaquil')::date as d
      from public.time_entries t
     where t.employee_id = p_employee and t.clock_out is not null
       and (t.clock_in at time zone 'America/Guayaquil')::date between date_trunc('week', p_from)::date and p_to
     order by t.clock_in
  loop
    v_day := v_entry.d;
    if v_day < v_e.hired_on or v_day > coalesce(v_e.terminated_on, 'infinity'::date) then
      if v_day >= p_from then
        entry_id := v_entry.id; work_day := v_day; entry_in := v_entry.clock_in; entry_out := v_entry.clock_out;
        inside := false; minor := false;
        ordinary := 0; night := 0; supplementary := 0; late_supplementary := 0; extraordinary := 0;
        return next;
      end if;
      continue;
    end if;
    if v_cur_day is distinct from v_day then
      v_cur_day := v_day;
      v_worked := 0;
      v_minor := public.age_on(v_e.birth_date, v_day) < public.legal_num('adult_age', v_day);
      v_cap := public.legal_num(case when coalesce(v_p.efficient_schedule, false) then 'efficient_daily_hours'
                                     else 'daily_hours' end, v_day) * 60;
      if v_minor then
        v_cap := least(v_cap, public.legal_num('minor_max_daily_hours', v_day) * 60);
      end if;
      if exists (select 1 from public.employee_leaves l
                  where l.employee_id = p_employee and l.kind = 'lactancia' and v_day between l.starts_on and l.ends_on) then
        v_cap := least(v_cap, public.legal_num('lactation_daily_hours', v_day) * 60);
      end if;
      -- D116: los feriados locales de la sucursal de ese día (la de la
      -- historia, como el rol del mes en payroll_calculate_slip), no la de
      -- hoy. El día siguiente de una marcación que pasa la medianoche se
      -- mide en el mismo lugar.
      v_hscope := public.holiday_scope(public.employee_branch_on(p_employee, v_day));
      v_s1 := extract(isodow from v_day)::smallint = any (v_rest) or public.is_non_working_day(v_day, v_hscope);
      v_s2 := extract(isodow from v_day + 1)::smallint = any (v_rest) or public.is_non_working_day(v_day + 1, v_hscope);
      v_nf := public.legal_num('night_start_hour', v_day)::int;
      v_nt := public.legal_num('night_end_hour', v_day)::int;
    end if;
    if v_cur_week is distinct from date_trunc('week', v_day)::date then
      v_cur_week := date_trunc('week', v_day)::date;
      -- La semana: 40 h, o las horas pactadas en una jornada parcial; un
      -- adolescente, 30 como máximo.
      v_left := least(coalesce(v_p.hours_per_week, public.legal_num('weekly_hours', v_day)),
                      public.legal_num('weekly_hours', v_day)) * 60;
      if v_minor then
        v_left := least(v_left, public.legal_num('minor_max_weekly_hours', v_day) * 60);
      end if;
    end if;
    v_c := public.classify_interval(v_entry.clock_in, v_entry.clock_out, v_cap, v_left, v_worked, v_s1, v_s2, v_nf, v_nt);
    v_worked := (v_c->>'day_worked')::numeric;
    v_left := (v_c->>'week_left')::numeric;
    if v_day >= p_from then
      entry_id := v_entry.id; work_day := v_day; entry_in := v_entry.clock_in; entry_out := v_entry.clock_out;
      inside := true; minor := v_minor;
      ordinary := (v_c->>'ordinary')::numeric; night := (v_c->>'night')::numeric;
      supplementary := (v_c->>'supplementary')::numeric;
      late_supplementary := (v_c->>'late_supplementary')::numeric;
      extraordinary := (v_c->>'extraordinary')::numeric;
      return next;
    end if;
  end loop;
end $$;
revoke all on function public.employee_hours_detail(uuid, date, date) from public, anon, authenticated;
comment on function public.employee_hours_detail(uuid, date, date) is
  'G11 v3 (D116, 4-nov): las horas de cada marcación de un empleado en un rango, clasificadas por la ley (ordinarias, nocturnas, suplementarias y extraordinarias). Desde D116 el día de descanso obligatorio (feriado nacional o local, o jornada suspendida) se mide con la sucursal de ese día (employee_branch_on), como el rol del mes, no con la de hoy. Interna.';

create or replace function public.calculate_payroll(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.rrhh_guard('payroll.review');
  v_run    public.payroll_runs%rowtype;
  v_prev   public.payroll_runs%rowtype;
  v_to     date;
  v_params jsonb := '{}'::jsonb;
  v_warn   jsonb := '[]'::jsonb;
  v_block  jsonb := '[]'::jsonb;
  v_key    text;
  v_emp    record;
  v_r      record;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_run from public.payroll_runs
   where id = public.try_uuid(p->>'run_id') and tenant_id = public.current_tenant_id()
   for update;
  if v_run.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa nómina no existe.');
  end if;
  if v_run.status <> 'draft' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se recalcula una nómina en borrador (devuélvela primero).');
  end if;
  v_to := (v_run.period + interval '1 month' - interval '1 day')::date;
  begin
    -- La versión de cada parámetro con la que se calcula (queda guardada).
    foreach v_key in array public.payroll_param_keys() loop
      if public.legal_param_full(v_key, v_run.period) is null then
        raise exception 'Falta el parámetro legal % vigente en %. Pide al desarrollador que lo cargue en la consola.',
          v_key, to_char(v_run.period, 'MM/YYYY') using errcode = 'P0001';
      end if;
      v_params := v_params || jsonb_build_object(v_key, public.legal_param_full(v_key, v_run.period));
    end loop;
    -- El calendario del décimo cuarto de cada región con personal. D116: las
    -- regiones y los cantones son los de cada sucursal donde estuvo alguien
    -- en el mes (su historia, payroll_month_branches), no solo la de hoy.
    for v_r in select distinct public.labor_scope(mb.branch_id) as scope
                 from public.payroll_month_branches(v_run.tenant_id, v_run.period, v_to) mb loop
      if public.legal_param_full('d14_period_start_month', v_run.period, v_r.scope) is null then
        raise exception 'Falta el parámetro legal d14_period_start_month (%) vigente en %.', v_r.scope,
          to_char(v_run.period, 'MM/YYYY') using errcode = 'P0001';
      end if;
      v_params := v_params || jsonb_build_object('d14_period_start_month@' || v_r.scope,
                                                 public.legal_param_full('d14_period_start_month', v_run.period, v_r.scope));
    end loop;
    -- Los feriados locales de cada cantón con personal (G09).
    for v_r in select distinct public.holiday_scope(b.id) as scope
                 from public.payroll_month_branches(v_run.tenant_id, v_run.period, v_to) mb
                 join public.branches b on b.id = mb.branch_id
                where b.holiday_canton is not null loop
      v_params := v_params || jsonb_build_object('local_holidays@' || v_r.scope,
                                                 public.legal_param_full('local_holidays', v_run.period, v_r.scope));
    end loop;
    -- D66 (F-294): las suspensiones de jornada por decreto del año, si hay una
    -- versión vigente (sin ella no hay suspensiones y la nómina no se
    -- bloquea). Queda guardada: si se aprueba otra, la nómina pide recalcular.
    if public.legal_param_full('work_suspension_days', v_run.period) is not null then
      v_params := v_params || jsonb_build_object('work_suspension_days@EC',
                                                 public.legal_param_full('work_suspension_days', v_run.period));
    end if;
    -- Una marcación que pasa la medianoche del último día termina en el mes
    -- siguiente: hace falta su lista de feriados (en diciembre, la del año
    -- que viene).
    if exists (select 1 from public.time_entries t
                where t.tenant_id = v_run.tenant_id and t.clock_out is not null
                  and (t.clock_in at time zone 'America/Guayaquil')::date between v_run.period and v_to
                  and (t.clock_out at time zone 'America/Guayaquil')::date > v_to) then
      if public.legal_param_full('holidays', v_to + 1) is null then
        raise exception 'Falta la lista de feriados vigente el %: pide al desarrollador que la cargue en la consola.',
          to_char(v_to + 1, 'DD/MM/YYYY') using errcode = 'P0001';
      end if;
      v_params := v_params || jsonb_build_object('holidays@next', public.legal_param_full('holidays', v_to + 1));
    end if;

    if exists (select 1 from public.payroll_runs x
                where x.tenant_id = v_run.tenant_id and x.status <> 'closed' and x.period < v_run.period
                  and x.period >= (v_run.period - interval '12 months')::date) then
      v_warn := v_warn || to_jsonb('Hay nóminas anteriores sin cerrar: el impuesto a la renta y los décimos acumulados salen de las cerradas (al cerrarlas, esta pide recalcular).'::text);
    end if;
    -- Un cantón con personal sin su lista de feriados locales del mes.
    for v_r in select distinct b.holiday_canton as canton, public.holiday_scope(b.id) as scope
                 from public.payroll_month_branches(v_run.tenant_id, v_run.period, v_to) mb
                 join public.branches b on b.id = mb.branch_id
                where b.holiday_canton is not null loop
      if public.legal_param_full('local_holidays', v_run.period, v_r.scope) is null then
        v_warn := v_warn || to_jsonb(format(
          'Falta la lista de feriados locales de %s para %s: pide al desarrollador que la cargue (sin ella, sus feriados se pagan como días normales).',
          v_r.canton, extract(year from v_run.period)::int));
      end if;
    end loop;
    -- F-297: una sucursal con personal y sin cantón, cuando su región tiene
    -- feriados locales cargados para el mes: sus feriados locales (la
    -- fundación de la ciudad) se pagarían como días normales.
    for v_r in select distinct b.name
                 from public.payroll_month_branches(v_run.tenant_id, v_run.period, v_to) mb
                 join public.branches b on b.id = mb.branch_id
                where b.holiday_canton is null
                  and exists (select 1 from public.legal_parameter_versions v
                               where v.key = 'local_holidays' and v.status = 'approved'
                                 and v.scope like public.labor_scope(b.id) || '-%'
                                 and v.applies_from <= v_to and coalesce(v.applies_to, 'infinity'::date) >= v_run.period)
                order by b.name loop
      v_warn := v_warn || to_jsonb(format(
        'La sucursal %s no tiene cantón de feriados locales: sus feriados locales (la fundación de la ciudad, por ejemplo) se pagarían como días normales. Elígelo en RRHH → Personal → «Región laboral de cada sucursal».',
        v_r.name));
    end loop;
    if exists (select 1 from public.payroll_month_branches(v_run.tenant_id, v_run.period, v_to) mb
                 join public.branches b on b.id = mb.branch_id
                where b.labor_region = 'insular') then
      v_warn := v_warn || to_jsonb('Galápagos: el ajuste de sueldos con el IPCEG no se aplica solo (DUDOSO); confírmalo con el contador.'::text);
    end if;
    -- El 10 % de servicio cobrado en el mes, por sucursal (el reparto espera al contador).
    for v_r in select b.name, sum(ei.tip) as tips
                 from public.electronic_invoices ei
                 join public.sri_emission_points sp on sp.id = ei.emission_point_id
                 join public.cash_registers cr on cr.id = sp.cash_register_id
                 join public.branches b on b.id = cr.branch_id
                where ei.tenant_id = v_run.tenant_id and ei.doc_type = '01' and ei.status = 'autorizada'
                  and ei.environment = 2 and ei.issue_date between v_run.period and v_to and ei.tip > 0
                group by b.name order by b.name loop
      v_warn := v_warn || to_jsonb(format('Se cobraron %s de servicio en %s: el reparto está pendiente del contador (docs/25 §8).',
                                          v_r.tips, v_r.name));
    end loop;
    -- Marcaciones del mes anterior registradas después de revisar su nómina.
    select * into v_prev from public.payroll_runs
     where tenant_id = v_run.tenant_id and period = (v_run.period - interval '1 month')::date and status <> 'draft';
    if v_prev.id is not null and v_prev.reviewed_at is not null and exists (
         select 1 from public.time_entries t
          where t.tenant_id = v_run.tenant_id
            and (t.clock_in at time zone 'America/Guayaquil')::date between v_prev.period and v_run.period - 1
            and greatest(t.created_at, coalesce(t.edited_at, t.created_at), coalesce(t.clocked_out_at, t.created_at))
                > v_prev.reviewed_at) then
      v_warn := v_warn || to_jsonb('Hay marcaciones del mes anterior registradas después de revisar su nómina: págalas aquí con una bonificación si corresponde.'::text);
    end if;

    delete from public.payroll_slips where run_id = v_run.id;
    for v_emp in
      select e.id, e.first_names, e.last_names,
             exists (select 1 from public.employee_payroll ep where ep.employee_id = e.id) as has_payroll
        from public.employees e
       where e.tenant_id = v_run.tenant_id and e.hired_on <= v_to
         and (e.terminated_on is null or e.terminated_on >= v_run.period)
       order by e.last_names, e.first_names
    loop
      if not v_emp.has_payroll then
        v_warn := v_warn || to_jsonb(format('%s %s no tiene sueldo en su ficha: no entra en la nómina.',
                                            v_emp.first_names, v_emp.last_names));
        continue;
      end if;
      perform public.payroll_calculate_slip(v_run.id, v_emp.id);
    end loop;
    -- Ajustes de alguien que no tiene rol (salió o perdió su sueldo).
    for v_r in select distinct e.first_names, e.last_names
                 from public.payroll_adjustments a join public.employees e on e.id = a.employee_id
                where a.run_id = v_run.id
                  and not exists (select 1 from public.payroll_slips s where s.run_id = v_run.id and s.employee_id = a.employee_id) loop
      v_block := v_block || to_jsonb(format('%s %s tiene ajustes pero no entra en esta nómina: quítalos.',
                                            v_r.first_names, v_r.last_names));
    end loop;
  exception
    when sqlstate 'P0001' then
      update public.payroll_runs set calculated_at = null where id = v_run.id;
      return jsonb_build_object('ok', false, 'error', 'not_configured', 'message', sqlerrm);
    when unique_violation or check_violation or foreign_key_violation then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Otra persona cambió esta nómina; vuelve a cargarla.');
  end;
  update public.payroll_runs
     set params = v_params,
         warnings = v_warn || coalesce((select jsonb_agg(to_jsonb(format('%s %s: %s', s.snapshot->>'first_names',
                                                s.snapshot->>'last_names', w #>> '{}')))
                                         from public.payroll_slips s, jsonb_array_elements(s.warnings) w
                                        where s.run_id = v_run.id), '[]'::jsonb),
         blockers = v_block || coalesce((select jsonb_agg(to_jsonb(format('%s %s: %s', s.snapshot->>'first_names',
                                                s.snapshot->>'last_names', w #>> '{}')))
                                          from public.payroll_slips s, jsonb_array_elements(s.blockers) w
                                         where s.run_id = v_run.id), '[]'::jsonb),
         inputs_fingerprint = public.payroll_inputs_fingerprint(v_run.id),
         calculated_at = now(), calculated_by = auth.uid()
   where id = v_run.id;
  perform public.log_audit('payroll.calculated', 'payroll_run', v_run.id::text,
    jsonb_build_object('period', v_run.period));
  return jsonb_build_object('ok', true, 'id', v_run.id,
    'slips', (select count(*) from public.payroll_slips where run_id = v_run.id));
end $$;

revoke all on function public.calculate_payroll(jsonb) from public, anon, authenticated;
grant execute on function public.calculate_payroll(jsonb) to authenticated;
comment on function public.calculate_payroll(jsonb) is
  'G12 v3 (D116, 4-nov): calcula una nómina en borrador (payroll.review) con la versión de cada parámetro legal guardada en params. Desde D116 las regiones del décimo cuarto, los feriados locales que guarda y sus avisos (lista que falta, F-297 sin cantón, Galápagos) son los de cada sucursal donde estuvo el personal en el mes (payroll_month_branches), no solo la de hoy.';

-- ---------------------------------------------------------------------
-- §7) La vista order_history con la sucursal (D116). Las columnas nuevas
--     van al final (create or replace view solo agrega). La v1 es
--     20261024035000_decisiones_del_flujo.sql:420.
-- ---------------------------------------------------------------------
create or replace view public.order_history with (security_barrier = true) as
select o.id, o.created_at, o.customer_name, o.order_type, o.status, o.payment_status,
       o.payment_method, o.total, o.reservation_at, o.people_count, o.table_number,
       o.not_picked_up_at,
       coalesce((select jsonb_agg(jsonb_build_object('name', i.name, 'variant_label', i.variant_label,
                                                     'quantity', i.quantity, 'modifiers_label', i.modifiers_label)
                                  order by i.created_at, i.id)
                   from public.order_items i where i.order_id = o.id), '[]'::jsonb) as items,
       o.branch_id,
       (select b.name from public.branches b where b.id = o.branch_id) as branch_name
  from public.orders o
 where (select public.is_admin())
    or o.branch_id = any ((select public.permission_branches('orders.history'))::uuid[]);
-- Solo lectura: en Supabase una vista nace con todos los permisos para anon
-- y authenticated, y esta es actualizable con los permisos de su dueño.
revoke all on public.order_history from public, anon, authenticated;
grant select on public.order_history to authenticated;
comment on view public.order_history is
  '2.3 (B6.6, Q-B6.7): el historial de Gerencia → Órdenes con solo sus columnas (sin contacto, factura ni comprobante) y los platos; el dueño todo y quien tiene orders.history su sucursal. Las policies de los pedidos ya no tienen el brazo de orders.history. Desde D116 (4-nov), también la sucursal (branch_id y branch_name), para mostrarla y filtrar con varias.';
