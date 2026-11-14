-- =====================================================================
-- Un domicilio que ya salió no vuelve a la cocina, y un viaje registrado no
-- se pisa (D94; F-268; 3-nov).
--
-- F-268: tras «Volver a la cocina», despachar otra vez un domicilio pisaba
-- el primer viaje (dispatch_order v2: insert … on conflict (order_id) do
-- update): el motorizado, el costo, la entrega y el pago, también en los
-- libros (acct_driver_cost_target), sin bitácora. order_delivery tiene una
-- fila por pedido.
-- Respuesta 6 del dueño (30-oct, 08:50): un domicilio despachado no vuelve a
-- la cocina; «se entrega lo que piden».
--
-- 1) reopen_order v3 · la v2 que rechaza un domicilio «En camino» o
--    entregado (por el tipo y el estado: con Envíos apagado «En camino» lo da
--    el botón de cocina y no hay despacho registrado).
-- 2) dispatch_order v3 · la v2 que no pisa un viaje registrado (responde
--    invalid_state con el motorizado) y deja orders.dispatched en la bitácora
--    (con el id del motorizado y el costo, sin su alias: la bitácora se guarda
--    5 años y no se corrige, y el motorizado desactivado se borra a los 30
--    días, DR20).
-- 3) mark_driver_paid v4 · la v3 que deja orders.driver_paid u
--    orders.driver_unpaid en la bitácora.
--
-- Idempotente (create or replace) y no destructiva: no cambia datos, tablas,
-- firmas ni permisos. Se revierte con una migración nueva con reopen_order v2
-- y dispatch_order v2 (20261027080000) y mark_driver_paid v3
-- (20261029305000). docs/02 («Un domicilio que ya salió no vuelve a la
-- cocina»), docs/03 y docs/09 (D94).
-- Pruebas: scripts/sql/verificar-domicilio-no-vuelve.sql,
-- scripts/sql/verificar-decisiones-del-flujo.sql §1 y
-- tests/unit/domicilio-no-vuelve.test.ts.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) reopen_order v3: la v2 (20261027080000) que no vuelve un domicilio que
--    ya salió
-- ---------------------------------------------------------------------
create or replace function public.reopen_order(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  v_id    uuid;
  v_code  text;
  v_note  text;
  v_order public.orders%rowtype;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  -- Revisión de B6.6 (F-94): el permiso antes de buscar el pedido, como
  -- cancel_order: a quien no cambia estados, un pedido que existe y uno que
  -- no responden lo mismo, y no se bloquea ninguna fila.
  if not public.is_admin() and not public.has_permission('orders.update_status') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Vuelve un pedido a la cocina quien cambia el estado de los pedidos, o el dueño.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_code := nullif(p->>'reason_code', '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  if not public.order_reason_ok('reopen', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  -- F-94: el personal actúa sobre lo que ve en Órdenes (la regla del día de
  -- 2.3); un pedido cerrado de días anteriores lo vuelve a abrir el dueño.
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not found or not public.order_in_my_tenant(v_id)
     or (not public.is_admin() and not public.order_visible_without_history(v_order)) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.update_status', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Vuelve un pedido a la cocina quien cambia el estado de los pedidos en esta sucursal, o el dueño.');
  end if;
  if v_order.status not in ('entregado', 'retirada', 'motorizado') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo vuelve a la cocina un pedido entregado, listo para retirar o en camino.');
  end if;
  -- D94 (F-268, respuesta 6 del dueño): un domicilio que ya salió («En
  -- camino» o entregado) no vuelve a la cocina: se entrega lo que se pidió y
  -- lo que falte va en una orden nueva. Por el tipo y el estado, no por
  -- order_delivery: con Envíos apagado no hay despacho registrado. Vale
  -- también para el dueño.
  if v_order.order_type = 'domicilio' and v_order.status in ('motorizado', 'entregado') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este domicilio ya salió con el motorizado: no vuelve a la cocina. Lo que falte o salió mal va en una orden nueva.');
  end if;
  if v_order.not_picked_up_at is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido se cerró como «No retirado»: no vuelve a la cocina.');
  end if;
  -- El motivo llega al evento por log_order_event (como cancel_order).
  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  update public.orders set status = 'preparando' where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.reopened', 'order', v_id::text,
    jsonb_build_object('reason_code', v_code, 'reason', v_note, 'from', v_order.status));
  return jsonb_build_object('ok', true, 'order_id', v_id);
end $$;
revoke all on function public.reopen_order(jsonb) from public, anon;
grant execute on function public.reopen_order(jsonb) to authenticated;

comment on function public.reopen_order(jsonb) is
  'F-46 (B6.6): vuelve a la cocina un pedido entregado, listo para retirar o en camino, con un motivo de la lista «reopen» (y nota con «Otro motivo»); orders.update_status en la sucursal o el dueño. El motivo queda en su evento y en la bitácora. Un «No retirado» no vuelve. Desde D94 (F-268) un domicilio en camino o entregado no vuelve, tampoco para el dueño: se entrega lo que se pidió.';

-- ---------------------------------------------------------------------
-- 2) dispatch_order v3: la v2 (20261027080000) que no pisa un viaje
--    registrado y deja bitácora
-- ---------------------------------------------------------------------
create or replace function public.dispatch_order(
  p_order_id uuid, p_driver_id uuid, p_driver_cost numeric
)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_order  record;
  v_driver record;
  v_trip   record;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador despacha pedidos.');
  end if;
  if not public.is_module_enabled('module_envios') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'Los envíos asistidos todavía no están disponibles.');
  end if;
  if p_order_id is null or p_driver_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el pedido y el motorizado.');
  end if;
  if p_driver_cost is null or p_driver_cost < 0 or p_driver_cost > 1000 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El costo del motorizado va de 0 a 1000 dólares.');
  end if;
  -- El pedido se bloquea: dos pantallas no lo despachan a la vez.
  select id, status, order_type into v_order from public.orders where id = p_order_id for update;
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not found or not public.order_in_my_tenant(p_order_id) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if v_order.order_type <> 'domicilio' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Solo se despachan pedidos a domicilio.');
  end if;
  -- D94 (F-268): un viaje registrado no se pisa (el motorizado, el costo, la
  -- entrega y el pago, también en los libros). Con el pedido ya bloqueado:
  -- la segunda pantalla ve el viaje de la primera.
  select d.dispatched_at, dr.alias into v_trip
    from public.order_delivery d left join public.delivery_drivers dr on dr.id = d.driver_id
   where d.order_id = p_order_id and d.dispatched_at is not null;
  if found then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este domicilio ya salió' || coalesce(' con «' || v_trip.alias || '»', '')
        || ': el viaje registrado (motorizado, costo, entrega y pago) no se cambia.');
  end if;
  -- Misma condición que el botón de cocina: se despacha desde «nueva» o «preparando».
  if v_order.status not in ('nueva', 'preparando') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido ya no se puede despachar: cambió en otra pantalla. Se actualizó la lista.');
  end if;
  select id, alias, active into v_driver from public.delivery_drivers
   where id = p_driver_id and tenant_id = public.current_tenant_id();
  if not found or not v_driver.active then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige un motorizado activo.');
  end if;
  -- La fila puede existir sin viaje (las coordenadas del pin, H15a): se
  -- completa. Con un viaje, no se toca (D94).
  insert into public.order_delivery as d (order_id, driver_id, driver_cost, dispatched_at)
  values (p_order_id, p_driver_id, round(p_driver_cost, 2), now())
  on conflict (order_id) do update
     set driver_id = excluded.driver_id,
         driver_cost = excluded.driver_cost,
         dispatched_at = excluded.dispatched_at,
         delivered_at = null,
         driver_paid_at = null
   where d.dispatched_at is null;
  if not found then
    raise exception 'dispatch_order: el viaje de este pedido ya estaba registrado.' using errcode = 'P0001';
  end if;
  update public.orders set status = 'motorizado' where id = p_order_id;
  -- D94: el viaje queda en la bitácora (área Órdenes), sin el alias.
  perform public.log_audit('orders.dispatched', 'order', p_order_id::text,
    jsonb_build_object('driver_id', p_driver_id, 'driver_cost', round(p_driver_cost, 2)));
  return jsonb_build_object('ok', true, 'order_id', p_order_id, 'status', 'motorizado',
    'driver', v_driver.alias);
end $$;
revoke all on function public.dispatch_order(uuid, uuid, numeric) from public, anon;
grant execute on function public.dispatch_order(uuid, uuid, numeric) to authenticated;

comment on function public.dispatch_order(uuid, uuid, numeric) is
  'H17: el dueño despacha un domicilio en un paso (motorizado, costo y «En camino»), con el pedido bloqueado; desde «nueva» o «preparando», con Envíos encendido. Desde D94 (F-268) un viaje registrado no se pisa (invalid_state con el motorizado) y cada despacho deja orders.dispatched en la bitácora (el id del motorizado y el costo).';

-- ---------------------------------------------------------------------
-- 3) mark_driver_paid v4: la v3 (20261029305000) con la bitácora
-- ---------------------------------------------------------------------
create or replace function public.mark_driver_paid(p_order_id uuid, p_paid boolean)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador registra pagos a motorizados.');
  end if;
  if p_order_id is null or p_paid is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos no válidos.');
  end if;
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not public.order_in_my_tenant(p_order_id) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no tiene un despacho registrado.');
  end if;
  -- F-270 (29-oct, D76): el panel en vivo escucha solo orders; el pago al
  -- motorizado vive en order_delivery. Se reescribe la orden sin cambiar
  -- nada (Realtime avisa) y antes de la entrega: el cambio de estado toma
  -- la orden y después la entrega (mark_delivery_delivered), y al revés se
  -- cruzarían los candados.
  perform public.orders_touch(array[p_order_id]);
  update public.order_delivery
     set driver_paid_at = case when p_paid then coalesce(driver_paid_at, now()) end
   where order_id = p_order_id and dispatched_at is not null;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no tiene un despacho registrado.');
  end if;
  -- D94 (F-268): el pago al motorizado queda en la bitácora (área Órdenes).
  perform public.log_audit(case when p_paid then 'orders.driver_paid' else 'orders.driver_unpaid' end,
    'order', p_order_id::text, jsonb_build_object('paid', p_paid));
  return jsonb_build_object('ok', true, 'order_id', p_order_id, 'paid', p_paid);
end $$;

revoke all on function public.mark_driver_paid(uuid, boolean) from public, anon;
grant execute on function public.mark_driver_paid(uuid, boolean) to authenticated;

comment on function public.mark_driver_paid(uuid, boolean) is
  'H17: el dueño marca (o desmarca) el pago al motorizado de un pedido despachado (order_delivery.driver_paid_at); un pedido sin despacho o de otro negocio es not_found. Desde F-270 (29-oct, D76) reescribe sin cambiar valores la orden que toca (orders_touch), para que el panel en vivo, que escucha orders, se entere. Desde D94 (F-268) deja en la bitácora orders.driver_paid u orders.driver_unpaid.';
