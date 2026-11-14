-- =====================================================================
-- Revisión adversaria de P4 (3.5) y 4.2 · cancelar, anular y los vencidos
-- =====================================================================
-- Un revisor encontró (y probó en una base local) lo que las pruebas, que
-- solo usaban al dueño, no veían. Qué cambia y por qué:
--   1) ALTA · Por la API se podía regresar un pedido de la cocina a «nueva» y
--      cancelarlo: se saltaba «Anular», orders.adjust y la merma, y hasta se
--      devolvía el dinero de un entregado. orders_action_guard v3 no deja
--      volver a «nueva» (salvo reactivar un cancelado), cancel_order v2 mira
--      el historial (si la cocina empezó alguna vez, no) y void_order v2 no
--      anula un cobrado que se entregó alguna vez.
--   2) ALTA · stock_restored_at y stock_consumed se podían escribir por la
--      API y así devolver el mismo stock dos veces. Ahora el trigger
--      trg_orders_stock_guard los rechaza a todos (los maneja la base).
--   3) MEDIA · La conservación cancelaba pedidos cobrados que quedaron en la
--      cocina (cancelados y cobrados, sin devolución, sin arreglo desde P4):
--      run_scheduled_retention v3 solo cancela los que no se cobraron.
--   4) MEDIA · El movimiento «refund» quedaba a nombre de quien «pidió» (un
--      dato que manda el navegador): ahora a nombre de quien autoriza.
--   5) MEDIA · unpaid-expiry podía cancelar una transferencia con comprobante
--      que nadie verificó: cancel_expired_unpaid v2 no toca los que tienen
--      comprobante, cuenta un reactivado desde su último cambio y corre en
--      tandas de 25.
--   Bajas: un cobrado en 0 se cancela sin devolución (antes fallaba);
--   la merma de un anulado sale al promedio vigente (no se pierde valor); la
--   exención de la semilla no cancela cobrados ni devuelve dinero.
-- Idempotente: create or replace y triggers recreados. No toca datos.

-- ---------------------------------------------------------------------
-- 1) order_refund_record v2
-- ---------------------------------------------------------------------
create or replace function public.order_refund_record(
  p_order public.orders, p_reason text, p_note text, p_requester uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason_max constant int := 200;
  v_closed   boolean;
  v_session  uuid;
  v_movement uuid;
  v_id       uuid;
begin
  if p_order.payment_method = 'efectivo' and p_order.cash_session_id is not null then
    select s.status = 'closed' into v_closed from public.cash_sessions s where s.id = p_order.cash_session_id;
    if coalesce(v_closed, false) then
      select s.id into v_session from public.cash_sessions s
       where s.status = 'open' and s.branch_id = p_order.branch_id
         and s.opened_by in (p_requester, auth.uid())
       order by (s.opened_by = p_requester) desc, s.opened_at desc
       limit 1;
      if v_session is null then
        return jsonb_build_object('ok', false, 'error', 'invalid_state',
          'message', 'El turno de caja del cobro ya cerró: abre un turno en esta sucursal para devolver el efectivo.');
      end if;
      insert into public.cash_movements (session_id, kind, amount, reason, created_by,
                                         needs_approval, approved_by, approved_at)
      values (v_session, 'refund', p_order.total,
              left('Devolución del pedido ' || upper(left(p_order.id::text, 8)), c_reason_max),
              -- Revisión de P4: a nombre de quien autoriza (su sesión es la
              -- verificada); quien lo pidió queda en order_refunds, solo como dato.
              auth.uid(), false, auth.uid(), now())
      returning id into v_movement;
    end if;
  end if;
  insert into public.order_refunds (tenant_id, order_id, kind, amount, method, cash_session_id,
                                    cash_movement_id, reason_code, note, authorized_by, requested_by)
  values (coalesce((select b.tenant_id from public.branches b where b.id = p_order.branch_id),
                   public.current_tenant_id()),
          p_order.id, 'full', p_order.total, p_order.payment_method::text, p_order.cash_session_id,
          v_movement, p_reason, p_note, auth.uid(), p_requester)
  returning id into v_id;
  return jsonb_build_object('ok', true, 'refund_id', v_id, 'cash_movement', v_movement is not null);
end $$;

revoke all on function public.order_refund_record(public.orders, text, text, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) cancel_order v2
-- ---------------------------------------------------------------------
create or replace function public.cancel_order(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max  constant int := 300;
  v_order     public.orders%rowtype;
  v_id        uuid;
  v_code      text;
  v_note      text;
  v_paid      boolean;
  v_due       boolean;
  v_requester uuid;
  v_refund    jsonb;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local cancela pedidos.');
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
  if not public.order_reason_ok('cancel', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese pedido ya está cancelado.');
  end if;
  -- Revisión de P4: estar en «nueva» no basta. Si la cocina empezó alguna
  -- vez (por la API se podía regresar a «nueva»), se anula con autorización:
  -- si no, se saltaba orders.adjust y la merma.
  if v_order.status <> 'nueva'
     or exists (select 1 from public.order_events e
                 where e.order_id = v_id and e.event in ('creado', 'estado')
                   and e.to_status in ('preparando', 'motorizado', 'retirada', 'entregado')) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La cocina ya empezó: usa «Anular con autorización».');
  end if;
  v_paid := v_order.payment_status = 'pagada';
  -- Un cobrado en 0 no tiene dinero que devolver (y order_refunds pide > 0).
  v_due := v_paid and v_order.total > 0;
  if not public.is_admin()
     and not public.has_permission(case when v_paid then 'payments.refund' else 'orders.update_status' end,
                                   v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', case when v_paid
        then 'Cancelar un pedido cobrado lo autoriza el dueño o quien tiene «Revertir cobros y devolver dinero».'
        else 'Cancelar lo autoriza quien cambia el estado de los pedidos en esta sucursal, o el dueño.' end);
  end if;
  -- Todos dejan rastro con su contraseña, también el dueño (R35, respuesta 3).
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;
  v_requester := public.order_requester(p);
  if v_due then
    v_refund := public.order_refund_record(v_order, v_code, left(v_note, c_note_max), v_requester);
    if not coalesce((v_refund->>'ok')::boolean, false) then
      return v_refund;
    end if;
  end if;

  -- El motivo llega a los eventos por log_order_event v4 (solo las RPC lo ponen).
  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  update public.orders
     set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = v_code, cancelled_by = auth.uid(),
         payment_status = case when v_due then 'reembolsada'::public.payment_status else payment_status end
   where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.cancelled', 'order', v_id::text,
    jsonb_build_object('reason_code', v_code, 'reason', v_note, 'requested_by', v_requester,
                       'refund', v_due, 'total', v_order.total, 'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'order_id', v_id, 'refunded', v_due,
    'cash_movement', coalesce((v_refund->>'cash_movement')::boolean, false));
end $$;

revoke all on function public.cancel_order(jsonb) from public, anon;
grant execute on function public.cancel_order(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 3) void_order v2
-- ---------------------------------------------------------------------
create or replace function public.void_order(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max  constant int := 300;
  v_order     public.orders%rowtype;
  v_id        uuid;
  v_code      text;
  v_note      text;
  v_refund    boolean;
  v_paid      boolean;
  v_due       boolean;
  v_requester uuid;
  v_record    jsonb;
  v_r         jsonb;
  k           text;
  v           numeric;
  v_waste     boolean := false;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local anula pedidos.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_code := nullif(p->>'reason_code', '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  v_refund := coalesce(p->>'refund', '') = 'true';
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  if not public.order_reason_ok('void', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  v_paid := v_order.payment_status = 'pagada';
  if not public.is_admin() and (not public.has_permission('orders.adjust', v_order.branch_id)
       or (v_paid and not public.has_permission('payments.refund', v_order.branch_id))) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Anular lo autoriza el dueño o quien tiene «Anular, corregir y dar cortesías» (y, si está cobrado, «Revertir cobros y devolver dinero»).');
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese pedido ya está cancelado.');
  end if;
  if v_order.status = 'nueva' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La cocina todavía no empezó: usa «Cancelar».');
  end if;
  -- Revisión de P4: entregado y cobrado, también si por la API lo regresaron
  -- a otro estado (lo dice su historial).
  if v_paid and (v_order.status = 'entregado'
       or exists (select 1 from public.order_events e
                   where e.order_id = v_id and e.event in ('creado', 'estado') and e.to_status = 'entregado')) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Un pedido entregado y cobrado no se anula.');
  end if;
  -- Un cobrado en 0 no tiene dinero que devolver (y order_refunds pide > 0).
  v_due := v_paid and v_order.total > 0;
  -- Cobrado, se anula con la devolución completa: anular sin devolver
  -- dejaría el dinero sin venta.
  if v_due and not v_refund then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Este pedido está cobrado: se anula con la devolución del dinero.');
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;
  v_requester := public.order_requester(p);
  if v_due then
    v_record := public.order_refund_record(v_order, v_code, left(v_note, c_note_max), v_requester);
    if not coalesce((v_record->>'ok')::boolean, false) then
      return v_record;
    end if;
  end if;

  -- Lo que la cocina ya usó es merma: vuelve como devolución y sale como
  -- merma, insumo por insumo (el saldo no cambia, el movimiento queda).
  if v_order.stock_consumed is not null and v_order.stock_restored_at is null then
    for k, v in select key, (value #>> '{}')::numeric from jsonb_each(v_order.stock_consumed) loop
      if v > 0 then
        -- Revisión de P4: la devolución entra al promedio vigente, así la
        -- merma sale al mismo costo y el valor del inventario no cambia (al
        -- costo de la venta movía el promedio y se perdía valor).
        v_r := public.inventory_apply(k::uuid, 'devolucion', v,
                                      (select i.avg_cost from public.inventory_items i where i.id = k::uuid),
                                      v_id, null, 'Pedido anulado', now());
        if coalesce(v_r->>'ok', 'false') = 'true' then
          v_r := public.inventory_apply(k::uuid, 'merma', -v, null, v_id, null,
                                        left('Merma: pedido anulado (' || v_code || ')', 200), now());
          v_waste := true;
        end if;
      end if;
    end loop;
  end if;

  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  -- stock_restored_at en el mismo UPDATE: order_status_guard no devuelve nada.
  update public.orders
     set status = 'cancelada', cancel_kind = 'void', cancel_reason_code = v_code, cancelled_by = auth.uid(),
         stock_restored_at = case when stock_consumed is not null then coalesce(stock_restored_at, now())
                                  else stock_restored_at end,
         payment_status = case when v_due then 'reembolsada'::public.payment_status else payment_status end
   where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.voided', 'order', v_id::text,
    jsonb_build_object('reason_code', v_code, 'reason', v_note, 'requested_by', v_requester,
                       'from_status', v_order.status, 'refund', v_due, 'waste', v_waste,
                       'total', v_order.total, 'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'order_id', v_id, 'refunded', v_due, 'waste', v_waste,
    'cash_movement', coalesce((v_record->>'cash_movement')::boolean, false));
end $$;

revoke all on function public.void_order(jsonb) from public, anon;
grant execute on function public.void_order(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 4) orders_action_guard v3
-- ---------------------------------------------------------------------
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
  -- La semilla de demostración (R37): el dueño fija el estado, el cobro y la
  -- fecha real de SUS pedidos sembrados en el mismo PATCH (finalPatch de
  -- lib/demo/order-payload.ts). La marca sola no basta (la manda el
  -- navegador): hace falta también la fecha nueva, que solo el dueño cambia.
  -- Es la misma regla de orders_auto_invoice, que así tampoco la factura. Un
  -- pedido con factura nunca queda exento (invariante 10 de docs/03): un
  -- pedido de la semilla cobrado con «Cobrar» se facturó y ya no se revierte
  -- por PATCH.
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
    raise exception 'Cancelar pide el motivo y la contraseña: usa «Cancelar» o «Anular con autorización».'
      using errcode = '42501';
  end if;
  if new.cancel_kind is distinct from old.cancel_kind
     or new.cancel_reason_code is distinct from old.cancel_reason_code
     or new.cancelled_by is distinct from old.cancelled_by then
    raise exception 'La cancelación solo la registran «Cancelar» y «Anular con autorización».'
      using errcode = '42501';
  end if;
  -- Un pedido anulado o con el dinero devuelto no se reactiva: se crea otro.
  if old.status = 'cancelada' and new.status is distinct from 'cancelada'
     and (old.cancel_kind = 'void' or old.payment_status = 'reembolsada') then
    raise exception 'Un pedido anulado o con el dinero devuelto no se reactiva: crea un pedido nuevo.'
      using errcode = '42501';
  end if;
  -- Revisión de P4: la cocina no «des-empieza». Por la API un pedido no vuelve
  -- a «nueva» (salvo reactivar uno cancelado): si no, «Cancelar» se saltaba
  -- «Anular con autorización» y la merma.
  if new.status = 'nueva' and old.status not in ('nueva', 'cancelada') then
    raise exception 'Un pedido que la cocina ya empezó no vuelve a «Nueva».' using errcode = '42501';
  end if;
  if new.payment_status is distinct from old.payment_status then
    if new.payment_status = 'pagada' then
      raise exception 'El cobro se registra con «Cobrar», que pide el comprobante.' using errcode = '42501';
    elsif old.payment_status = 'pagada' and new.payment_status = 'pendiente' then
      raise exception 'Revertir un cobro pide el motivo y la contraseña de quien autoriza: usa «Revertir pago».'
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

-- ---------------------------------------------------------------------
-- 5) orders_stock_guard · el stock del pedido no se toca por la API
-- ---------------------------------------------------------------------
create or replace function public.orders_stock_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  -- El snapshot de lo descontado y si ya se devolvió los manejan
  -- create_order, order_status_guard y void_order (como postgres). Por la
  -- API (también el dueño) se devolvía el mismo stock dos veces.
  if current_user = 'authenticated' then
    raise exception 'El stock del pedido lo maneja la base: no se cambia por la API.' using errcode = '42501';
  end if;
  return new;
end $$;

comment on function public.orders_stock_guard() is
  'Revisión de P4: rechaza por la API (rol authenticated, también el dueño) los cambios de orders.stock_consumed y stock_restored_at; los manejan create_order, order_status_guard y void_order.';
revoke all on function public.orders_stock_guard() from public, anon, authenticated;

-- UPDATE OF mira las columnas que trae el UPDATE (el PATCH), no lo que cambian
-- otros triggers: order_status_guard sigue fijando stock_restored_at al
-- cancelar o reactivar.
drop trigger if exists trg_orders_stock_guard on public.orders;
create trigger trg_orders_stock_guard
  before update of stock_consumed, stock_restored_at
  on public.orders
  for each row execute function public.orders_stock_guard();

-- ---------------------------------------------------------------------
-- 6) cancel_expired_unpaid v2
-- ---------------------------------------------------------------------
create or replace function public.cancel_expired_unpaid()
returns int
language plpgsql security definer
set search_path = public
as $$
declare
  -- Una tanda por corrida: lo que quede, en la siguiente (15 minutos). Corta
  -- (revisión de P4): cada cancelación bloquea sus insumos al devolverlos y la
  -- corrida es una sola transacción; así compite poco con create_order.
  c_batch constant int := 25;
  v_days  int := greatest(coalesce((select public.try_int(value #>> '{}') from public.app_settings
                                     where key = 'abandoned_new_days'), 3), 1);
  v_id    uuid;
  v_count int := 0;
begin
  for v_id in
    select id from public.orders
     where status = 'nueva' and payment_status = 'pendiente' and anonymized_at is null
       -- Revisión de P4: una transferencia con comprobante ya pagó aunque nadie
       -- la haya verificado (eso es de 6.4); y un pedido reactivado cuenta
       -- desde su último cambio de estado.
       and payment_receipt_url is null
       and greatest(created_at, coalesce(reservation_at, created_at), coalesce(state_changed_at, created_at))
           < now() - make_interval(days => v_days)
     order by created_at, id
     limit c_batch
       for update skip locked
  loop
    begin
      -- El motivo llega al evento por log_order_event (como en cancel_order).
      perform set_config('ojo.order_reason', 'payment_not_received', true);
      perform set_config('ojo.order_reason_note',
        format('Anulado solo: pasaron %s días sin pago (Configuración → Datos).', v_days), true);
      update public.orders
         set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = 'payment_not_received'
       where id = v_id and status = 'nueva' and payment_status = 'pendiente';
      v_count := v_count + 1;
    exception when others then
      raise warning 'cancel_expired_unpaid no pudo cancelar %: % / %', v_id, sqlstate, sqlerrm;
    end;
  end loop;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  return v_count;
end $$;

revoke all on function public.cancel_expired_unpaid() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 7) run_scheduled_retention v3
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
  v_uid        uuid := auth.uid();
  v_run_id     bigint;
  v_ids        uuid[];
  v_billing    int := 0;
  v_receipts   int := 0;
  v_cancelled  int := 0;
  v_other_days int;
  v_id         uuid;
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
         and greatest(created_at, coalesce(reservation_at, created_at)) < now() - make_interval(days => greatest(v_other_days, 1))
    loop
      begin
        update public.orders set status = 'cancelada' where id = v_id;
        v_cancelled := v_cancelled + 1;
      exception when others then
        raise warning 'run_scheduled_retention no pudo cancelar %: % / %', v_id, sqlstate, sqlerrm;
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

    -- d) Facturación, pasados los años de obligación tributaria.
    update public.orders
       set customer_name = 'Cliente', billing_name = null, billing_id = null,
           billing_email = null, billing_address = null
     where billing_type = 'factura'
       and created_at < now() - make_interval(years => p_billing_years)
       and (customer_name <> 'Cliente' or billing_name is not null or billing_id is not null
            or billing_email is not null or billing_address is not null);
    get diagnostics v_billing = row_count;
  exception when others then
    raise warning 'run_scheduled_retention falló: % / %', sqlstate, sqlerrm;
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
         receipts_queued = v_receipts
   where id = v_run_id;

  return jsonb_build_object('ok', true,
    'run_id', v_run_id,
    'abandoned_cancelled', v_cancelled,
    'contact_anonymized', coalesce(array_length(v_ids, 1), 0),
    'billing_anonymized', v_billing, 'receipts_queued', v_receipts);
end;
$fn$;

revoke all on function public.run_scheduled_retention(text, int, int) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 8) cash_voids v2 · una devolución cuenta una vez
-- ---------------------------------------------------------------------
-- Revisión de P4 (baja): cancelar un pedido cobrado en efectivo deja dos
-- eventos (el estado a «cancelada» y el cobro a «reembolsada», en el mismo
-- instante) y, si el turno del cobro ya cerró, también su movimiento
-- «refund»: contaba tres veces y una sola devolución legítima disparaba la
-- alerta de caja (3 por defecto). Ahora cuenta el «reembolsado»: se omite la
-- cancelación de ese mismo instante y el «refund» ligado a order_refunds.
create or replace function public.cash_voids(p_since timestamptz)
returns table (at timestamptz, kind text, order_id uuid, person uuid, total numeric,
               branch_id uuid, cash_session_id uuid, note text)
language sql stable security definer
set search_path = public
as $$
  select e.at,
         case when e.event = 'estado' then 'cancelado'
              when e.event = 'pago' then 'reembolsado'
              when e.event = 'eliminado' then 'eliminado'
              else 'cambio_de_pago' end,
         e.order_id, e.actor, coalesce(e.total, o.total),
         o.branch_id, coalesce(e.cash_session_id, o.cash_session_id), e.note
    from public.order_events e
    left join public.orders o on o.id = e.order_id
   where e.at >= p_since and e.actor is not null
     and ((e.event = 'estado' and e.to_status = 'cancelada'
           and coalesce(e.payment_method, o.payment_method::text) = 'efectivo'
           and not exists (select 1 from public.order_events r
                            where r.order_id = e.order_id and r.event = 'pago'
                              and r.to_payment = 'reembolsada' and r.at = e.at))
       or (e.event = 'pago' and e.to_payment = 'reembolsada'
           and coalesce(e.payment_method, o.payment_method::text) = 'efectivo')
       or (e.event = 'eliminado' and e.payment_method = 'efectivo')
       or (e.event = 'metodo' and e.note like 'efectivo →%'))
  union all
  select m.created_at, 'devolucion_caja', null, m.created_by, m.amount, s.branch_id, m.session_id, m.reason
    from public.cash_movements m join public.cash_sessions s on s.id = m.session_id
   where m.created_at >= p_since and m.kind = 'refund' and m.rejected_at is null
     and not exists (select 1 from public.order_refunds r where r.cash_movement_id = m.id);
$$;

revoke all on function public.cash_voids(timestamptz) from public, anon, authenticated;
