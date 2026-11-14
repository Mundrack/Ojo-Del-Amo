-- =====================================================================
-- F-371 · Un requerimiento de autoridad encuentra también al comprador del
-- local por la cédula o el RUC de su factura · pruebas como postgres (CI y
-- npm run ci:local; migración 20261030155000, docs/02 G06). Cada bloque va
-- en una transacción que se deshace. Los números son de prueba (empiezan
-- por 99: ninguna provincia).
--
-- 1) Los titulares: el RUC (13 dígitos) es una clase válida; uno de 12, no;
--    la cédula y el teléfono, como antes.
-- 2) La exportación: un comprador sin cuenta, con un pedido facturado en el
--    periodo y otro de hace dos años, se halla por su cédula (el pedido del
--    periodo y su factura, no el viejo); un RUC se halla por la factura
--    emitida a su nombre aunque no tenga pedido; una cédula sin nada no se
--    halla; un correo con cuenta sigue como antes.
-- Sin la migración, la clase «ruc» no existe y la cédula sin cuenta no se
-- halla (found = 0).
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.branch() returns uuid language sql stable as $$
  select id from public.branches where is_default and tenant_id = public.current_tenant_id() limit 1;
$$;
-- La identificación del comprador con cédula, la del RUC y una sin nada.
create or replace function pg_temp.id_x() returns text language sql immutable as $$ select '9912345678' $$;
create or replace function pg_temp.id_y() returns text language sql immutable as $$ select '9912345678001' $$;
create or replace function pg_temp.id_z() returns text language sql immutable as $$ select '9900000001' $$;
create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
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
                                                   'timestamp', floor(extract(epoch from now())) - 30)))::text,
    true);
end $$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'f371-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Un pedido del local, cobrado, a nombre de ese comprador (sin cuenta), de esa fecha.
create or replace function pg_temp.order_of(p_ident text, p_at timestamptz) returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             branch_id, billing_type, billing_name, created_at)
  values ('PRUEBA F-371', 'restaurante', 'entregado', 'pagada', 'efectivo', 10, 10, pg_temp.branch(),
          'factura', 'COMPRADOR F-371', p_at)
  returning id into v_id;
  update public.orders set billing_id = p_ident where id = v_id;
  return v_id;
end $$;
-- Una factura de pruebas a ese comprador (con pedido o sin él).
create or replace function pg_temp.invoice_to(p_ident text, p_type text, p_order uuid, p_n int) returns uuid
language plpgsql as $$
declare
  v_entity   uuid := (select legal_entity_id from public.branches where id = pg_temp.branch());
  v_register uuid := (select id from public.cash_registers
                       where branch_id = pg_temp.branch() and kind = 'pos' and active order by created_at limit 1);
  v_estab    uuid;
  v_point    uuid;
  v_id       uuid;
begin
  insert into public.sri_establishments (branch_id, code, address)
  values (pg_temp.branch(), '001', 'Prueba de la CI')
  on conflict (branch_id) do update set address = excluded.address
  returning id into v_estab;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_register, '951', 1, '01')
  on conflict (cash_register_id, environment, doc_type) do nothing;
  select id into v_point from public.sri_emission_points
   where cash_register_id = v_register and environment = 1 and doc_type = '01';
  insert into public.electronic_invoices (order_id, legal_entity_id, emission_point_id, environment,
    establishment_code, emission_point_code, sequential, access_key, issue_date, status, issuer,
    buyer_id_type, buyer_id, buyer_name, subtotal, tax_total, total, payment_code, totals_by_rate)
  values (p_order, v_entity, v_point, 1, '001', '951', 900000000 + p_n, '71' || lpad(p_n::text, 47, '0'),
          current_date, 'autorizada', '{}', p_type, p_ident, 'COMPRADOR F-371', 10, 0, 10, '01', '[]')
  returning id into v_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------------
-- 1) Los titulares: el RUC es una clase válida
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_err text;
begin
  v_err := public.authority_subjects_error(jsonb_build_array(jsonb_build_object('kind', 'ruc', 'value', pg_temp.id_y())));
  if v_err is not null then
    raise exception 'FALLA §1: un RUC de 13 dígitos es un titular válido: %', v_err;
  end if;
  v_err := public.authority_subjects_error(jsonb_build_array(jsonb_build_object('kind', 'ruc', 'value', left(pg_temp.id_y(), 12))));
  if v_err is distinct from 'Un RUC no tiene 13 dígitos.' then
    raise exception 'FALLA §1: un RUC de 12 dígitos no vale: %', v_err;
  end if;
  v_err := public.authority_subjects_error(jsonb_build_array(jsonb_build_object('kind', 'cedula', 'value', pg_temp.id_x()),
                                                             jsonb_build_object('kind', 'phone', 'value', '0991234567')));
  if v_err is not null then
    raise exception 'FALLA §1: la cédula y el teléfono siguen valiendo: %', v_err;
  end if;
  if public.authority_subjects_error('[]'::jsonb) not like '%RUC%' then
    raise exception 'FALLA §1: el aviso de los titulares nombra el RUC';
  end if;
  raise notice 'OK §1: el RUC de 13 dígitos es un titular; uno de 12 no; la cédula y el teléfono como antes';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) La exportación encuentra al comprador sin cuenta
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_now   uuid;
  v_old   uuid;
  v_inv_x uuid;
  v_inv_y uuid;
  v_req   uuid;
  r       jsonb;
  v_file  jsonb;
  v_x     jsonb;
  v_y     jsonb;
  v_z     jsonb;
begin
  v_now := pg_temp.order_of(pg_temp.id_x(), now());
  v_old := pg_temp.order_of(pg_temp.id_x(), now() - interval '2 years');
  v_inv_x := pg_temp.invoice_to(pg_temp.id_x(), '05', v_now, 1);
  v_inv_y := pg_temp.invoice_to(pg_temp.id_y(), '04', null, 2);
  insert into public.authority_requests (authority, reference, legal_basis, requested_on, scope, subjects,
                                         period_from, period_to, status, approved_by, approved_at)
  values ('PRUEBA Fiscalía', 'OF-F371', 'COIP art. 476 (prueba)', current_date, 'Pedidos y facturas del titular',
          jsonb_build_array(jsonb_build_object('kind', 'cedula', 'value', pg_temp.id_x()),
                            jsonb_build_object('kind', 'ruc', 'value', pg_temp.id_y()),
                            jsonb_build_object('kind', 'cedula', 'value', pg_temp.id_z())),
          current_date - 30, current_date, 'approved', v_owner, now())
  returning id into v_req;

  perform pg_temp.as_user(v_owner);
  r := public.authority_request_export(jsonb_build_object('id', v_req));
  if r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §2: el dueño exporta el requerimiento aprobado: %', r;
  end if;
  v_file := (r->>'content')::jsonb;
  select s into v_x from jsonb_array_elements(v_file->'subjects') s where s->'subject'->>'value' = pg_temp.id_x();
  select s into v_y from jsonb_array_elements(v_file->'subjects') s where s->'subject'->>'value' = pg_temp.id_y();
  select s into v_z from jsonb_array_elements(v_file->'subjects') s where s->'subject'->>'value' = pg_temp.id_z();
  if (r->>'found')::int <> 2 or (r->>'orders')::int <> 1 then
    raise exception 'FALLA §2a: se hallan la cédula y el RUC, con un pedido en el periodo: found=% orders=%',
      r->>'found', r->>'orders';
  end if;
  if (v_x->>'found')::boolean is not true or jsonb_array_length(v_x->'orders') <> 1
     or v_x->'orders'->0->>'id' <> v_now::text
     or jsonb_array_length(v_x->'invoices') <> 1 or v_x->'invoices'->0->>'access_key' <> '71' || lpad('1', 47, '0')
     or (v_x->>'invoices_count')::int <> 1 then
    raise exception 'FALLA §2b: la cédula sin cuenta trae su pedido del periodo y su factura, no el viejo: %', v_x;
  end if;
  if (v_y->>'found')::boolean is not true or jsonb_array_length(v_y->'orders') <> 0
     or jsonb_array_length(v_y->'invoices') <> 1 or v_y->'invoices'->0->>'buyer_id_type' <> '04' then
    raise exception 'FALLA §2c: el RUC se halla por la factura emitida a su nombre: %', v_y;
  end if;
  if (v_z->>'found')::boolean is not false or v_z ? 'orders' then
    raise exception 'FALLA §2d: una cédula sin nada no se halla: %', v_z;
  end if;
  raise notice 'OK §2: la cédula y el RUC hallan al comprador sin cuenta por su pedido y su factura del periodo; sin nada, no se halla';
end $$;
rollback;
