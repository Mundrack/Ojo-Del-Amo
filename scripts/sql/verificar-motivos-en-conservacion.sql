-- =====================================================================
-- F-183 · Los motivos escritos a mano también se van con el contacto
-- (migración 20261027540000, docs/02 «Conservación») · pruebas como
-- postgres (CI). Cada bloque va en una transacción que se deshace.
--
-- F-126 borraba la nota de los eventos del pedido, pero el mismo texto que
-- escribe el personal (que puede nombrar al cliente) seguía en la bitácora
-- (audit_log.detail.reason, 5 años) y en las devoluciones y los ajustes.
-- 1) Al anonimizar un pedido por el plazo de contacto: sin el texto en la
--    bitácora (queda la marca), ni en refund_requests (note, decision_note),
--    order_refunds ni order_adjustments.
-- 2) Lo mismo con la bitácora de una reserva anonimizada.
-- Las personas son sintéticas.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_admin(p_uid uuid) returns void language plpgsql as $$
declare v_session uuid := gen_random_uuid();
begin
  insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_session, p_uid, now(), now(), 'aal2');
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2', 'session_id', v_session,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())))))::text, true);
end $$;

-- ---------------------------------------------------------------------
-- 1) El pedido
-- ---------------------------------------------------------------------
begin;
do $$
declare
  c_text  constant text := 'PRUEBA F-183 Juana Sintética se fue enojada';
  v_admin uuid := gen_random_uuid();
  v_order uuid;
  v_item  uuid;
  v_r     jsonb;
begin
  insert into auth.users (id, email) values (v_admin, 'f183-' || v_admin || '@ci.test');
  update public.profiles set role = 'admin' where id = v_admin;
  insert into public.orders (customer_name, customer_phone, order_type, payment_method, status, subtotal, total)
  values ('PRUEBA F-183', '0999999183', 'para_llevar', 'efectivo', 'nueva', 4, 4) returning id into v_order;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_order, 'PRUEBA plato', 1, 4, 4) returning id into v_item;
  perform pg_temp.as_admin(v_admin);
  v_r := public.cancel_order(jsonb_build_object('order_id', v_order, 'reason_code', 'other', 'note', c_text));
  perform set_config('request.jwt.claims', '', true);
  if v_r->>'ok' is distinct from 'true'
     or not exists (select 1 from public.audit_log where target_id = v_order::text and detail::text like '%Juana%') then
    raise exception 'FALLA (preparación): cancelar con motivo debía dejarlo en la bitácora: %', v_r;
  end if;
  insert into public.refund_requests (order_id, branch_id, kind, amount, method, reason_code, requested_by, note,
                                      status, decided_at, decision_note)
  values (v_order, (select branch_id from public.orders where id = v_order), 'cancel', 4, 'efectivo', 'other',
          v_admin, c_text, 'rechazada', now(), c_text);
  insert into public.order_refunds (order_id, kind, amount, method, reason_code, authorized_by, note)
  values (v_order, 'full', 4, 'efectivo', 'other', v_admin, c_text);
  insert into public.order_adjustments (order_id, order_item_id, kind, item_snapshot, quantity, reason_code,
                                        authorized_by, note)
  values (v_order, v_item, 'courtesy', '{}'::jsonb, 1, 'other', v_admin, c_text);
  update public.orders set created_at = now() - interval '200 days', state_changed_at = now() - interval '200 days'
   where id = v_order;

  perform public.run_scheduled_retention('manual', 90, 7);
  if exists (select 1 from public.audit_log where target_id = v_order::text and detail::text like '%Juana%')
     or exists (select 1 from public.refund_requests where order_id = v_order
                 and (note is not null or decision_note is not null))
     or exists (select 1 from public.order_refunds where order_id = v_order and note is not null)
     or exists (select 1 from public.order_adjustments where order_id = v_order and note is not null) then
    raise exception 'FALLA 1: el motivo escrito a mano debía irse con el contacto';
  end if;
  if not exists (select 1 from public.audit_log where target_id = v_order::text
                  and detail->>'reason' = '[retirado por conservación]') then
    raise exception 'FALLA 1: la bitácora debía quedar con la marca en lugar del texto';
  end if;
  raise notice 'OK 1: el motivo escrito a mano se va de la bitácora, las devoluciones y los ajustes';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) La reserva
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_res    uuid;
begin
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, holder_phone,
                                   advance_plan, status, channel)
  values (v_branch, now() - interval '200 days', 2, 'PRUEBA F-183 Titular', '0999999183', 'ninguno',
          'cancelada', 'web')
  returning id into v_res;
  insert into public.audit_log (action, target_type, target_id, detail)
  values ('reservation.cancelled', 'reservation', v_res::text,
          jsonb_build_object('reason_code', 'other', 'reason', 'PRUEBA F-183 Juana Sintética llamó'));
  perform public.run_scheduled_retention('manual', 90, 7);
  if exists (select 1 from public.audit_log where target_id = v_res::text and detail::text like '%Juana%') then
    raise exception 'FALLA 2: el motivo de la reserva debía irse de la bitácora';
  end if;
  raise notice 'OK 2: el motivo escrito de una reserva también se va de la bitácora';
end $$;
rollback;
