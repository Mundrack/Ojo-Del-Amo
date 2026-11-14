-- =====================================================================
-- Sonda ordenes-permisos-datos-3 · E3, lente «Permisos y datos personales»
-- (plan maestro del 29-oct, fila O15: billing_buyer_lookup, F-245). Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que SIEMPRE se deshace). Identificaciones inventadas de
-- scripts/sql/verificar-datos-por-cedula.sql (provincia 30, secuencia de
-- ceros): 3000000020 y 3000000038. Nombres «PRUEBA …», correos @ci.test.
--
-- Qué mide:
--   1) quién la puede llamar: la Empleada (orders.view), la cajera
--      (payments.confirm en la principal) y el dueño;
--   2) de dónde saca los datos: el último pedido cobrado con factura de esa
--      cédula, aunque sea de otra sucursal, sin mirar la regla del día ni el
--      historial de quien llama; nunca uno anonimizado;
--   3) la bitácora: acción, área, a qué apunta y qué guarda (la cédula, solo
--      enmascarada);
--   4) el tope de 60 consultas válidas por persona en 10 minutos.
-- =====================================================================

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'prueba-cedula-duenio-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.mk_staff(p_keys text[], p_branch uuid) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'prueba-cedula-personal-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal cédula', 'prueba-cedula-personal-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol cédula ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, p_branch);
  return v_id;
end $$;
create or replace function pg_temp.replica(p_on boolean) returns void language plpgsql as $$
begin
  if p_on then set local session_replication_role = replica;
  else set local session_replication_role = origin; end if;
end $$;
-- Un pedido para llevar cobrado con factura (como verificar-datos-por-cedula.sql).
create or replace function pg_temp.buyer_order(p_branch uuid, p_id text, p_name text, p_age interval,
                                               p_anonymized boolean default false) returns uuid
language plpgsql as $$
declare v_id uuid;
begin
  perform pg_temp.replica(true);
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total,
                             branch_id, billing_type, billing_id, billing_name, billing_email, billing_address,
                             created_at, anonymized_at)
  values (p_name, 'para_llevar', 'efectivo', 'pagada', 'entregado', 9, 9, p_branch, 'factura', p_id, p_name,
          replace(lower(p_name), ' ', '.') || '@ci.test', 'Calle ' || p_name, now() - p_age,
          case when p_anonymized then now() end)
  returning id into v_id;
  perform pg_temp.replica(false);
  return v_id;
end $$;

do $$
declare
  v_main   uuid := (select id from public.branches where is_default limit 1);
  v_other  uuid;
  v_owner  uuid := pg_temp.mk_owner();
  v_emp    uuid;
  v_till   uuid;
  v_o1     uuid;
  v_o2     uuid;
  v_r      jsonb;
  v_a      record;
  v_n      int;
  i        int;
begin
  perform pg_temp.as_user(null);
  insert into public.branches (legal_entity_id, name, address, city)
  values ((select legal_entity_id from public.branches where id = v_main), 'PRUEBA sucursal cédula', 'PRUEBA', 'Quito')
  returning id into v_other;
  v_emp := pg_temp.mk_staff(array['orders.view'], v_main);
  v_till := pg_temp.mk_staff(array['orders.view', 'payments.confirm'], v_main);
  -- 3000000020: una venta de hace 3 días en la OTRA sucursal (la cajera no la ve
  -- por la RLS) y una más nueva anonimizada.
  v_o1 := pg_temp.buyer_order(v_other, '3000000020', 'PRUEBA comprador viejo', interval '3 days');
  perform pg_temp.buyer_order(v_main, '3000000020', 'PRUEBA comprador anonimizado', interval '1 hour', true);
  -- 3000000038: una venta de hace 100 días, todavía sin anonimizar (la conservación es mensual).
  v_o2 := pg_temp.buyer_order(v_main, '3000000038', 'PRUEBA comprador de hace cien dias', interval '100 days');

  -- 1) Quién.
  perform pg_temp.as_user(v_emp);
  raise notice '1 · Empleada (orders.view): %', public.billing_buyer_lookup('3000000020')->>'error';
  perform pg_temp.as_user(v_till);
  set local role authenticated;
  raise notice '1 · la cajera ve por la RLS la venta de la otra sucursal: % fila(s); la de hace 100 días: % fila(s)',
    (select count(*) from public.orders where id = v_o1), (select count(*) from public.orders where id = v_o2);
  reset role;

  -- 2) De dónde.
  v_r := public.billing_buyer_lookup('3000000020');
  raise notice '2 · cajera, 3000000020: found % · nombre % · trae correo % · trae dirección %',
    v_r->>'found', v_r->>'name', (v_r->>'email') is not null, (v_r->>'address') is not null;
  v_r := public.billing_buyer_lookup('3000000038');
  raise notice '2 · cajera, 3000000038 (venta de hace 100 días sin anonimizar): found % · nombre %',
    v_r->>'found', v_r->>'name';

  -- 3) La bitácora de esas dos consultas.
  for v_a in
    select a.action, a.target_type, a.target_id, a.detail, public.audit_action_area(a.action) as area
      from public.audit_log a
     where a.action = 'sri.billing_lookup' and a.actor = v_till
     order by a.id
  loop
    raise notice '3 · bitácora: % (área %) → % % · claves % · id_masked % · lleva la cédula entera: % · apunta a la venta encontrada: %',
      v_a.action, v_a.area, v_a.target_type, case when v_a.target_id is null then 'sin pedido' else 'con pedido' end,
      (select string_agg(k, ',' order by k) from jsonb_object_keys(v_a.detail) k),
      v_a.detail->>'id_masked',
      v_a.detail::text ~ '3000000020|3000000038',
      v_a.target_id in (v_o1::text, v_o2::text);
  end loop;

  -- 4) El tope: 58 consultas válidas más (60 en total) pasan; la 61 no.
  for i in 1 .. 58 loop
    v_r := public.billing_buyer_lookup('3000000020');
  end loop;
  raise notice '4 · consulta 60: %', coalesce(v_r->>'error', 'ok');
  v_r := public.billing_buyer_lookup('3000000020');
  raise notice '4 · consulta 61: % · filas de bitácora de la cajera: %', v_r->>'error',
    (select count(*) from public.audit_log where action = 'sri.billing_lookup' and actor = v_till);
  -- Una mal escrita no gasta cupo ni deja bitácora.
  v_r := public.billing_buyer_lookup('3000000021');
  raise notice '4 · una cédula inválida después del tope: %', v_r->>'error';
  perform pg_temp.as_user(v_owner);
  v_r := public.billing_buyer_lookup('3000000020');
  raise notice '4 · el dueño (otro cupo): found %', v_r->>'found';
  perform pg_temp.as_user(null);
end $$;
