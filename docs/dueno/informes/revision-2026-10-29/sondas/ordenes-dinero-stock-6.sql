-- =====================================================================
-- Sonda ordenes-dinero-stock-6 (E3, lente «Dinero y stock», filas O6, O9 y O18)
-- Se corre SOLO con: node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que siempre se deshace). Datos «PRUEBA …». No envía
-- nada al SRI (ojo.sri_dispatched = '1').
--
-- Qué reproduce: Finanzas → Flujo de caja (finance_cashflow) borra hacia
-- atrás lo que se devuelve de un pedido, como hacía F-198 con el anticipo:
--  A) Un pedido cobrado AYER (paid_at movido a ayer dentro de la sonda) y
--     devuelto HOY entero (duplicado, dos pasos): la entrada de ayer
--     desaparece y hoy no sale nada.
--  B) Otro cobrado ayer al que hoy se le quita un plato: la entrada de ayer
--     baja y hoy no sale nada.
-- (docs/38 §4 dice «entradas = pedidos cobrados por FECHA DE COBRO» y solo
-- cuenta como salida los anticipos devueltos.)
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
  insert into auth.users (id, email) values (v_id, 'sonda-ds6-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Mover fechas sin disparadores (como pg_temp.force de verificar-agregar-platos-ticket.sql).
create or replace function pg_temp.force(p_order uuid, p_set text) returns void language plpgsql as $$
begin
  set local session_replication_role = replica;
  execute format('update public.orders set %s where id = %L', p_set, p_order);
  set local session_replication_role = origin;
end $$;
create or replace function pg_temp.paid_order(p_dish uuid, p_qty int) returns uuid language plpgsql as $$
declare r jsonb;
begin
  r := public.create_order(
    jsonb_build_object('client_ref', gen_random_uuid(), 'customer_name', 'PRUEBA sonda flujo',
      'order_type', 'para_llevar', 'status', 'preparando', 'payment_status', 'pagada',
      'payment_method', 'efectivo', 'billing_type', 'consumidor_final', 'branch_id', pg_temp.branch()),
    jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', p_qty)));
  if r->>'ok' is distinct from 'true' then raise exception 'no se creó: %', r; end if;
  return (r->>'order_id')::uuid;
end $$;
create or replace function pg_temp.flow(p_day date) returns text language sql as $$
  select format('entradas=%s devoluciones=%s', d->>'inflow', d->>'refunds')
    from jsonb_array_elements(public.finance_cashflow(p_day, p_day)->'data') d;
$$;

do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_dish  uuid;
  v_a     uuid;
  v_b     uuid;
  v_line  uuid;
  v_y     date := (now() at time zone 'America/Guayaquil')::date - 1;
  v_t     date := (now() at time zone 'America/Guayaquil')::date;
  v_req   jsonb;
  r       jsonb;
  v_before text;
begin
  perform pg_temp.as_user(null);
  insert into public.menu_categories (key, label, sort_order) values ('prueba_sonda_dinero_seis', 'PRUEBA sonda ds6', 993);
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA ds6 plato', 'prueba_sonda_dinero_seis', 15.00, true, 'general') returning id into v_dish;

  perform pg_temp.as_user(v_owner);
  v_before := pg_temp.flow(v_y);
  v_a := pg_temp.paid_order(v_dish, 1);
  v_b := pg_temp.paid_order(v_dish, 2);
  -- La factura que sale al confirmar (diferida), y autorizada como si el SRI respondiera.
  set constraints public.trg_orders_auto_invoice immediate;
  set constraints public.trg_orders_auto_invoice deferred;
  perform pg_temp.as_user(null);
  update public.electronic_invoices set status = 'autorizada' where order_id in (v_a, v_b) and doc_type = '01';
  perform pg_temp.force(v_a, format('paid_at = %L, created_at = %L', now() - interval '1 day', now() - interval '1 day'));
  perform pg_temp.force(v_b, format('paid_at = %L, created_at = %L', now() - interval '1 day', now() - interval '1 day'));
  perform pg_temp.as_user(v_owner);
  raise notice '0 ayer sin los pedidos de la sonda: %', v_before;
  raise notice '1 cobrados ayer A (15,00) y B (30,00) · ayer: % · hoy: %', pg_temp.flow(v_y), pg_temp.flow(v_t);

  -- A) Devolución completa hoy (duplicado, dos pasos; el dueño hace los dos).
  v_req := public.request_refund(jsonb_build_object('order_id', v_a, 'reason_code', 'duplicate'));
  r := public.decide_refund(jsonb_build_object('request_id', v_req->>'request_id', 'approve', true));
  raise notice '2 A devuelto hoy (%): ayer: % · hoy: %', r->>'ok', pg_temp.flow(v_y), pg_temp.flow(v_t);

  -- B) Hoy se quita uno de sus dos platos (la cocina «empezó»: no por arrepentimiento).
  select id into v_line from public.order_items where order_id = v_b and menu_item_id = v_dish;
  v_req := public.request_item_removal(jsonb_build_object('order_id', v_b, 'item_id', v_line, 'quantity', 1,
                                                          'reason_code', 'defective_not_replaceable'));
  r := public.decide_refund(jsonb_build_object('request_id', v_req->>'request_id', 'approve', true));
  raise notice '3 B sin un plato hoy (%; devuelto %): ayer: % · hoy: %', r->>'ok', r->>'amount',
    pg_temp.flow(v_y), pg_temp.flow(v_t);
  raise notice '4 lo que registra la base de esas devoluciones (order_refunds): %',
    (select string_agg(x.kind || ' ' || x.amount || ' ' || x.method, ', ' order by x.created_at)
       from public.order_refunds x where x.order_id in (v_a, v_b));
end $$;
