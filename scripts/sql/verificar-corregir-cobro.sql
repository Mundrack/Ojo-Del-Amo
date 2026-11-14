-- =====================================================================
-- D100 · Corregir la forma de pago de un cobro, con o sin factura, como
-- dice la ley (F-256) · pruebas como postgres (CI y npm run ci:local;
-- migración 20261030150000, docs/03 y docs/22). Cada bloque va en una
-- transacción que se deshace: las cuentas, los turnos, los pedidos y las
-- facturas de prueba también. Nada sale al SRI: las facturas son del
-- ambiente de pruebas y, donde se mira el envío inmediato, la petición a
-- pg_net se deshace con el bloque.
--
-- 0) Permisos: request_payment_fix la ejecuta authenticated (no anon ni
--    public); las cuatro internas, nadie por la API; todas SECURITY DEFINER
--    con search_path = public. Los CHECK nuevos (el tipo payment_fix, la
--    forma correcta solo en él y distinta de la que tenía, la causa
--    payment_fix) existen y se cumplen.
-- 1) La forma y los estados: sin sesión y un cliente, forbidden; un pedido
--    que no existe, not_found; quien no cobra, forbidden; la forma que no
--    es de la lista o la misma, la nota corta o larga, invalid_input; sin
--    cobrar, cancelado, en línea o con otra solicitud pendiente,
--    invalid_state.
-- 2) Sin factura, con Caja: la caja pide de efectivo a tarjeta desde su
--    turno; no lo autoriza ella misma; el gerente con la contraseña vieja,
--    password_required; con la de ahora sí: la forma de pago cambia, el
--    pedido sale del turno (la caja espera menos), el evento `metodo` lleva
--    el motivo y la nota, la bitácora la corrección, la solicitud queda
--    autorizada y las alertas de caja la cuentan a nombre de la caja. A
--    efectivo sin turno abierto, cash_session_required; con turno, el
--    pedido entra a ese turno. Con el turno del cobro cerrado no se pide; si
--    cierra entre pedir y autorizar, la solicitud vence.
-- 3) Factura por enviar: se rectifica la misma (mismo número y clave), con
--    la forma nueva, de vuelta en la cola, con su intento «corrección» y el
--    envío inmediato; si ya decía esa forma, no se toca. La cuenta de una
--    reserva con anticipo recalcula sus dos formas de pago.
-- 4) Devuelta y no autorizada: se rectifican igual, sin perder cuándo se
--    rechazaron. Firmada, recibida o reservada por el firmador: no se pide;
--    si sale al SRI entre pedir y autorizar, no cambia nada y la solicitud
--    sigue pendiente.
-- 5) Autorizada con datos: factura nueva al mismo comprador con la forma
--    correcta; la vieja queda autorizada y sin pedido; su nota de crédito
--    por el total queda por revisar y, emitida, conserva el pedido. Si la
--    factura nueva no saldría al mismo comprador, si ya hay una nota por
--    revisar o si el ambiente cambió, no cambia nada.
-- 6) Autorizada a consumidor final: solo la caja; la factura queda como
--    salió y una solicitud bloqueada con la regla del SRI (una sola, aunque
--    se corrija dos veces).
-- 7) Lo demás: el gerente sin «Revertir cobros…», forbidden; rechazar pide
--    la nota; quien pidió la retira; a las 72 h vence sola; el PATCH de la
--    forma de pago sigue rechazado, también al dueño; revertir un cobro con
--    factura sigue respondiendo has_invoice; la tarjeta ve la forma pedida.
-- Sin la migración, request_payment_fix no existe y cada bloque falla.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.branch() returns uuid language sql stable as $$
  select id from public.branches where is_default and tenant_id = public.current_tenant_id() limit 1;
$$;
create or replace function pg_temp.register() returns uuid language sql stable as $$
  select id from public.cash_registers
   where branch_id = pg_temp.branch() and kind = 'pos' and active order by created_at limit 1;
$$;
-- La identificación de prueba de un comprador con datos (la de las otras suites).
create or replace function pg_temp.ced() returns text language sql immutable as $$
  select '1710034065';
$$;
-- Una sesión viva con la contraseña de hace p_age segundos (null: sin sesión).
create or replace function pg_temp.as_user(p_uid uuid, p_age int default 30) returns void
language plpgsql as $$
declare v_sess uuid := gen_random_uuid();
begin
  if p_uid is null then
    perform set_config('request.jwt.claims', '', true);
    return;
  end if;
  insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_sess, p_uid, now(), now(), 'aal2');
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2', 'session_id', v_sess,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())) - p_age)))::text,
    true);
end $$;
create or replace function pg_temp.mk_client() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'd100-' || v_id || '@ci.test');
  return v_id;
end $$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_client();
begin
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Personal con solo esos permisos en la sucursal principal.
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_client(); v_role uuid; k text;
begin
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal D100', 'd100-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol D100 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, pg_temp.branch());
  return v_id;
end $$;
-- Un turno de caja de esa persona en la caja principal, abierto o cerrado.
create or replace function pg_temp.shift(p_owner uuid, p_open boolean default true) returns uuid
language plpgsql as $$
declare v_id uuid;
begin
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opening_float, status,
                                    expected_cash, counted_cash, closed_at, closed_by)
  values (pg_temp.register(), pg_temp.branch(), p_owner, 10,
          case when p_open then 'open' else 'closed' end,
          case when p_open then null else 0 end, case when p_open then null else 0 end,
          case when p_open then null else now() end, case when p_open then null else p_owner end)
  returning id into v_id;
  return v_id;
end $$;
-- Facturación (ambiente de pruebas, emisor completo, tarjeta 19, tope de
-- consumidor final 500, sin servicio) y Caja, como pida el bloque; con
-- Facturación, los puntos de emisión 01 y 04 de la caja principal. Sin sesión.
create or replace function pg_temp.modules(p_billing boolean, p_caja boolean) returns void
language plpgsql as $$
declare
  v_entity uuid := (select legal_entity_id from public.branches where id = pg_temp.branch());
  v_estab  uuid;
begin
  insert into public.module_switches (key, enabled) values ('module_facturacion', p_billing)
  on conflict (tenant_id, key) do update set enabled = p_billing;
  insert into public.module_switches (key, enabled) values ('module_caja', p_caja)
  on conflict (tenant_id, key) do update set enabled = p_caja;
  if not p_billing then
    return;
  end if;
  update public.legal_entities set ruc = '1790000000001', regime = 'general' where id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, environment, final_consumer_cap,
                                          card_payment_code)
  values (v_entity, 'Prueba de la CI', 1, 500, '19')
  on conflict (legal_entity_id) do update
    set head_office_address = excluded.head_office_address, environment = 1, final_consumer_cap = 500,
        tourism_registry = false, service_charge_pct = 0, card_payment_code = '19';
  insert into public.sri_establishments (branch_id, code, address)
  values (pg_temp.branch(), '001', 'Prueba de la CI')
  on conflict (branch_id) do update set address = excluded.address
  returning id into v_estab;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, pg_temp.register(), '941', 1, '01'), (v_estab, pg_temp.register(), '941', 1, '04')
  on conflict (cash_register_id, environment, doc_type) do nothing;
end $$;
-- Un pedido del local ya cobrado con esa forma de pago y ese total (un
-- plato), en ese turno de caja; con comprador «ced» (cédula) o «ruc», o a
-- consumidor final. La factura automática corre al pasar a «immediate»,
-- como al confirmar la transacción del cobro. Sin sesión.
create or replace function pg_temp.paid(p_method text, p_total numeric, p_shift uuid default null,
                                        p_buyer text default null) returns uuid
language plpgsql as $$
declare v_id uuid;
begin
  perform pg_temp.as_user(null);
  set constraints all deferred;
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             branch_id, cash_session_id, billing_type, billing_name, billing_email)
  values ('PRUEBA D100', 'restaurante', 'entregado', 'pagada', p_method::public.payment_method, p_total, p_total,
          pg_temp.branch(), p_shift,
          case when p_buyer is null then 'consumidor_final' else 'factura' end::public.billing_type,
          case when p_buyer is not null then 'COMPRADOR DE PRUEBA D100' end,
          case when p_buyer is not null then 'd100-comprador@ci.test' end)
  returning id into v_id;
  if p_buyer = 'ced' then
    update public.orders set billing_id = pg_temp.ced() where id = v_id;
  elsif p_buyer = 'ruc' then
    update public.orders set billing_id = '1799999999001' where id = v_id;
  end if;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_id, 'Plato D100', 1, p_total, p_total);
  set constraints all immediate;
  return v_id;
end $$;
create or replace function pg_temp.inv(p_order uuid) returns public.electronic_invoices language sql as $$
  select * from public.electronic_invoices where order_id = p_order and doc_type = '01';
$$;
create or replace function pg_temp.ask(p_order uuid, p_method text,
                                       p_note text default 'PRUEBA: se anotó mal la forma de pago')
returns jsonb language plpgsql as $$
begin
  return public.request_payment_fix(jsonb_build_object('order_id', p_order, 'new_method', p_method,
                                                        'note', p_note));
end $$;
create or replace function pg_temp.decide(p_req jsonb, p_approve boolean, p_note text default null)
returns jsonb language sql as $$
  select public.decide_refund(jsonb_build_object('request_id', p_req->>'request_id', 'approve', p_approve,
           'note', coalesce(p_note, case when p_approve then null else 'PRUEBA no se autoriza' end)));
$$;
-- Lo que no cambia si no se corrige: el pedido, su factura y sus solicitudes.
create or replace function pg_temp.snap(p_order uuid) returns jsonb language sql as $$
  select jsonb_build_object(
    'method', o.payment_method, 'shift', o.cash_session_id, 'payment', o.payment_status, 'total', o.total,
    'invoices', (select jsonb_agg(jsonb_build_array(i.id, i.status, i.payment_code, i.payments, i.order_id,
                                                     i.replaced_order_id, i.claimed_until) order by i.id)
                   from public.electronic_invoices i where i.order_id = o.id or i.replaced_order_id = o.id),
    'credit_requests', (select count(*) from public.credit_note_requests c where c.order_id = o.id),
    'events', (select count(*) from public.order_events e where e.order_id = o.id and e.event = 'metodo'))
    from public.orders o where o.id = p_order;
$$;

-- ---------------------------------------------------------------------
-- 0) Permisos y CHECK
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_fn  text;
  v_ord uuid;
begin
  if has_function_privilege('anon', 'public.request_payment_fix(jsonb)', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.request_payment_fix(jsonb)', 'EXECUTE') then
    raise exception 'FALLA §0: request_payment_fix la ejecuta authenticated y no anon (el control va adentro)';
  end if;
  if exists (select 1 from pg_proc p cross join lateral aclexplode(p.proacl) a
              where p.oid = 'public.request_payment_fix(jsonb)'::regprocedure
                and a.grantee = 0 and a.privilege_type = 'EXECUTE') then
    raise exception 'FALLA §0: public no debe tener EXECUTE sobre request_payment_fix';
  end if;
  foreach v_fn in array array['public.sri_payment_code(uuid, text, text)',
                              'public.sri_invoice_payments(uuid, text, numeric, text)',
                              'public.order_payment_fix_case(public.orders)',
                              'public.order_payment_fix_apply(public.orders, public.refund_requests)',
                              'public.cash_voids(timestamptz)'] loop
    if has_function_privilege('authenticated', v_fn, 'EXECUTE') or has_function_privilege('anon', v_fn, 'EXECUTE')
       or exists (select 1 from pg_proc p cross join lateral aclexplode(p.proacl) a
                   where p.oid = v_fn::regprocedure and a.grantee = 0 and a.privilege_type = 'EXECUTE') then
      raise exception 'FALLA §0: % es interna (sin EXECUTE por la API)', v_fn;
    end if;
  end loop;
  foreach v_fn in array array['public.request_payment_fix(jsonb)', 'public.decide_refund(jsonb)',
                              'public.sri_payment_code(uuid, text, text)',
                              'public.sri_invoice_payments(uuid, text, numeric, text)',
                              'public.order_payment_fix_case(public.orders)',
                              'public.order_payment_fix_apply(public.orders, public.refund_requests)',
                              'public.order_refund_request(public.orders)', 'public.cash_voids(timestamptz)',
                              'public.prepare_invoice(uuid)', 'public.issue_credit_note(jsonb)',
                              'public.log_order_event()'] loop
    if (select prosecdef from pg_proc where oid = v_fn::regprocedure) is not true
       or not exists (select 1 from pg_proc where oid = v_fn::regprocedure
                         and 'search_path=public' = any(proconfig)) then
      raise exception 'FALLA §0: % debe ser SECURITY DEFINER con search_path = public', v_fn;
    end if;
  end loop;
  foreach v_fn in array array['public.decide_refund(jsonb)', 'public.order_refund_request(public.orders)',
                              'public.prepare_invoice(uuid)', 'public.issue_credit_note(jsonb)'] loop
    if not has_function_privilege('authenticated', v_fn, 'EXECUTE') or has_function_privilege('anon', v_fn, 'EXECUTE') then
      raise exception 'FALLA §0: % sigue siendo de authenticated y no de anon', v_fn;
    end if;
  end loop;
  if (select pg_get_constraintdef(oid) from pg_constraint
       where conrelid = 'public.refund_requests'::regclass and conname = 'refund_requests_kind_check') not like '%payment_fix%'
     or (select pg_get_constraintdef(oid) from pg_constraint
          where conrelid = 'public.credit_note_requests'::regclass and conname = 'credit_note_requests_cause_check') not like '%payment_fix%' then
    raise exception 'FALLA §0: el tipo y la causa payment_fix están en sus CHECK';
  end if;
  -- Los CHECK se cumplen: una corrección sin forma o con la misma, y una forma en otro tipo, no entran.
  perform pg_temp.modules(false, false);
  v_ord := pg_temp.paid('efectivo', 10);
  begin
    insert into public.refund_requests (branch_id, order_id, kind, amount, method, reason_code, requested_by)
    values (pg_temp.branch(), v_ord, 'payment_fix', 10, 'efectivo', 'wrong_method', pg_temp.mk_client());
    raise exception 'FALLA §0: una corrección sin forma de pago entró';
  exception when check_violation then null;
  end;
  begin
    insert into public.refund_requests (branch_id, order_id, kind, amount, method, new_method, reason_code, requested_by)
    values (pg_temp.branch(), v_ord, 'payment_fix', 10, 'efectivo', 'efectivo', 'wrong_method', pg_temp.mk_client());
    raise exception 'FALLA §0: una corrección a la misma forma de pago entró';
  exception when check_violation then null;
  end;
  begin
    insert into public.refund_requests (branch_id, order_id, kind, amount, method, new_method, reason_code, requested_by)
    values (pg_temp.branch(), v_ord, 'revert', 10, 'efectivo', 'tarjeta', 'wrong_method', pg_temp.mk_client());
    raise exception 'FALLA §0: una forma correcta en otro tipo de solicitud entró';
  exception when check_violation then null;
  end;
  raise notice 'OK §0: request_payment_fix solo para authenticated; las internas sin EXECUTE; todas definer con search_path fijo; los CHECK nuevos se cumplen';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 1) La forma y los estados (sin Facturación ni Caja)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_client uuid := pg_temp.mk_client();
  v_cook   uuid := pg_temp.mk_staff(array['orders.view', 'orders.update_status']);
  v_cash   uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm']);
  v_ord    uuid;
  v_unpaid uuid;
  r        jsonb;
begin
  perform pg_temp.modules(false, false);
  v_ord := pg_temp.paid('efectivo', 12);

  perform pg_temp.as_user(null);
  r := pg_temp.ask(v_ord, 'tarjeta');
  if r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §1a: sin sesión, forbidden: %', r;
  end if;
  perform pg_temp.as_user(v_client);
  r := pg_temp.ask(v_ord, 'tarjeta');
  if r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §1a: un cliente recibe forbidden: %', r;
  end if;
  perform pg_temp.as_user(v_cash);
  r := pg_temp.ask(gen_random_uuid(), 'tarjeta');
  if r->>'error' is distinct from 'not_found' then
    raise exception 'FALLA §1b: un pedido que no existe, not_found: %', r;
  end if;
  r := public.request_payment_fix('[]'::jsonb);
  if r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §1b: sin un objeto, invalid_input: %', r;
  end if;
  perform pg_temp.as_user(v_cook);
  r := pg_temp.ask(v_ord, 'tarjeta');
  if r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §1c: quien no cobra ni devuelve, forbidden: %', r;
  end if;

  perform pg_temp.as_user(v_cash);
  r := pg_temp.ask(v_ord, 'cheque');
  if r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §1d: una forma que no es de la lista, invalid_input: %', r;
  end if;
  r := pg_temp.ask(v_ord, 'efectivo');
  if r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §1d: la misma forma de pago, invalid_input: %', r;
  end if;
  r := pg_temp.ask(v_ord, 'tarjeta', 'ab');
  if r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §1d: una nota de 2 caracteres, invalid_input: %', r;
  end if;
  r := pg_temp.ask(v_ord, 'tarjeta', repeat('x', 301));
  if r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §1d: una nota de 301 caracteres, invalid_input: %', r;
  end if;
  r := pg_temp.ask(v_ord, 'tarjeta', null);
  if r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §1d: sin nota, invalid_input: %', r;
  end if;

  -- Sin cobrar, cancelado y en línea.
  perform pg_temp.as_user(null);
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total, branch_id)
  values ('PRUEBA D100', 'restaurante', 'nueva', 'pendiente', 'efectivo', 5, 5, pg_temp.branch())
  returning id into v_unpaid;
  perform pg_temp.as_user(v_cash);
  r := pg_temp.ask(v_unpaid, 'tarjeta');
  if r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §1e: sin cobrar, invalid_state: %', r;
  end if;
  perform pg_temp.as_user(null);
  update public.orders set online_payment = true where id = v_ord;
  perform pg_temp.as_user(v_cash);
  r := pg_temp.ask(v_ord, 'transferencia');
  if r->>'error' is distinct from 'invalid_state' or r->>'message' not like '%PayPhone%' then
    raise exception 'FALLA §1e: pagado en línea, invalid_state con PayPhone: %', r;
  end if;
  perform pg_temp.as_user(null);
  update public.orders set online_payment = false where id = v_ord;
  update public.orders set status = 'cancelada' where id = v_unpaid;
  update public.orders set payment_status = 'pagada' where id = v_unpaid;
  perform pg_temp.as_user(v_cash);
  r := pg_temp.ask(v_unpaid, 'tarjeta');
  if r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §1e: cancelado, invalid_state: %', r;
  end if;

  -- Con otra solicitud pendiente no se pide otra.
  r := pg_temp.ask(v_ord, 'tarjeta');
  if r->>'ok' is distinct from 'true' or r->>'kind' <> 'payment_fix' or r->>'case' <> 'no_invoice'
     or r->>'from' <> 'efectivo' or r->>'to' <> 'tarjeta' then
    raise exception 'FALLA §1f: la caja pide la corrección: %', r;
  end if;
  r := pg_temp.ask(v_ord, 'transferencia');
  if r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §1f: con otra solicitud pendiente, invalid_state: %', r;
  end if;
  if (select payment_method from public.orders where id = v_ord) <> 'efectivo' then
    raise exception 'FALLA §1f: pedirla no cambia la forma de pago';
  end if;
  raise notice 'OK §1: quién, la forma de lo que se pide y los estados que no se corrigen';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Sin factura, con Caja: los dos pasos y el turno
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cash    uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm']);
  v_cash2   uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm']);
  v_boss    uuid := pg_temp.mk_staff(array['orders.view', 'payments.refund']);
  v_s1      uuid;
  v_s2      uuid;
  v_ord     uuid;
  v_card    uuid;
  v_before  numeric;
  v_req     jsonb;
  r         jsonb;
  v_e       public.order_events%rowtype;
begin
  perform pg_temp.modules(false, true);
  v_s1 := pg_temp.shift(v_cash);
  v_ord := pg_temp.paid('efectivo', 18.40, v_s1);
  v_before := public.cash_expected(v_s1);

  perform pg_temp.as_user(v_cash);
  v_req := pg_temp.ask(v_ord, 'tarjeta', 'PRUEBA: pagó con tarjeta y se marcó efectivo');
  if v_req->>'ok' is distinct from 'true' or v_req->>'case' <> 'no_invoice' then
    raise exception 'FALLA §2a: la caja pide de efectivo a tarjeta: %', v_req;
  end if;
  if (select cash_session_id from public.refund_requests where id = (v_req->>'request_id')::uuid) is distinct from v_s1
     or (select new_method from public.refund_requests where id = (v_req->>'request_id')::uuid) <> 'tarjeta'
     or not exists (select 1 from public.audit_log a where a.action = 'orders.payment_fix_requested'
                     and a.target_id = v_ord::text and a.detail->>'to' = 'tarjeta') then
    raise exception 'FALLA §2a: la solicitud guarda el turno del cobro y la forma pedida, y queda en la bitácora';
  end if;
  r := pg_temp.decide(v_req, true);
  if r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §2b: quien lo pidió no lo autoriza: %', r;
  end if;
  perform pg_temp.as_user(v_boss, 400);
  r := pg_temp.decide(v_req, true);
  if r->>'error' is distinct from 'password_required' then
    raise exception 'FALLA §2b: con la contraseña de hace más de 5 minutos, password_required: %', r;
  end if;
  perform pg_temp.as_user(v_boss);
  r := pg_temp.decide(v_req, true);
  if r->>'ok' is distinct from 'true' or (r->>'fixed')::boolean is not true or r->>'case' <> 'no_invoice'
     or r->>'from' <> 'efectivo' or r->>'to' <> 'tarjeta' then
    raise exception 'FALLA §2c: el gerente autoriza la corrección: %', r;
  end if;
  if (select payment_method from public.orders where id = v_ord) <> 'tarjeta'
     or (select cash_session_id from public.orders where id = v_ord) is not null
     or public.cash_expected(v_s1) <> v_before - 18.40 then
    raise exception 'FALLA §2c: la forma de pago cambia y el pedido sale del turno (la caja espera % y no %)',
      public.cash_expected(v_s1), v_before - 18.40;
  end if;
  select * into v_e from public.order_events e where e.order_id = v_ord and e.event = 'metodo' order by e.id desc limit 1;
  if v_e.id is null or v_e.reason_code is distinct from 'wrong_method'
     or v_e.note not like 'efectivo → tarjeta%' or v_e.note not like '%pagó con tarjeta y se marcó efectivo%'
     or v_e.cash_session_id is distinct from v_s1 or v_e.actor is distinct from v_boss then
    raise exception 'FALLA §2c: el evento de la forma de pago lleva el motivo, la nota y el turno: %', row_to_json(v_e);
  end if;
  if (select status from public.refund_requests where id = (v_req->>'request_id')::uuid) <> 'autorizada'
     or not exists (select 1 from public.audit_log a where a.action = 'orders.payment_fixed'
                     and a.target_id = v_ord::text and a.detail->>'case' = 'no_invoice'
                     and a.detail->>'requested_by' = v_cash::text) then
    raise exception 'FALLA §2c: la solicitud queda autorizada y la bitácora dice la corrección';
  end if;
  -- Las alertas de caja: el cambio desde efectivo es de quien lo pidió.
  if not exists (select 1 from public.cash_voids(now() - interval '1 hour') v
                  where v.order_id = v_ord and v.kind = 'cambio_de_pago' and v.person = v_cash) then
    raise exception 'FALLA §2d: el cambio desde efectivo cuenta en las alertas de la caja que lo pidió';
  end if;

  -- A efectivo: sin turno abierto, cash_session_required; con turno, entra ahí.
  v_card := pg_temp.paid('tarjeta', 7.25);
  perform pg_temp.as_user(v_cash2);
  r := pg_temp.ask(v_card, 'efectivo');
  if r->>'error' is distinct from 'cash_session_required' then
    raise exception 'FALLA §2e: a efectivo sin turno abierto, cash_session_required: %', r;
  end if;
  -- Un turno abierto por caja y por persona: el primero se cierra.
  perform pg_temp.as_user(null);
  update public.cash_sessions set status = 'closed', expected_cash = 10, counted_cash = 10, closed_at = now(),
         closed_by = v_cash where id = v_s1;
  v_s2 := pg_temp.shift(v_cash2);
  v_before := public.cash_expected(v_s2);
  perform pg_temp.as_user(v_cash2);
  v_req := pg_temp.ask(v_card, 'efectivo');
  perform pg_temp.as_user(v_boss);
  r := pg_temp.decide(v_req, true);
  if r->>'ok' is distinct from 'true' or (select cash_session_id from public.orders where id = v_card) is distinct from v_s2
     or public.cash_expected(v_s2) <> v_before + 7.25 then
    raise exception 'FALLA §2e: a efectivo el pedido entra al turno de quien lo pidió: % / %', r, public.cash_expected(v_s2);
  end if;
  if exists (select 1 from public.cash_voids(now() - interval '1 hour') v where v.order_id = v_card) then
    raise exception 'FALLA §2e: pasar a efectivo no saca efectivo de la caja';
  end if;

  -- Con el turno del cobro cerrado no se pide: su conteo ya es historia.
  perform pg_temp.as_user(null);
  update public.cash_sessions set status = 'closed', expected_cash = 0, counted_cash = 0, closed_at = now(),
         closed_by = v_cash2 where id = v_s2;
  perform pg_temp.as_user(v_cash2);
  r := pg_temp.ask(v_card, 'transferencia');
  if r->>'error' is distinct from 'invalid_state' or r->>'message' not like '%turno de caja del cobro ya cerró%' then
    raise exception 'FALLA §2f: con el turno del cobro cerrado, invalid_state: %', r;
  end if;

  -- Si el turno cierra entre pedir y autorizar, la solicitud vence.
  perform pg_temp.as_user(null);
  v_s1 := pg_temp.shift(v_cash);
  v_ord := pg_temp.paid('efectivo', 9, v_s1);
  perform pg_temp.as_user(v_cash);
  v_req := pg_temp.ask(v_ord, 'transferencia');
  perform pg_temp.as_user(null);
  update public.cash_sessions set status = 'closed', expected_cash = 19, counted_cash = 19, closed_at = now(),
         closed_by = v_cash where id = v_s1;
  perform pg_temp.as_user(v_boss);
  r := pg_temp.decide(v_req, true);
  if r->>'error' is distinct from 'invalid_state'
     or (select status from public.refund_requests where id = (v_req->>'request_id')::uuid) <> 'vencida'
     or (select payment_method from public.orders where id = v_ord) <> 'efectivo' then
    raise exception 'FALLA §2g: si el turno cierra antes de autorizar, la solicitud vence y nada cambia: %', r;
  end if;
  raise notice 'OK §2: sin factura, dos pasos con la contraseña de quien autoriza; el turno de caja sigue a la forma de pago y un turno cerrado no se reescribe';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Factura por enviar: se rectifica la misma
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_cash   uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm']);
  v_boss   uuid := pg_temp.mk_staff(array['orders.view', 'payments.refund']);
  v_ord    uuid;
  v_old    public.electronic_invoices%rowtype;
  v_now    public.electronic_invoices%rowtype;
  v_req    jsonb;
  v_before bigint;
  v_body   jsonb;
  v_res    uuid;
  v_acc    uuid;
  r        jsonb;
begin
  perform pg_temp.modules(true, false);
  v_ord := pg_temp.paid('efectivo', 23.00);
  v_old := pg_temp.inv(v_ord);
  if v_old.id is null or v_old.status <> 'pendiente' or v_old.payment_code <> '01' or v_old.environment <> 1 then
    raise exception 'FALLA §3 (preparación): el cobro dejó su factura por enviar en efectivo: %', row_to_json(v_old);
  end if;
  perform pg_temp.as_user(v_cash);
  v_req := pg_temp.ask(v_ord, 'tarjeta');
  if v_req->>'case' <> 'invoice_pending' then
    raise exception 'FALLA §3a: la caja ve que la factura todavía no sale: %', v_req;
  end if;
  -- El envío inmediato, con la clave del despertador sembrada en esta transacción.
  if to_regclass('net.http_request_queue') is not null then
    if not exists (select 1 from vault.secrets where name = 'jobs_base_url') then
      perform vault.create_secret('http://kong:8000/functions/v1', 'jobs_base_url');
    end if;
    if not exists (select 1 from vault.secrets where name = 'jobs_dispatch_token') then
      perform vault.create_secret('token-de-prueba-d100', 'jobs_dispatch_token');
    end if;
    select count(*) into v_before from net.http_request_queue;
  end if;
  -- El cobro de arriba ya despertó al firmador en esta transacción.
  perform set_config('ojo.sri_dispatched', '', true);
  perform pg_temp.as_user(v_boss);
  r := pg_temp.decide(v_req, true);
  v_now := pg_temp.inv(v_ord);
  if r->>'ok' is distinct from 'true' or r->>'case' <> 'invoice_pending' or r->>'number' is null then
    raise exception 'FALLA §3b: el gerente autoriza la corrección de la factura por enviar: %', r;
  end if;
  if v_now.id <> v_old.id or v_now.access_key <> v_old.access_key or v_now.sequential <> v_old.sequential
     or v_now.payment_code <> '19' or v_now.payments is not null or v_now.status <> 'pendiente'
     or v_now.next_attempt_at > now() or v_now.claimed_until is not null or v_now.total <> v_old.total then
    raise exception 'FALLA §3b: la misma factura (número y clave) con la forma nueva, de vuelta en la cola: %', row_to_json(v_now);
  end if;
  if not exists (select 1 from public.electronic_invoice_attempts a
                  where a.invoice_id = v_old.id and a.service = 'correccion' and a.origin = 'manual'
                    and a.actor = v_boss and a.outcome like '%01 → 19%') then
    raise exception 'FALLA §3b: queda el intento «corrección» con quien la autorizó';
  end if;
  if to_regclass('net.http_request_queue') is not null then
    select convert_from(q.body, 'UTF8')::jsonb into v_body from net.http_request_queue q order by q.id desc limit 1;
    if (select count(*) from net.http_request_queue) <> v_before + 1
       or v_body->'invoice_ids' is distinct from jsonb_build_array(v_old.id) then
      raise exception 'FALLA §3c: la factura corregida sale al SRI en el acto: %', v_body;
    end if;
  end if;

  -- Si la factura ya dice la forma correcta, no se toca (solo la caja).
  v_ord := pg_temp.paid('efectivo', 6.00);
  perform pg_temp.as_user(null);
  update public.electronic_invoices set payment_code = '19' where order_id = v_ord and doc_type = '01';
  v_old := pg_temp.inv(v_ord);
  perform pg_temp.as_user(v_cash);
  v_req := pg_temp.ask(v_ord, 'tarjeta');
  perform pg_temp.as_user(v_boss);
  r := pg_temp.decide(v_req, true);
  v_now := pg_temp.inv(v_ord);
  if r->>'case' <> 'invoice_unchanged' or (select payment_method from public.orders where id = v_ord) <> 'tarjeta'
     or row_to_json(v_now)::text <> row_to_json(v_old)::text
     or exists (select 1 from public.electronic_invoice_attempts a where a.invoice_id = v_old.id and a.service = 'correccion') then
    raise exception 'FALLA §3d: con la forma que la factura ya dice, solo cambia la caja: %', r;
  end if;

  -- La cuenta de una reserva con anticipo: 10 por transferencia y 20 ahora.
  perform pg_temp.as_user(null);
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, advance_plan, channel)
  values (pg_temp.branch(), now(), 2, 'PRUEBA D100', 'mitad', 'panel') returning id into v_res;
  insert into public.reservation_accounts (reservation_id, position, name) values (v_res, 1, 'Ana') returning id into v_acc;
  insert into public.reservation_payments (reservation_id, amount, method, status) values (v_res, 10, 'transferencia', 'verificado');
  set constraints all deferred;
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             branch_id, reservation_account_id, reservation_at)
  values ('PRUEBA D100 Ana', 'reserva', 'entregado', 'pagada', 'efectivo', 30, 30, pg_temp.branch(), v_acc,
          now())
  returning id into v_ord;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal, prepaid)
  values (v_ord, 'Plato D100', 1, 30, 30, 10);
  set constraints all immediate;
  v_old := pg_temp.inv(v_ord);
  if v_old.payments is distinct from '[{"code": "01", "total": 20.00}, {"code": "20", "total": 10.00}]'::jsonb then
    raise exception 'FALLA §3 (preparación): la factura de la cuenta lleva el anticipo y lo de ahora: %', v_old.payments;
  end if;
  perform pg_temp.as_user(v_owner);
  v_req := pg_temp.ask(v_ord, 'tarjeta');
  r := pg_temp.decide(v_req, true);
  v_now := pg_temp.inv(v_ord);
  if r->>'ok' is distinct from 'true'
     or v_now.payments is distinct from '[{"code": "19", "total": 20.00}, {"code": "20", "total": 10.00}]'::jsonb
     or v_now.payment_code <> '19' then
    raise exception 'FALLA §3e: con anticipo, la factura cambia solo la forma de lo de ahora (el dueño pide y autoriza): % / %',
      r, v_now.payments;
  end if;
  raise notice 'OK §3: la factura por enviar se rectifica con su mismo número y clave, sale al SRI en el acto y no se toca si ya decía la forma; el anticipo de una reserva sigue en su forma';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Devuelta y no autorizada se rectifican; en camino al SRI, nada
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cash   uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm']);
  v_boss   uuid := pg_temp.mk_staff(array['orders.view', 'payments.refund']);
  v_ord    uuid;
  v_status text;
  v_old    public.electronic_invoices%rowtype;
  v_now    public.electronic_invoices%rowtype;
  v_req    jsonb;
  v_before jsonb;
  r        jsonb;
begin
  perform set_config('ojo.sri_dispatched', '1', true);
  perform pg_temp.modules(true, false);
  foreach v_status in array array['devuelta', 'no_autorizada'] loop
    v_ord := pg_temp.paid('efectivo', 11.00);
    update public.electronic_invoices set status = v_status, rejected_at = now() - interval '1 hour'
     where order_id = v_ord and doc_type = '01';
    v_old := pg_temp.inv(v_ord);
    perform pg_temp.as_user(v_cash);
    v_req := pg_temp.ask(v_ord, 'transferencia');
    if v_req->>'case' <> 'invoice_rejected' then
      raise exception 'FALLA §4a: % se ve como rechazada: %', v_status, v_req;
    end if;
    perform pg_temp.as_user(v_boss);
    r := pg_temp.decide(v_req, true);
    v_now := pg_temp.inv(v_ord);
    if r->>'ok' is distinct from 'true' or v_now.id <> v_old.id or v_now.access_key <> v_old.access_key
       or v_now.status <> 'pendiente' or v_now.payment_code <> '20' or v_now.rejected_at is distinct from v_old.rejected_at then
      raise exception 'FALLA §4a: % se rectifica con su misma clave y vuelve a la cola sin perder cuándo se rechazó: % / %',
        v_status, r, row_to_json(v_now);
    end if;
    perform pg_temp.as_user(null);
  end loop;

  -- Firmada, recibida o reservada por el firmador: no se pide.
  foreach v_status in array array['firmada', 'recibida', 'pendiente'] loop
    v_ord := pg_temp.paid('efectivo', 4.50);
    update public.electronic_invoices
       set status = v_status, claimed_until = case when v_status = 'pendiente' then now() + interval '1 minute' end
     where order_id = v_ord and doc_type = '01';
    perform pg_temp.as_user(v_cash);
    r := pg_temp.ask(v_ord, 'tarjeta');
    if r->>'error' is distinct from 'invalid_state' or r->>'message' not like '%salió al SRI%'
       or exists (select 1 from public.refund_requests q where q.order_id = v_ord) then
      raise exception 'FALLA §4b: con la factura % en camino al SRI no se pide: %', v_status, r;
    end if;
    perform pg_temp.as_user(null);
  end loop;

  -- Sale al SRI entre pedir y autorizar: no cambia nada y la solicitud sigue.
  v_ord := pg_temp.paid('efectivo', 8.00);
  perform pg_temp.as_user(v_cash);
  v_req := pg_temp.ask(v_ord, 'tarjeta');
  perform pg_temp.as_user(null);
  update public.electronic_invoices set status = 'recibida' where order_id = v_ord and doc_type = '01';
  v_before := pg_temp.snap(v_ord);
  perform pg_temp.as_user(v_boss);
  r := pg_temp.decide(v_req, true);
  if r->>'error' is distinct from 'invalid_state' or r->>'message' not like '%salió al SRI%'
     or (select status from public.refund_requests where id = (v_req->>'request_id')::uuid) <> 'pendiente'
     or pg_temp.snap(v_ord) <> v_before then
    raise exception 'FALLA §4c: con la factura en camino no cambia nada y la solicitud sigue pendiente: %', r;
  end if;
  raise notice 'OK §4: devuelta y no autorizada se rectifican con su clave; firmada, recibida o reservada no se tocan';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Autorizada con datos: factura nueva y nota de crédito por el total
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_cash   uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm']);
  v_boss   uuid := pg_temp.mk_staff(array['orders.view', 'payments.refund']);
  v_ord    uuid;
  v_old    public.electronic_invoices%rowtype;
  v_new    public.electronic_invoices%rowtype;
  v_cnr    public.credit_note_requests%rowtype;
  v_note   public.electronic_invoices%rowtype;
  v_req    jsonb;
  v_before jsonb;
  v_next   bigint;
  r        jsonb;
begin
  perform set_config('ojo.sri_dispatched', '1', true);
  perform pg_temp.modules(true, false);
  v_ord := pg_temp.paid('efectivo', 34.50, null, 'ced');
  update public.electronic_invoices set status = 'autorizada', authorized_at = now(), authorization_number = access_key
   where order_id = v_ord and doc_type = '01';
  v_old := pg_temp.inv(v_ord);
  if v_old.buyer_id_type <> '05' or v_old.status <> 'autorizada' then
    raise exception 'FALLA §5 (preparación): factura autorizada con los datos del comprador: %', row_to_json(v_old);
  end if;
  perform pg_temp.as_user(v_cash);
  v_req := pg_temp.ask(v_ord, 'tarjeta');
  if v_req->>'case' <> 'invoice_authorized' then
    raise exception 'FALLA §5a: la caja ve que la factura ya está autorizada: %', v_req;
  end if;
  perform pg_temp.as_user(v_boss);
  r := pg_temp.decide(v_req, true);
  v_new := pg_temp.inv(v_ord);
  select * into v_cnr from public.credit_note_requests where invoice_id = v_old.id;
  if r->>'ok' is distinct from 'true' or r->>'case' <> 'invoice_authorized'
     or r->>'replaced_number' is null or r->>'number' is null or r->>'number' = r->>'replaced_number' then
    raise exception 'FALLA §5b: el gerente autoriza; la respuesta dice la factura nueva y la que reemplaza: %', r;
  end if;
  if (select status from public.electronic_invoices where id = v_old.id) <> 'autorizada'
     or (select order_id from public.electronic_invoices where id = v_old.id) is not null
     or (select replaced_order_id from public.electronic_invoices where id = v_old.id) is distinct from v_ord then
    raise exception 'FALLA §5b: la factura vieja queda autorizada y sin pedido';
  end if;
  if v_new.id is null or v_new.id = v_old.id or v_new.payment_code <> '19' or v_new.status <> 'pendiente'
     or v_new.buyer_id_type <> v_old.buyer_id_type or v_new.buyer_id <> v_old.buyer_id or v_new.total <> v_old.total
     or v_new.environment <> 1 or (r->>'new_invoice_id')::uuid <> v_new.id then
    raise exception 'FALLA §5b: sale una factura nueva al mismo comprador, con la forma correcta: %', row_to_json(v_new);
  end if;
  if v_cnr.id is null or v_cnr.cause <> 'payment_fix' or v_cnr.status <> 'pendiente' or v_cnr.lines is not null
     or v_cnr.order_id is distinct from v_ord or v_cnr.note not like '%' || (r->>'number') || '%'
     or (r->>'credit_note_request_id')::uuid <> v_cnr.id then
    raise exception 'FALLA §5b: queda la nota de crédito por el total por revisar: %', row_to_json(v_cnr);
  end if;
  if not public.order_has_invoice(v_ord) or (select (public.order_invoice_badge(o))->>'number' from public.orders o where o.id = v_ord)
       is distinct from r->>'number'
     or not exists (select 1 from public.electronic_invoice_attempts a
                     where a.invoice_id = v_old.id and a.service = 'correccion' and a.outcome like '%' || (r->>'number') || '%') then
    raise exception 'FALLA §5b: la tarjeta ve la factura nueva y la vieja guarda por qué se reemplazó';
  end if;
  -- La nota de crédito por el total, por la solicitud, conserva el pedido.
  perform pg_temp.as_user(v_owner);
  r := public.issue_credit_note(jsonb_build_object('request_id', v_cnr.id,
         'reason', 'Anulación de la factura emitida con error en la forma de pago'));
  select * into v_note from public.electronic_invoices where id = (r->>'invoice_id')::uuid;
  if r->>'ok' is distinct from 'true' or v_note.doc_type <> '04' or v_note.modifies_invoice_id <> v_old.id
     or v_note.total <> v_old.total or v_note.order_id is distinct from v_ord
     or (select status from public.credit_note_requests where id = v_cnr.id) <> 'emitida' then
    raise exception 'FALLA §5c: la nota por el total anula la vieja y conserva el pedido: % / %', r, row_to_json(v_note);
  end if;
  -- Con la nota, el pedido sigue con su factura nueva y se puede corregir otra
  -- vez: la nota de la vieja conserva el pedido, pero no es su factura.
  if not public.order_has_invoice(v_ord) then
    raise exception 'FALLA §5c: la nota de la vieja no le quita al pedido su factura nueva';
  end if;
  perform pg_temp.as_user(null);
  update public.electronic_invoices set status = 'autorizada', authorized_at = now() where id = v_new.id;
  perform pg_temp.as_user(v_cash);
  v_req := pg_temp.ask(v_ord, 'transferencia');
  perform pg_temp.as_user(v_boss);
  r := pg_temp.decide(v_req, true);
  if r->>'ok' is distinct from 'true' or r->>'case' <> 'invoice_authorized'
     or (pg_temp.inv(v_ord)).payment_code <> '20' or (pg_temp.inv(v_ord)).id in (v_old.id, v_new.id) then
    raise exception 'FALLA §5c: la factura nueva, ya autorizada, se corrige otra vez: %', r;
  end if;

  -- Si la factura nueva no saldría al mismo comprador, no cambia nada.
  perform pg_temp.as_user(null);
  v_ord := pg_temp.paid('efectivo', 20.00, null, 'ced');
  update public.electronic_invoices set status = 'autorizada', authorized_at = now() where order_id = v_ord and doc_type = '01';
  perform pg_temp.as_user(v_cash);
  v_req := pg_temp.ask(v_ord, 'transferencia');
  perform pg_temp.as_user(null);
  update public.orders set billing_type = 'consumidor_final', billing_name = null where id = v_ord;
  update public.orders set billing_id = null where id = v_ord;
  v_before := pg_temp.snap(v_ord);
  select next_sequential into v_next from public.sri_emission_points
   where id = (select emission_point_id from public.electronic_invoices where order_id = v_ord and doc_type = '01');
  perform pg_temp.as_user(v_boss);
  r := pg_temp.decide(v_req, true);
  if r->>'error' is distinct from 'invalid_state' or r->>'message' not like '%mismo cliente%'
     or pg_temp.snap(v_ord) <> v_before
     or (select status from public.refund_requests where id = (v_req->>'request_id')::uuid) <> 'pendiente'
     or (select next_sequential from public.sri_emission_points
          where id = (select emission_point_id from public.electronic_invoices where order_id = v_ord and doc_type = '01')) <> v_next then
    raise exception 'FALLA §5d: si la factura nueva no sale al mismo comprador, nada cambia (ni la numeración): %', r;
  end if;

  -- Con una nota por revisar de la factura, o en otro ambiente, tampoco.
  perform pg_temp.as_user(null);
  insert into public.credit_note_requests (invoice_id, order_id, cause, status)
  values ((pg_temp.inv(v_ord)).id, v_ord, 'reembolsada', 'pendiente');
  update public.orders set billing_type = 'factura', billing_name = 'COMPRADOR DE PRUEBA D100' where id = v_ord;
  update public.orders set billing_id = pg_temp.ced() where id = v_ord;
  v_before := pg_temp.snap(v_ord);
  perform pg_temp.as_user(v_boss);
  r := pg_temp.decide(v_req, true);
  if r->>'error' is distinct from 'invalid_state' or r->>'message' not like '%nota de crédito por revisar%'
     or pg_temp.snap(v_ord) <> v_before then
    raise exception 'FALLA §5e: con una nota por revisar no cambia nada: %', r;
  end if;
  perform pg_temp.as_user(null);
  delete from public.credit_note_requests where order_id = v_ord;
  update public.sri_issuer_settings set environment = 2
   where legal_entity_id = (select legal_entity_id from public.branches where id = pg_temp.branch());
  v_before := pg_temp.snap(v_ord);
  perform pg_temp.as_user(v_boss);
  r := pg_temp.decide(v_req, true);
  if r->>'error' is distinct from 'invalid_state' or r->>'message' not like '%otro ambiente%'
     or pg_temp.snap(v_ord) <> v_before then
    raise exception 'FALLA §5f: una factura de pruebas no se reemplaza con una de producción: %', r;
  end if;
  raise notice 'OK §5: autorizada con datos, factura nueva al mismo comprador y nota de crédito por el total de la vieja; si algo no cuadra, nada cambia';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) Autorizada a consumidor final: solo la caja
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_cash   uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm']);
  v_boss   uuid := pg_temp.mk_staff(array['orders.view', 'payments.refund']);
  v_ord    uuid;
  v_old    public.electronic_invoices%rowtype;
  v_req    jsonb;
  r        jsonb;
begin
  perform set_config('ojo.sri_dispatched', '1', true);
  perform pg_temp.modules(true, false);
  v_ord := pg_temp.paid('efectivo', 15.00);
  update public.electronic_invoices set status = 'autorizada', authorized_at = now() where order_id = v_ord and doc_type = '01';
  v_old := pg_temp.inv(v_ord);
  perform pg_temp.as_user(v_cash);
  v_req := pg_temp.ask(v_ord, 'tarjeta');
  if v_req->>'case' <> 'invoice_final_consumer' then
    raise exception 'FALLA §6a: la caja ve que la factura fue a consumidor final: %', v_req;
  end if;
  perform pg_temp.as_user(v_boss);
  r := pg_temp.decide(v_req, true);
  if r->>'ok' is distinct from 'true' or r->>'case' <> 'invoice_final_consumer'
     or (select payment_method from public.orders where id = v_ord) <> 'tarjeta'
     or row_to_json(pg_temp.inv(v_ord))::text <> row_to_json(v_old)::text then
    raise exception 'FALLA §6a: a consumidor final cambia la forma de pago y la factura queda como salió: %', r;
  end if;
  if (select count(*) from public.credit_note_requests c
       where c.invoice_id = v_old.id and c.cause = 'payment_fix' and c.status = 'bloqueada'
         and c.note like '%consumidor final%' and c.note like '%NAC-DGERCGC25-00000014%') <> 1 then
    raise exception 'FALLA §6b: queda una solicitud bloqueada con la regla del SRI para el contador';
  end if;
  -- Corregirla otra vez no deja una segunda.
  perform pg_temp.as_user(v_cash);
  v_req := pg_temp.ask(v_ord, 'transferencia');
  perform pg_temp.as_user(v_boss);
  r := pg_temp.decide(v_req, true);
  if r->>'ok' is distinct from 'true' or (select payment_method from public.orders where id = v_ord) <> 'transferencia'
     or (select count(*) from public.credit_note_requests c where c.invoice_id = v_old.id) <> 1 then
    raise exception 'FALLA §6c: una segunda corrección no deja otra solicitud: %', r;
  end if;
  raise notice 'OK §6: a consumidor final se corrige solo la caja y queda anotado una vez para el contador';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) Lo demás: permisos al decidir, rechazar, retirar, vencer y el PATCH
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_cash   uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm']);
  v_cash2  uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm']);
  v_boss   uuid := pg_temp.mk_staff(array['orders.view', 'payments.refund']);
  v_ord    uuid;
  v_inv    uuid;
  v_req    jsonb;
  v_card   jsonb;
  v_who    uuid;
  r        jsonb;
begin
  perform set_config('ojo.sri_dispatched', '1', true);
  perform pg_temp.modules(false, false);
  v_ord := pg_temp.paid('efectivo', 10.00);
  perform pg_temp.as_user(v_cash);
  v_req := pg_temp.ask(v_ord, 'tarjeta');
  -- La tarjeta ve la forma pedida (sin montos).
  select public.order_refund_request(o) into v_card from public.orders o where o.id = v_ord;
  if v_card->>'kind' <> 'payment_fix' or v_card->>'new_method' <> 'tarjeta' or v_card->>'reason_code' <> 'wrong_method' then
    raise exception 'FALLA §7a: la tarjeta ve la corrección pedida y su forma: %', v_card;
  end if;
  -- Otra caja (sin «Revertir cobros…») no la autoriza.
  perform pg_temp.as_user(v_cash2);
  r := pg_temp.decide(v_req, true);
  if r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §7b: sin payments.refund no se autoriza: %', r;
  end if;
  -- Rechazar pide la nota; con ella, queda rechazada y nada cambia.
  perform pg_temp.as_user(v_boss);
  r := pg_temp.decide(v_req, false, 'ab');
  if r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §7c: rechazar sin nota, invalid_input: %', r;
  end if;
  r := pg_temp.decide(v_req, false);
  if r->>'ok' is distinct from 'true' or (select status from public.refund_requests where id = (v_req->>'request_id')::uuid) <> 'rechazada'
     or (select payment_method from public.orders where id = v_ord) <> 'efectivo'
     or not exists (select 1 from public.audit_log a where a.action = 'orders.refund_rejected' and a.target_id = v_ord::text
                     and a.detail->>'kind' = 'payment_fix') then
    raise exception 'FALLA §7c: rechazada, la forma de pago sigue: %', r;
  end if;
  -- Quien pidió la retira.
  perform pg_temp.as_user(v_cash);
  v_req := pg_temp.ask(v_ord, 'transferencia');
  r := pg_temp.decide(v_req, false, 'PRUEBA: me equivoqué al pedirla');
  if r->>'ok' is distinct from 'true'
     or not exists (select 1 from public.audit_log a where a.action = 'orders.refund_withdrawn' and a.target_id = v_ord::text) then
    raise exception 'FALLA §7d: quien pidió la retira: %', r;
  end if;
  -- A las 72 horas vence sola y el pedido queda libre.
  v_req := pg_temp.ask(v_ord, 'transferencia');
  perform pg_temp.as_user(null);
  update public.refund_requests set requested_at = now() - interval '73 hours' where id = (v_req->>'request_id')::uuid;
  perform public.refund_requests_expire();
  if (select status from public.refund_requests where id = (v_req->>'request_id')::uuid) <> 'vencida'
     or exists (select 1 from public.refund_requests q where q.order_id = v_ord and q.status = 'pendiente') then
    raise exception 'FALLA §7e: a las 72 horas la corrección vence y el pedido queda libre';
  end if;
  -- El PATCH de la forma de pago sigue rechazado, también al dueño.
  foreach v_who in array array[v_cash, v_owner] loop
    perform pg_temp.as_user(v_who);
    begin
      set local role authenticated;
      update public.orders set payment_method = 'tarjeta' where id = v_ord;
      reset role;
      raise exception 'FALLA §7f: el PATCH cambió la forma de pago de un pedido cobrado';
    exception when insufficient_privilege then
      reset role;
    end;
  end loop;
  if (select payment_method from public.orders where id = v_ord) <> 'efectivo' then
    raise exception 'FALLA §7f: la forma de pago sigue';
  end if;
  -- Con factura, revertir el cobro sigue respondiendo has_invoice.
  perform pg_temp.as_user(null);
  perform pg_temp.modules(true, false);
  v_ord := pg_temp.paid('efectivo', 9.00);
  perform pg_temp.as_user(v_cash);
  r := public.request_revert(jsonb_build_object('order_id', v_ord, 'reason_code', 'wrong_method'));
  if r->>'error' is distinct from 'has_invoice' then
    raise exception 'FALLA §7g: con factura el cobro no se revierte: %', r;
  end if;
  raise notice 'OK §7: sin payments.refund no se autoriza; se rechaza con nota, se retira y vence a las 72 h; el PATCH y revertir con factura siguen cerrados';
end $$;
rollback;
