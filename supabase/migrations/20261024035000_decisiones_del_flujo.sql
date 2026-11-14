-- =====================================================================
-- Las decisiones chicas del flujo (B6.6 del plan de cierre, 2026-10-24;
-- Q-B6.4 a Q-B6.7 «sí»).
--
-- 1. F-46: volver a la cocina un pedido entregado, listo o en camino pide
--    el motivo (reopen_order; los motivos «reopen»); por la API, no.
-- 2. «No retirado» (§7-3, R1): un pedido para llevar pagado que nadie retira
--    se cierra con close_not_picked_up y cuenta como venta
--    (orders.not_picked_up_at).
-- 3. F-52: los borradores que se borran (asientos, nóminas, utilidades,
--    salidas, ausencias, turnos, cuentas de un origen, claves) dejan su foto
--    en deleted_rows (los de RRHH caducan con el plazo de su dato).
-- 4. 2.3: el seguimiento por enlace vale 30 días; y Contabilidad (quien
--    tiene orders.history) ve el historial por la vista order_history, con
--    solo sus columnas: las policies de los pedidos pierden el brazo de
--    orders.history (la tarjeta de un pedido viejo solo la abre el dueño).
-- La revisión adversaria (F-93 a F-98 de docs/41): el permiso antes de
-- buscar el pedido y, para el personal, la regla del día; «No retirado» no
-- manda el aviso «Entregado» (orders_push_notify v2); sin foto lo que se
-- crea y borra en la misma transacción ni el borrador del cierre del
-- ejercicio; la conservación respeta la retención por juicio.
-- Idempotente: columna con if not exists, motivos con on conflict, triggers
-- y policies recreados, funciones y vista con create or replace.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Volver a la cocina con motivo (F-46)
-- ---------------------------------------------------------------------
alter table public.order_action_reasons drop constraint if exists order_action_reasons_action_check;
alter table public.order_action_reasons add constraint order_action_reasons_action_check
  check (action in ('cancel', 'revert', 'void', 'remake', 'courtesy', 'removal', 'reopen'));
-- La lista completa, como la sembró 20261016060000, más «reopen»
-- (tests/unit/motivos.test.ts lee la última siembra).
insert into public.order_action_reasons (action, code, sort_order, needs_note) values
  ('cancel', 'customer_request', 1, false),
  ('cancel', 'duplicate', 2, false),
  ('cancel', 'out_of_stock', 3, false),
  ('cancel', 'payment_not_received', 4, false),
  ('cancel', 'no_show', 5, false),
  ('cancel', 'entry_error', 6, false),
  ('cancel', 'other', 99, true),
  ('revert', 'marked_by_mistake', 1, false),
  ('revert', 'transfer_not_received', 2, false),
  ('revert', 'duplicate_charge', 3, false),
  ('revert', 'wrong_method', 4, false),
  ('revert', 'other', 99, true),
  ('void', 'restaurant_error', 1, false),
  ('void', 'customer_left', 2, false),
  ('void', 'unpaid_left', 3, false),
  ('void', 'duplicate', 4, false),
  ('void', 'other', 99, true),
  ('remake', 'wrong_dish', 1, false),
  ('remake', 'defective', 2, false),
  ('remake', 'quality', 3, false),
  ('remake', 'other', 99, true),
  ('courtesy', 'service_recovery', 1, false),
  ('courtesy', 'regular_customer', 2, false),
  ('courtesy', 'promotion', 3, false),
  ('courtesy', 'guest', 4, false),
  ('courtesy', 'other', 99, true),
  ('removal', 'customer_request', 0, false),
  ('removal', 'rejected_replacement', 1, false),
  ('removal', 'defective_not_replaceable', 2, false),
  ('removal', 'out_of_stock_after_payment', 3, false),
  ('removal', 'other', 99, true),
  ('reopen', 'status_by_mistake', 1, false),
  ('reopen', 'items_missing', 2, false),
  ('reopen', 'other', 99, true)
on conflict (action, code) do update
  set sort_order = excluded.sort_order, needs_note = excluded.needs_note;

-- ---------------------------------------------------------------------
-- 2) «No retirado» (R1)
-- ---------------------------------------------------------------------
alter table public.orders add column if not exists not_picked_up_at timestamptz;
comment on column public.orders.not_picked_up_at is
  'B6.6 (§7-3, R1): el cliente pagó y no retiró su pedido; se cerró como «No retirado» (entregado) y cuenta como venta. Solo lo pone close_not_picked_up.';

-- orders_action_guard v6: sin volver a la cocina por la API ni tocar la marca.
create or replace function public.orders_action_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  if current_user <> 'authenticated' then
    return new;
  end if;
  -- La marca de la semilla (y la clave de idempotencia, DR42) la pone
  -- create_order al crear el pedido; después no cambia. Antes de la exención.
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
                  where a.id = old.reservation_account_id and r.status = 'cancelada') then
    raise exception 'Esta cuenta es de una reserva cancelada: no se reactiva.' using errcode = '42501';
  end if;
  -- La semilla de demostración (R37): el dueño fija el estado, el cobro y la
  -- fecha real de SUS pedidos sembrados en el mismo PATCH (finalPatch de
  -- lib/demo/order-payload.ts). La marca sola no basta (la manda el
  -- navegador): hace falta también la fecha nueva, que solo el dueño cambia.
  -- Un pedido con factura nunca queda exento (invariante 10 de docs/03).
  -- Revisión de P4: la exención no cancela un pedido cobrado ni devuelve
  -- dinero (la semilla solo cancela pedidos sin cobrar).
  if public.is_admin() and public.is_demo_order(old.client_ref)
     and new.created_at is distinct from old.created_at
     and not public.order_has_invoice(old.id)
     and new.payment_status is distinct from 'reembolsada'
     and (new.status is distinct from 'cancelada' or new.payment_status = 'pendiente') then
    return new;
  end if;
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
  return new;
end $$;

revoke all on function public.orders_action_guard() from public, anon, authenticated;
-- El disparador solo corre con sus columnas: suma la marca de «No retirado»
-- (sin ella, el dueño la cambiaba por la API; al personal lo frena
-- orders_staff_guard).
drop trigger if exists trg_orders_action_guard on public.orders;
create trigger trg_orders_action_guard
  before update of status, payment_status, payment_method, client_ref, cancel_kind,
                   cancel_reason_code, cancelled_by, reservation_account_id, not_picked_up_at
  on public.orders
  for each row execute function public.orders_action_guard();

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
  if not found or (not public.is_admin() and not public.order_visible_without_history(v_order)) then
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
  'F-46 (B6.6): vuelve a la cocina un pedido entregado, listo para retirar o en camino, con un motivo de la lista «reopen» (y nota con «Otro motivo»); orders.update_status en la sucursal o el dueño. El motivo queda en su evento y en la bitácora. Un «No retirado» no vuelve.';

create or replace function public.close_not_picked_up(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id    uuid;
  v_order public.orders%rowtype;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  -- F-94: el permiso antes de buscar el pedido (como reopen_order).
  if not public.is_admin() and not public.has_permission('orders.update_status') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Cierra un pedido quien cambia el estado de los pedidos, o el dueño.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  if not found or (not public.is_admin() and not public.order_visible_without_history(v_order)) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.update_status', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Cierra un pedido quien cambia el estado de los pedidos en esta sucursal, o el dueño.');
  end if;
  if v_order.order_type <> 'para_llevar' or v_order.status not in ('preparando', 'retirada') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se cierra como «No retirado» un pedido para retirar, en preparación o listo.');
  end if;
  -- R1: lo pagado se queda (la venta cuenta). Sin cobrar, se cancela con su motivo.
  if v_order.payment_status <> 'pagada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Sin cobrar no se cierra como «No retirado»: cancélalo con su motivo.');
  end if;
  if exists (select 1 from public.refund_requests r where r.order_id = v_id and r.status = 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido tiene una devolución pedida: resuélvela primero.');
  end if;
  perform set_config('ojo.order_reason', 'not_picked_up', true);
  perform set_config('ojo.order_reason_note', 'No retirado: el cliente no lo retiró; cuenta como venta (R1).', true);
  update public.orders set status = 'entregado', not_picked_up_at = now() where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.not_picked_up', 'order', v_id::text,
    jsonb_build_object('total', v_order.total));
  return jsonb_build_object('ok', true, 'order_id', v_id);
end $$;
revoke all on function public.close_not_picked_up(jsonb) from public, anon;
grant execute on function public.close_not_picked_up(jsonb) to authenticated;
comment on function public.close_not_picked_up(jsonb) is
  'B6.6 (§7-3, R1): cierra como «No retirado» (entregado, not_picked_up_at) un pedido para retirar pagado, en preparación o listo, que el cliente no retiró: la venta cuenta. orders.update_status en la sucursal o el dueño; no con una devolución pedida.';

-- Revisión de B6.6 (F-95): cerrar como «No retirado» pasa el pedido a
-- «entregado», y el aviso del teléfono le diría «Entregado» a quien nunca lo
-- retiró. Ese cambio no avisa (la suscripción la termina la conservación
-- mensual, como cualquiera que quedó viva).
create or replace function public.orders_push_notify()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if (new.status is distinct from old.status or new.payment_status is distinct from old.payment_status)
     and not (new.not_picked_up_at is not null and old.not_picked_up_at is null)
     and exists (select 1 from public.push_subscriptions s where s.order_id = new.id and s.ended_at is null)
     and public.push_enabled_for((select b.tenant_id from public.branches b where b.id = new.branch_id)) then
    -- pg_net la manda al confirmar la transacción; si se deshace, no sale.
    perform public.jobs_post('push-order', jsonb_build_object(
      'action', 'notify', 'order_id', new.id,
      'status', new.status, 'previous_status', old.status,
      'payment_status', new.payment_status, 'previous_payment_status', old.payment_status));
  end if;
  return null;
end $$;
revoke all on function public.orders_push_notify() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) La foto de los borradores que se borran (F-52)
-- ---------------------------------------------------------------------
-- Como audit_row_delete (F-49), pero la fila completa va solo a deleted_rows
-- (la lee el dueño): la bitácora, que también ve quien tiene audit.view, solo
-- dice qué se borró y dónde está la foto, porque estas filas traen datos de
-- nómina, de salud (ausencias) o de cuentas. Un asiento lleva sus líneas, una
-- nómina sus roles con sus rubros y un reparto de utilidades sus líneas.
create or replace function public.audit_row_delete_private()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_row    jsonb := to_jsonb(old);
  v_tenant uuid := coalesce(public.try_uuid(v_row->>'tenant_id'), public.current_tenant_id());
  v_ref    text := coalesce(v_row->>'id', v_row->>'provider', v_row->>'source_id', '');
  v_saved  bigint;
begin
  -- Revisión de B6.6 (F-97): una fila creada y borrada en la misma
  -- transacción (el camino de error de create_profit_sharing_run, el cierre
  -- sin resultados de acct_close_year) nunca la vio nadie: no deja foto.
  if public.try_timestamptz(v_row->>'created_at') = now() then
    return old;
  end if;
  if tg_table_name = 'journal_entries' then
    v_row := v_row || jsonb_build_object('lines',
      (select coalesce(jsonb_agg(to_jsonb(l) order by l.line_no), '[]'::jsonb)
         from public.journal_lines l where l.entry_id = old.id));
  elsif tg_table_name = 'payroll_runs' then
    v_row := v_row || jsonb_build_object('slips',
      (select coalesce(jsonb_agg(to_jsonb(s) || jsonb_build_object('lines',
                (select coalesce(jsonb_agg(to_jsonb(pl) order by pl.position), '[]'::jsonb)
                   from public.payroll_lines pl where pl.slip_id = s.id))), '[]'::jsonb)
         from public.payroll_slips s where s.run_id = old.id));
  elsif tg_table_name = 'profit_sharing_runs' then
    v_row := v_row || jsonb_build_object('lines',
      (select coalesce(jsonb_agg(to_jsonb(x)), '[]'::jsonb)
         from public.profit_sharing_lines x where x.run_id = old.id));
  end if;
  insert into public.deleted_rows (tenant_id, table_name, row_id, row_data, deleted_by)
  values (v_tenant, tg_table_name, nullif(v_ref, ''), v_row, auth.uid())
  returning id into v_saved;
  insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
  values (v_tenant, auth.uid(), tg_table_name || '.deleted', tg_table_name, v_ref,
          jsonb_build_object('deleted_row', v_saved));
  return old;
end $$;
revoke all on function public.audit_row_delete_private() from public, anon, authenticated;
comment on function public.audit_row_delete_private() is
  'F-52 (B6.6): antes de borrar un borrador (asiento con sus líneas, nómina con sus roles, utilidades con sus líneas, ajustes, líneas de una salida, ausencias, turnos, cuentas de un origen, claves de integración) guarda la fila completa en deleted_rows y en la bitácora solo la referencia. La foto de lo de RRHH caduca con run_scheduled_retention.';

-- Lo que se rehace solo no deja foto: un asiento automático lo borra
-- acct_rebuild_entry_lines cuando su origen ya no lo pide, el borrador del
-- cierre del ejercicio lo rehace acct_close_year (F-97) y las líneas
-- calculadas de una salida las rehace termination_calculate en cada
-- recálculo (lo que borra una persona es lo manual).
do $$
declare
  t record;
begin
  for t in select * from (values
      ('journal_entries', 'old.origin = ''manual'' and old.family <> ''closing'''),
      ('payroll_runs', null), ('profit_sharing_runs', null), ('payroll_adjustments', null),
      ('employee_termination_lines', 'old.source = ''manual'''),
      ('employee_leaves', null), ('work_shifts', null),
      ('journal_source_accounts', null), ('integration_secrets', null)) as x(tbl, cond) loop
    execute format('drop trigger if exists trg_audit_delete_private_%1$s on public.%1$I', t.tbl);
    execute format('create trigger trg_audit_delete_private_%1$s before delete on public.%1$I
                      for each row %2$s execute function public.audit_row_delete_private()',
                   t.tbl, case when t.cond is null then '' else 'when (' || t.cond || ')' end);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 4) El historial sin contacto (2.3, Q-B6.7)
-- ---------------------------------------------------------------------
-- Lo que lista Gerencia → Órdenes y nada más (sin teléfono, dirección,
-- factura ni comprobante), con los platos. Vista con los permisos de su
-- dueño: ella misma exige ser el dueño o tener orders.history en la sucursal
-- (security_barrier: los filtros de quien consulta no se adelantan a esa
-- regla).
create or replace view public.order_history with (security_barrier = true) as
select o.id, o.created_at, o.customer_name, o.order_type, o.status, o.payment_status,
       o.payment_method, o.total, o.reservation_at, o.people_count, o.table_number,
       o.not_picked_up_at,
       coalesce((select jsonb_agg(jsonb_build_object('name', i.name, 'variant_label', i.variant_label,
                                                     'quantity', i.quantity, 'modifiers_label', i.modifiers_label)
                                  order by i.created_at, i.id)
                   from public.order_items i where i.order_id = o.id), '[]'::jsonb) as items
  from public.orders o
 where (select public.is_admin())
    or o.branch_id = any ((select public.permission_branches('orders.history'))::uuid[]);
-- Solo lectura: en Supabase una vista nueva nace con todos los permisos para
-- anon y authenticated, y esta es actualizable con los permisos de su dueño
-- (sin las policies de orders): sin este revoke, quien tiene orders.history
-- cambiaría pedidos a través de ella.
revoke all on public.order_history from public, anon, authenticated;
grant select on public.order_history to authenticated;
comment on view public.order_history is
  '2.3 (B6.6, Q-B6.7): el historial de Gerencia → Órdenes con solo sus columnas (sin contacto, factura ni comprobante) y los platos; el dueño todo y quien tiene orders.history su sucursal. Las policies de los pedidos ya no tienen el brazo de orders.history.';

-- Las policies de los pedidos, sin el brazo de orders.history: lo viejo y
-- cerrado de la tabla completa lo ve solo el dueño.
drop policy if exists orders_select_own_admin_or_staff on public.orders;
create policy orders_select_own_admin_or_staff on public.orders
  for select to authenticated
  using ((customer_id = (select auth.uid()))
         or (select public.is_admin())
         or ((branch_id = any ((select public.permission_branches('orders.view'))::uuid[]))
             and public.order_visible_without_history(orders.*)));

drop policy if exists order_items_select_own_admin_or_staff on public.order_items;
create policy order_items_select_own_admin_or_staff on public.order_items
  for select to authenticated
  using ((select public.is_admin())
         or exists (select 1 from public.orders o
                     where o.id = order_items.order_id
                       and ((o.customer_id = (select auth.uid()))
                            or ((o.branch_id = any ((select public.permission_branches('orders.view'))::uuid[]))
                                and public.order_visible_without_history(o.*)))));

drop policy if exists order_events_select_admin_or_staff on public.order_events;
create policy order_events_select_admin_or_staff on public.order_events
  for select to authenticated
  using ((select public.is_admin())
         or exists (select 1 from public.orders o
                     where o.id = order_events.order_id
                       and (o.branch_id = any ((select public.permission_branches('orders.view'))::uuid[]))
                       and public.order_visible_without_history(o.*)));

drop policy if exists order_delivery_staff_select on public.order_delivery;
create policy order_delivery_staff_select on public.order_delivery
  for select to authenticated
  using (exists (select 1 from public.orders o
                  where o.id = order_delivery.order_id
                    and (o.branch_id = any ((select public.permission_branches('orders.view'))::uuid[]))
                    and public.order_visible_without_history(o.*)));

drop policy if exists reservations_select on public.reservations;
create policy reservations_select on public.reservations
  for select to authenticated
  using ((select public.is_admin())
         or ((branch_id = any ((select public.permission_branches('orders.view'))::uuid[]))
             and (status = 'abierta' or reserved_at >= public.orders_day_start(now())
                  or coalesce(closed_at, cancelled_at, created_at) >= public.orders_day_start(now()))));

-- ---------------------------------------------------------------------
-- 5) El seguimiento: 30 días y «No retirado»
-- ---------------------------------------------------------------------
create or replace function public.track_orders_v2(p_ids uuid[])
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare v_out jsonb;
begin
  if p_ids is null then
    return jsonb_build_object('ok', true, 'orders', '[]'::jsonb);
  end if;
  if not public.is_admin() and public.rate_limit_hit('track_ip_min', public.client_ip(), 60, 60) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited',
      'message', 'Demasiadas consultas seguidas. Espera un minuto y vuelve a intentar.');
  end if;

  select coalesce(jsonb_agg(t.row_data order by t.created_at desc), '[]'::jsonb)
    into v_out
  from (
    select o.created_at,
      jsonb_build_object(
        'id', o.id, 'created_at', o.created_at, 'order_type', o.order_type,
        'status', o.status, 'payment_status', o.payment_status,
        'payment_method', o.payment_method, 'payment_verified_at', o.payment_verified_at,
        'total', o.total, 'table_number', o.table_number,
        'reservation_at', o.reservation_at, 'people_count', o.people_count,
        'customer_name', o.customer_name,
        -- 6.4 (B6.1): si ya subió la captura (sin la URL) y hasta cuándo puede.
        'has_receipt', o.payment_receipt_url is not null,
        -- B6.6 (R1): pagado y nunca retirado (cuenta como venta).
        'not_picked_up', o.not_picked_up_at is not null,
        'receipt_deadline_at', public.order_receipt_deadline(o),
        -- 3b: si se paga en línea y cómo va el último intento.
        'online_payment', o.online_payment,
        'online_status', (select op.status from public.online_payments op
                           where op.order_id = o.id order by op.created_at desc limit 1),
        -- 6.1 B: la cuenta de su reserva, lo que pagó el anticipo y lo que falta.
        'reservation', (select jsonb_build_object(
                           'account', a.name,
                           'accounts', (select count(*) from public.reservation_accounts x where x.reservation_id = r.id),
                           'status', r.status,
                           'advance', case
                             when exists (select 1 from public.reservation_payments p
                                           where p.reservation_id = r.id and p.status = 'verificado') then 'verificado'
                             when exists (select 1 from public.reservation_payments p
                                           where p.reservation_id = r.id and p.status = 'por_verificar') then 'por_verificar'
                             when exists (select 1 from public.reservation_payments p
                                           where p.reservation_id = r.id and p.status = 'rechazado') then 'rechazado'
                             else 'pendiente' end,
                           'paid', public.order_advance_applied(o.id),
                           -- 6.4 (Q-B6.9): el anticipo se paga en línea (web, todo o
                           -- la mitad) y hasta cuándo se puede subir su captura.
                           'advance_online', r.channel = 'web' and r.advance_plan in ('total', 'mitad'),
                           'receipt_deadline_at', public.reservation_receipt_deadline(r.id),
                           -- F-84: cuánto transferir de anticipo (todo o la mitad).
                           'advance_expected', case when r.channel = 'web' and r.advance_plan in ('total', 'mitad')
                                                    then public.reservation_advance_expected(r.id) end,
                           'due', case when o.payment_status = 'pagada' or o.status = 'cancelada' then 0
                                       else o.total - public.order_advance_applied(o.id) end)
                          from public.reservation_accounts a join public.reservations r on r.id = a.reservation_id
                         where a.id = o.reservation_account_id),
        'items', coalesce((
          select jsonb_agg(jsonb_build_object(
            'name', i.name, 'variant_label', i.variant_label, 'modifiers_label', i.modifiers_label, 'quantity', i.quantity,
            'unit_price', i.unit_price, 'subtotal', i.subtotal, 'combo', i.combo))
          from public.order_items i where i.order_id = o.id
        ), '[]'::jsonb)
      ) as row_data
    from public.orders o
    where o.id = any (p_ids[1:20])
      -- 2.3 (B6.6, Q-B6.7): el enlace vale 30 días (desde el pedido o, en una
      -- reserva, desde su fecha), lo mismo que el teléfono recuerda el pedido.
      and greatest(o.created_at, coalesce(o.reservation_at, o.created_at)) > now() - interval '30 days'
  ) t;
  return jsonb_build_object('ok', true, 'orders', v_out);
end $fn$;

revoke all on function public.track_orders_v2(uuid[]) from public;
grant execute on function public.track_orders_v2(uuid[]) to anon, authenticated;
comment on function public.track_orders_v2(uuid[]) is
  'Seguimiento público por enlace: {ok:true, orders:[…]} con solo campos seguros, o {ok:false, error:rate_limited}. Reemplaza a track_orders (H06b). Desde 6.4: has_receipt (si ya subió la captura, sin la URL) y receipt_deadline_at (el plazo efectivo); en la reserva, advance_online, advance_expected (cuánto transferir) y receipt_deadline_at. Desde B6.6: solo los pedidos de los últimos 30 días (o de una reserva de esos días) y not_picked_up.';

-- ---------------------------------------------------------------------
-- 6) La conservación: la foto de los borradores de RRHH caduca
-- ---------------------------------------------------------------------
create or replace function public.run_scheduled_retention(
  p_source        text default 'cron',
  p_contact_days  int  default null,
  p_billing_years int  default null
)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  v_res_receipts int := 0;
  v_uid        uuid := auth.uid();
  v_run_id     bigint;
  v_ids        uuid[];
  v_billing    int := 0;
  v_receipts   int := 0;
  v_cancelled  int := 0;
  v_other_days int;
  v_id         uuid;
  v_hr         jsonb;
  -- 6.9: una suscripción de un pedido abierto hace más de esto ya no avisa nada.
  c_push_days  constant int := 30;
  -- 6.5 (B6.3): las alergias guardadas en la cuenta, 24 meses sin pedidos
  -- (como los clientes frecuentes; plazo propuesto, lo confirma el abogado).
  c_allergen_months constant int := 24;
  v_allergens  int := 0;
  -- F-52 (B6.6): los plazos de la foto de lo de RRHH (se leen en el paso h).
  v_payroll_years int;
  v_health_years  int;
begin
  if p_source not in ('cron', 'manual') then
    p_source := 'manual';
  end if;
  -- Sin argumentos, los plazos son los de Configuración → Datos (H07).
  p_contact_days  := coalesce(p_contact_days,
    (select public.try_int(value #>> '{}') from public.app_settings where key = 'contact_retention_days'), 90);
  p_billing_years := coalesce(p_billing_years,
    (select public.try_int(value #>> '{}') from public.app_settings where key = 'billing_retention_years'), 7);
  if p_contact_days < 30 or p_billing_years < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El plazo mínimo es de 30 días para contacto y 1 año para facturación.');
  end if;

  insert into public.retention_runs (source, contact_days, billing_years)
  values (p_source, p_contact_days, p_billing_years)
  returning id into v_run_id;

  begin
    -- 0) Pedidos abandonados: nadie los cerró. Se cancelan (el trigger devuelve
    --    el stock y deja el evento) y así entran en la retención de abajo.
    --    Las reservas cuentan desde su fecha, no desde que se pidieron.
    --    4.2: los nuevos sin pagar los cancela cancel_expired_unpaid (la misma
    --    regla que la tarea de cada 15 minutos, con su motivo); aquí quedan
    --    los que se quedaron en la cocina.
    v_cancelled := public.cancel_expired_unpaid();
    v_other_days := coalesce((select public.try_int(value #>> '{}') from public.app_settings where key = 'abandoned_other_days'), 7);
    for v_id in
      select id from public.orders
       where anonymized_at is null
         and status in ('preparando', 'motorizado', 'retirada')
         -- Revisión de P4: solo los que no se cobraron. Uno cobrado y olvidado
         -- en la cocina se cerraba como cancelado y cobrado, sin devolución, y
         -- desde P4 ya no había cómo arreglarlo: lo resuelve una persona.
         and payment_status = 'pendiente'
         -- 6.1 B: una cuenta con parte pagada por el anticipo la resuelve una persona.
         and public.order_advance_applied(id) = 0
         and greatest(created_at, coalesce(reservation_at, created_at)) < now() - make_interval(days => greatest(v_other_days, 1))
    loop
      begin
        update public.orders set status = 'cancelada' where id = v_id;
        v_cancelled := v_cancelled + 1;
      exception when others then
        raise warning 'run_scheduled_retention no pudo cancelar %: % / %', v_id, sqlstate, sqlerrm;
        insert into public.automation_notices (jobname, ref_id, message)
        values ('retention-monthly', v_id, left(format('No se pudo cancelar el pedido %s: %s', upper(left(v_id::text, 8)), sqlerrm), 300));
      end;
    end loop;

    -- a) Pedidos cerrados con datos de contacto vencidos.
    select coalesce(array_agg(id), '{}'::uuid[]) into v_ids
      from public.orders
     where anonymized_at is null
       and status in ('entregado', 'cancelada')
       and created_at < now() - make_interval(days => p_contact_days);

    -- b) Sus comprobantes, a la cola de borrado del bucket.
    insert into public.receipt_cleanup_queue (path, reason)
    select public.receipt_path(payment_receipt_url), 'retention'
      from public.orders
     where id = any(v_ids)
       and public.receipt_path(payment_receipt_url) is not null
    on conflict (path) do nothing;
    get diagnostics v_receipts = row_count;

    -- c) Contacto operativo.
    update public.orders
       set customer_phone = null, address = null, delivery_reference = null,
           notes = null, allergy_notes = null, health_consent_at = null,
           payment_receipt_url = null,
           customer_name = case when billing_type = 'factura' then customer_name else 'Cliente' end,
           billing_name  = case when billing_type = 'factura' then billing_name end,
           billing_email = case when billing_type = 'factura' then billing_email end,
           anonymized_at = now()
     where id = any(v_ids);

    update public.order_items set notes = null
     where order_id = any(v_ids) and notes is not null;

    insert into public.order_events (order_id, event, actor, note)
    select unnest(v_ids), 'anonimizado', v_uid,
           format('Conservación (%s): datos de contacto retirados a los %s días', p_source, p_contact_days);

    -- c-bis) 6.1 B (revisión, #13): las reservas cerradas o canceladas con
    --    el contacto vencido (desde su fecha): el titular, su teléfono, las
    --    notas, los nombres de las cuentas y las notas de los pagos; los
    --    comprobantes de sus pagos, a la cola de borrado del bucket.
    insert into public.receipt_cleanup_queue (path, reason)
    select public.receipt_path(rp.receipt_url), 'retention'
      from public.reservation_payments rp
      join public.reservations r on r.id = rp.reservation_id
     where r.anonymized_at is null and r.status in ('cerrada', 'cancelada')
       and r.reserved_at < now() - make_interval(days => p_contact_days)
       and public.receipt_path(rp.receipt_url) is not null
    on conflict (path) do nothing;
    get diagnostics v_res_receipts = row_count;
    v_receipts := v_receipts + v_res_receipts;
    update public.reservation_payments rp
       set note = null, receipt_url = null
      from public.reservations r
     where r.id = rp.reservation_id and r.anonymized_at is null and r.status in ('cerrada', 'cancelada')
       and r.reserved_at < now() - make_interval(days => p_contact_days)
       and (rp.note is not null or rp.receipt_url is not null);
    update public.reservation_accounts a
       set name = 'Cuenta ' || a.position
      from public.reservations r
     where r.id = a.reservation_id and r.anonymized_at is null and r.status in ('cerrada', 'cancelada')
       and r.reserved_at < now() - make_interval(days => p_contact_days);
    update public.reservations
       set holder_name = 'Cliente', holder_phone = null, notes = null, anonymized_at = now()
     where anonymized_at is null and status in ('cerrada', 'cancelada')
       and reserved_at < now() - make_interval(days => p_contact_days);

    -- d) Facturación, pasados los años de obligación tributaria.
    update public.orders
       set customer_name = 'Cliente', billing_name = null, billing_id = null,
           billing_email = null, billing_address = null
     where billing_type = 'factura'
       and created_at < now() - make_interval(years => p_billing_years)
       and (customer_name <> 'Cliente' or billing_name is not null or billing_id is not null
            or billing_email is not null or billing_address is not null);
    get diagnostics v_billing = row_count;

    -- e) 8.2: lo vencido de RRHH (R6: se anonimiza, no se borra). Si falla
    --    (un parámetro legal que falta), avisa y lo de arriba sigue.
    begin
      v_hr := public.hr_anonymize_expired();
    exception when others then
      raise warning 'hr_anonymize_expired falló: % / %', sqlstate, sqlerrm;
      insert into public.automation_notices (jobname, message)
      values ('retention-monthly', left('La conservación de RRHH falló: ' || sqlerrm, 300));
      v_hr := jsonb_build_object('error', left(sqlerrm, 300));
    end;

    -- f) 6.9: las suscripciones a los avisos que quedaron vivas (un pedido
    --    cerrado sin su último aviso, o abierto hace más de un mes) terminan;
    --    queda la fila sin el endpoint ni las claves.
    update public.push_subscriptions s
       set ended_at = now(), end_reason = 'conservacion', endpoint = null, p256dh = null, auth = null
      from public.orders o
     where o.id = s.order_id and s.ended_at is null
       and (o.status in ('entregado', 'cancelada') or o.created_at < now() - make_interval(days => c_push_days));

    -- g) 6.5 (B6.3): las alergias guardadas en una cuenta que no pidió ni las
    --    cambió en el plazo (dato de salud): se borran.
    delete from public.profile_allergens a
     where a.updated_at < now() - make_interval(months => c_allergen_months)
       and not exists (select 1 from public.orders o
                        where o.customer_id = a.user_id
                          and o.created_at >= now() - make_interval(months => c_allergen_months));
    get diagnostics v_allergens = row_count;

    -- h) F-52 (B6.6): la foto de un borrador de RRHH borrado (nómina,
    --    utilidades, salidas, ausencias, turnos) dura lo que su dato: los
    --    permisos de ausencia, el plazo de salud; lo demás, el de la nómina.
    --    Si falta un parámetro legal, avisa y lo de arriba sigue (como e).
    --    Revisión de B6.6 (F-98): como hr_anonymize_expired, no toca lo de
    --    una persona con un documento retenido por un juicio (legal_hold).
    begin
      v_payroll_years := public.legal_num('payroll_record_retention_years')::int;
      v_health_years := public.legal_num('health_record_retention_years')::int;
      delete from public.deleted_rows d
       where d.table_name in ('payroll_runs', 'payroll_adjustments', 'profit_sharing_runs',
                              'employee_termination_lines', 'work_shifts', 'employee_leaves')
         and d.deleted_at < now() - make_interval(years => case when d.table_name = 'employee_leaves'
                                                               then v_health_years else v_payroll_years end)
         and not exists (
               select 1
                 from (select public.try_uuid(d.row_data->>'employee_id') as e
                       union all
                       select public.try_uuid(x->>'employee_id')
                         from jsonb_array_elements(case when jsonb_typeof(d.row_data->'slips') = 'array'
                                                        then d.row_data->'slips' else '[]'::jsonb end) x
                       union all
                       select public.try_uuid(x->>'employee_id')
                         from jsonb_array_elements(case when jsonb_typeof(d.row_data->'lines') = 'array'
                                                        then d.row_data->'lines' else '[]'::jsonb end) x
                       union all
                       select t.employee_id from public.employee_terminations t
                        where t.id = public.try_uuid(d.row_data->>'termination_id')) ids
                where ids.e is not null and public.employee_on_legal_hold(ids.e));
    exception when others then
      raise warning 'la conservación de las fotos de RRHH falló: % / %', sqlstate, sqlerrm;
      insert into public.automation_notices (jobname, message)
      values ('retention-monthly', left('La conservación de las fotos de RRHH falló: ' || sqlerrm, 300));
    end;
  exception when others then
    raise warning 'run_scheduled_retention falló: % / %', sqlstate, sqlerrm;
    insert into public.automation_notices (jobname, message)
    values ('retention-monthly', left('La conservación falló: ' || sqlerrm, 300));
    update public.retention_runs
       set finished_at = now(), ok = false, error = left(sqlstate || ' ' || sqlerrm, 500)
     where id = v_run_id;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No se pudo ejecutar la política de conservación.', 'run_id', v_run_id);
  end;

  update public.retention_runs
     set finished_at = now(), ok = true,
         abandoned_cancelled = v_cancelled,
         contact_anonymized = coalesce(array_length(v_ids, 1), 0),
         billing_anonymized = v_billing,
         receipts_queued = v_receipts,
         hr_anonymized = v_hr,
         allergen_profiles_deleted = v_allergens
   where id = v_run_id;

  return jsonb_build_object('ok', true,
    'run_id', v_run_id,
    'abandoned_cancelled', v_cancelled,
    'contact_anonymized', coalesce(array_length(v_ids, 1), 0),
    'billing_anonymized', v_billing, 'receipts_queued', v_receipts, 'hr_anonymized', v_hr,
    'allergen_profiles_deleted', v_allergens);
end;
$fn$;

revoke all on function public.run_scheduled_retention(text, int, int) from public, anon, authenticated;
comment on function public.run_scheduled_retention(text, int, int) is
  'Política de conservación sin sesión (H08): la llama el job retention-monthly de pg_cron y, con admin, anonymize_old_orders. Deja una fila en retention_runs. Desde 8.2 también anonimiza lo vencido de RRHH (hr_anonymize_expired) en su propio bloque; desde 6.9 termina las suscripciones a los avisos que quedaron vivas; desde 6.5 (B6.3) borra las alergias guardadas en cuentas sin pedidos ni cambios en 24 meses; desde B6.6 (F-52) borra la foto de los borradores de RRHH borrados al vencer el plazo de su dato.';
