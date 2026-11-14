-- =====================================================================
-- F-168 · Una nota de crédito sin solicitud la emite solo el dueño
-- (migración 20261027430000, docs/02) · pruebas como postgres (CI). Cada
-- bloque va en una transacción que se deshace.
--
-- D-g (docs/39): «con datos de comprador, siempre por solicitud
-- (credit_note_requests) que emite quien tiene invoices.send». Pero
-- issue_credit_note aceptaba también una factura suelta (sin solicitud) de
-- cualquiera con invoices.send: quien factura podía acreditar cualquier
-- factura autorizada sin que el pedido cambiara.
-- 1) Con invoices.send y sin solicitud: forbidden.
-- 2) Con invoices.send y la solicitud abierta: sigue (no responde
--    forbidden).
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
-- Alguien del personal con solo invoices.send en todo el negocio.
create or replace function pg_temp.mk_biller() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid;
begin
  insert into auth.users (id, email) values (v_id, 'f168-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA F-168', 'f168-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA F-168 ' || v_id) returning id into v_role;
  insert into public.role_permissions (role_id, permission_key) values (v_role, 'invoices.send');
  insert into public.staff_roles (user_id, role_id) values (v_id, v_role);
  return v_id;
end $$;
-- Una factura autorizada con datos del comprador (sin pedido).
create or replace function pg_temp.invoice() returns uuid language plpgsql as $$
declare
  v_branch   uuid := (select id from public.branches where is_default limit 1);
  v_entity   uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_register uuid := (select id from public.cash_registers
                       where branch_id = (select id from public.branches where is_default limit 1)
                         and kind = 'pos' and active order by created_at limit 1);
  v_estab    uuid;
  v_point    uuid;
  v_id       uuid;
begin
  insert into public.module_switches (key, enabled) values ('module_facturacion', true)
  on conflict (tenant_id, key) do update set enabled = true;
  update public.legal_entities set ruc = '1790000000001' where id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, environment)
  values (v_entity, 'Prueba de la CI', 1)
  on conflict (legal_entity_id) do update set environment = 1;
  insert into public.sri_establishments (branch_id, code, address)
  values (v_branch, '001', 'Prueba de la CI')
  on conflict (branch_id) do update set address = excluded.address
  returning id into v_estab;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_register, '931', 1, '01')
  on conflict (cash_register_id, environment, doc_type) do nothing;
  v_point := (select id from public.sri_emission_points
               where cash_register_id = v_register and environment = 1 and doc_type = '01');
  insert into public.electronic_invoices (legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, status, issuer, buyer_id_type, buyer_id, buyer_name,
    subtotal, tax_total, total, payment_code, totals_by_rate)
  select v_entity, p.id, 1, e.code, p.code, 930000001, '61' || lpad('1', 47, '0'), current_date, 'autorizada', '{}',
         '05', '1710034065', 'PRUEBA COMPRADOR F-168', 10, 0, 10, '01', '[]'
    from public.sri_emission_points p join public.sri_establishments e on e.id = p.establishment_id
   where p.id = v_point
  returning id into v_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------------
-- 1) y 2)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_biller uuid := pg_temp.mk_biller();
  v_inv    uuid := pg_temp.invoice();
  v_req    uuid;
  v_r      jsonb;
begin
  perform pg_temp.as_user(v_biller);
  v_r := public.issue_credit_note(jsonb_build_object('invoice_id', v_inv, 'reason', 'Rebaja sin solicitud'));
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA 1: sin solicitud, quien factura no debía emitir la nota: %', v_r;
  end if;
  raise notice 'OK 1: sin solicitud, quien tiene invoices.send no emite la nota';

  insert into public.credit_note_requests (invoice_id, cause, status, amount)
  values (v_inv, 'cancelada', 'pendiente', 10)
  returning id into v_req;
  v_r := public.issue_credit_note(jsonb_build_object('request_id', v_req, 'reason', 'Pedido cancelado'));
  if v_r->>'error' = 'forbidden' then
    raise exception 'FALLA 2: con la solicitud abierta, quien factura debía poder emitirla: %', v_r;
  end if;
  raise notice 'OK 2: con la solicitud abierta, quien tiene invoices.send la emite';
end $$;
rollback;
