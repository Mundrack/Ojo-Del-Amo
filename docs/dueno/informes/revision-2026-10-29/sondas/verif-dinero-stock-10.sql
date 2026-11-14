-- =====================================================================
-- Sonda verif-dinero-stock-10 (verificador adversario, lente «Dinero y stock»)
-- Se corre SOLO con: node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que siempre se deshace). Datos «PRUEBA …», sin datos
-- personales. No envía nada al SRI (ojo.sri_dispatched = '1').
--
-- Qué intenta reproducir (hallazgo dinero-stock-10, que el revisor dejó por
-- lectura de código): en la cuenta de una reserva, «Cobrar» muestra «Falta
-- cobrar» (get_charge_rule.amount_due = total − anticipo aplicado) pero manda
-- expected_total = orders.total (lib/order-flow/use-order-card.ts:69), y
-- confirm_payment solo compara ese total (20261028021000:1366-1367). Si con
-- el cuadro abierto otra persona registra un pago de la reserva
-- (register_reservation_payment → verificado → reservation_apply_advance),
-- «Falta cobrar» baja sin que cambie el total y el cobro pasa igual.
-- =====================================================================
\set ON_ERROR_STOP on
select set_config('ojo.sri_dispatched', '1', true);

create or replace function pg_temp.branch() returns uuid language sql stable as $$
  select id from public.branches where is_default and tenant_id = public.current_tenant_id() limit 1;
$$;
create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
declare v_session uuid;
begin
  if p_uid is null then
    perform set_config('request.jwt.claims', '', true);
    return;
  end if;
  select id into v_session from auth.sessions where user_id = p_uid limit 1;
  if v_session is null then
    v_session := gen_random_uuid();
    insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_session, p_uid, now(), now(), 'aal1');
  end if;
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2', 'session_id', v_session,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())) - 30)))::text,
    true);
end $$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-vds10-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;

do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_dish   uuid;
  v_res    uuid;
  v_acc    uuid;
  r        jsonb;
  v_total  numeric;
  v_seen   numeric;   -- lo que mostró «Falta cobrar» al abrir el cuadro
  v_due2   numeric;   -- lo que faltaba de verdad al confirmar
begin
  perform pg_temp.as_user(null);
  insert into public.menu_categories (key, label, sort_order) values ('prueba_sonda_vds_diez', 'PRUEBA sonda vds10', 996);
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA vds10 plato', 'prueba_sonda_vds_diez', 20.00, true, 'general') returning id into v_dish;

  perform pg_temp.as_user(v_owner);
  -- Reserva del panel para dentro de 2 horas, anticipo «mitad», todavía sin pagar.
  r := public.create_reservation(
    jsonb_build_object('client_ref', gen_random_uuid(), 'customer_name', 'PRUEBA vds10',
                       'customer_phone', '0990000099', 'reservation_at', now() + interval '2 hours',
                       'people_count', 2, 'advance_plan', 'mitad'),
    jsonb_build_array(jsonb_build_object('name', 'PRUEBA cuenta A', 'items',
      jsonb_build_array(jsonb_build_object('menu_item_id', v_dish, 'quantity', 1)))));
  raise notice '1 create_reservation: ok=% error=%', r->>'ok', r->>'error';
  v_res := (r->>'reservation_id')::uuid;
  select o.id into v_acc from public.orders o
    join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = v_res;
  select total into v_total from public.orders where id = v_acc;

  -- Pago 1 del anticipo: 5,00 en efectivo (Caja apagada en esta base: sin turno).
  r := public.register_reservation_payment(jsonb_build_object('reservation_id', v_res, 'amount', 5, 'method', 'efectivo'));
  raise notice '2 pago 1 de la reserva (5,00): ok=% error=%', r->>'ok', r->>'error';

  -- La cajera abre «Cobrar»: el cuadro pide get_charge_rule (ChargeDialog.tsx:128-140).
  r := public.get_charge_rule(v_acc);
  v_seen := (r->>'amount_due')::numeric;
  raise notice '3 cuadro «Cobrar» abierto: total=% anticipo_aplicado=% «Falta cobrar»=%',
    v_total, r->>'advance_applied', v_seen;

  -- Con el cuadro abierto, otra persona registra el pago 2 de la reserva (5,00).
  r := public.register_reservation_payment(jsonb_build_object('reservation_id', v_res, 'amount', 5, 'method', 'efectivo'));
  v_due2 := (public.get_charge_rule(v_acc)->>'amount_due')::numeric;
  raise notice '4 pago 2 con el cuadro abierto: ok=% · ahora falta de verdad=% (el total sigue en %)',
    r->>'ok', v_due2, (select total from public.orders where id = v_acc);

  -- La cajera confirma lo que vio: expected_total = order.total (use-order-card.ts:69; payments.ts:66).
  r := public.confirm_payment(jsonb_build_object('order_id', v_acc, 'from', 'pendiente',
         'expected_total', to_char(v_total, 'FM999999990.00'), 'payment_method', 'efectivo',
         'billing', jsonb_build_object('type', 'consumidor_final')));
  raise notice '5 confirm_payment(expected_total=%): ok=% error=% message=%', v_total, r->>'ok', r->>'error', r->>'message';

  raise notice '6 después: payment_status=% total=% anticipo_aplicado=% · la base espera en caja (total − anticipo)=% · la cajera cobró lo que vio=% · diferencia=%',
    (select payment_status from public.orders where id = v_acc),
    (select total from public.orders where id = v_acc),
    public.order_advance_applied(v_acc),
    (select total from public.orders where id = v_acc) - public.order_advance_applied(v_acc),
    v_seen,
    v_seen - ((select total from public.orders where id = v_acc) - public.order_advance_applied(v_acc));
  raise notice '7 contraprueba: confirm_payment con el total cambiado (expected_total = total + 1) → %',
    public.confirm_payment(jsonb_build_object('order_id', v_acc, 'from', 'pendiente',
      'expected_total', to_char(v_total + 1, 'FM999999990.00'), 'payment_method', 'efectivo'))->>'error';
end $$;
