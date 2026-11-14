-- =====================================================================
-- F-163 · Una nota de crédito rechazada y ya reemplazada no se reenvía
-- (migración 20261027370000, docs/02) · pruebas como postgres (CI). Cada
-- bloque va en una transacción que se deshace.
--
-- El tope de las notas (credit_note_sum_guard) no cuenta las rechazadas
-- (no_autorizada): con la nota 1 rechazada, la nota 2 acredita la factura
-- entera; pero sri_send_authorize y sri_claim_invoices con force dejaban
-- reenviar la nota 1, y si el SRI la autorizaba, la factura quedaba
-- acreditada dos veces.
-- 1) Factura de 20 con su nota 1 rechazada y la nota 2 autorizada por 20:
--    la nota 1 no se pide reenviar ni entra en la cola forzada.
-- 2) Una nota rechazada sin reemplazo sí se reenvía.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
$$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'f163-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- El emisor listo en pruebas, con un punto de emisión; devuelve el punto.
create or replace function pg_temp.point() returns uuid language plpgsql as $$
declare
  v_branch   uuid := (select id from public.branches where is_default limit 1);
  v_entity   uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_register uuid := (select id from public.cash_registers
                       where branch_id = (select id from public.branches where is_default limit 1)
                         and kind = 'pos' and active order by created_at limit 1);
  v_estab    uuid;
begin
  insert into public.module_switches (key, enabled) values ('module_facturacion', true)
  on conflict (tenant_id, key) do update set enabled = true;
  update public.legal_entities set ruc = '1790000000001' where id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, environment)
  values (v_entity, 'Prueba de la CI', 1)
  on conflict (legal_entity_id) do update set head_office_address = excluded.head_office_address, environment = 1;
  insert into public.sri_establishments (branch_id, code, address)
  values (v_branch, '001', 'Prueba de la CI')
  on conflict (branch_id) do update set address = excluded.address
  returning id into v_estab;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_register, '931', 1, '01')
  on conflict (cash_register_id, environment, doc_type) do nothing;
  return (select id from public.sri_emission_points
           where cash_register_id = v_register and environment = 1 and doc_type = '01');
end $$;
-- Un comprobante de 20 (factura, o nota que la modifica) en un estado.
create or replace function pg_temp.doc(p_point uuid, p_n int, p_status text, p_invoice uuid default null)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.electronic_invoices (legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, status, issuer, buyer_id_type, buyer_id, buyer_name,
    subtotal, tax_total, total, payment_code, totals_by_rate, doc_type, modifies_invoice_id, modified_number,
    modified_issue_date, reason)
  select (select legal_entity_id from public.branches where is_default limit 1), p.id, 1, e.code, p.code,
         910000000 + p_n, '41' || lpad(p_n::text, 47, '0'), current_date, p_status, '{}', '05',
         '1710034065', 'CLIENTE DE PRUEBA', 20, 0, 20, '01', '[]',
         case when p_invoice is null then '01' else '04' end, p_invoice,
         case when p_invoice is null then null else '001-931-000000001' end,
         case when p_invoice is null then null else current_date end,
         case when p_invoice is null then null else 'Devolución de prueba' end
    from public.sri_emission_points p join public.sri_establishments e on e.id = p.establishment_id
   where p.id = p_point
  returning id into v_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------------
-- 1) y 2)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_point uuid := pg_temp.point();
  v_inv   uuid := pg_temp.doc(v_point, 1, 'autorizada');
  v_nc1   uuid := pg_temp.doc(v_point, 2, 'no_autorizada', v_inv);
  v_nc2   uuid := pg_temp.doc(v_point, 3, 'autorizada', v_inv);
  v_inv2  uuid := pg_temp.doc(v_point, 4, 'autorizada');
  v_nc3   uuid := pg_temp.doc(v_point, 5, 'no_autorizada', v_inv2);
  v       text;
begin
  perform pg_temp.as_user(v_owner);
  v := coalesce(public.sri_send_authorize(v_nc1)->>'error', 'ok') || ' '
    || coalesce(public.sri_send_authorize(v_nc3)->>'error', 'ok');
  perform pg_temp.as_user(null);
  v := v || ' ' || cardinality(public.sri_claim_invoices(10, array[v_nc1], true))
         || ' ' || cardinality(public.sri_claim_invoices(10, array[v_nc3], true));
  if v <> 'invalid_state ok 0 1' then
    raise exception 'FALLA: la nota rechazada y ya reemplazada no debía reenviarse (la otra sí): %', v;
  end if;
  raise notice 'OK 1: la nota rechazada que ya se reemplazó no se reenvía ni entra en la cola';
  raise notice 'OK 2: una nota rechazada sin reemplazo sí se reenvía';
end $$;
rollback;
