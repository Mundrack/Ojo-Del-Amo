-- =====================================================================
-- F-181 · Un cliente frecuente que se retira o que no vuelve se borra
-- (migración 20261027520000, docs/02 «Conservación») · pruebas como
-- postgres (CI). Cada bloque va en una transacción que se deshace.
--
-- 1) Al retirar el consentimiento «cliente_frecuente», el nombre y la cédula
--    (su huella y sus 3 últimos dígitos) se borran; queda la prueba del
--    consentimiento, con su retiro.
-- 2) Quien no tuvo pedidos en la ventana del programa (24 meses) sale del
--    programa y sus datos se borran; quien sí, se queda.
-- 3) Lo retirado antes de la migración también quedó sin sus datos.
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
create or replace function pg_temp.member(p_name text, p_age interval) returns uuid language plpgsql as $$
declare v_m uuid;
begin
  insert into public.loyalty_members (name, cedula_hmac, cedula_last3, created_at)
  values (p_name, encode(extensions.gen_random_bytes(32), 'hex'), '123', now() - p_age)
  returning id into v_m;
  insert into public.customer_consents (member_id, purpose, text_version, channel)
  values (v_m, 'cliente_frecuente', '2026-10-01', 'local');
  return v_m;
end $$;

-- ---------------------------------------------------------------------
-- 1) Retirarse
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := gen_random_uuid();
  v_m     uuid := pg_temp.member('PRUEBA F-181 Retira', interval '1 day');
  v_hmac  text := (select cedula_hmac from public.loyalty_members where id = v_m);
  v_r     jsonb;
  v_row   public.loyalty_members%rowtype;
begin
  insert into auth.users (id, email) values (v_admin, 'f181-' || v_admin || '@ci.test');
  update public.profiles set role = 'admin' where id = v_admin;
  perform pg_temp.as_admin(v_admin);
  v_r := public.withdraw_member_consent(v_m, 'cliente_frecuente');
  perform set_config('request.jwt.claims', '', true);
  select * into v_row from public.loyalty_members where id = v_m;
  if v_r->>'ok' is distinct from 'true' or v_row.withdrawn_at is null
     or v_row.name like 'PRUEBA%' or v_row.cedula_hmac = v_hmac or v_row.cedula_last3 <> '000'
     or not exists (select 1 from public.customer_consents
                     where member_id = v_m and purpose = 'cliente_frecuente' and withdrawn_at is not null) then
    raise exception 'FALLA 1: al retirarse, el nombre y la cédula debían borrarse y quedar la prueba: % · %',
      v_r, row_to_json(v_row);
  end if;
  raise notice 'OK 1: al retirarse se borran el nombre y la cédula; queda la prueba del consentimiento';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) La ventana del programa
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_gone  uuid := pg_temp.member('PRUEBA F-181 Sin volver', interval '30 months');
  v_stays uuid := pg_temp.member('PRUEBA F-181 Vuelve', interval '30 months');
begin
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total,
                             loyalty_member_id, created_at)
  values ('PRUEBA F-181', 'para_llevar', 'efectivo', 'entregado', 5, 5, v_stays, now() - interval '1 month');
  perform public.unlink_old_loyalty();
  if (select name from public.loyalty_members where id = v_gone) like 'PRUEBA%'
     or (select withdrawn_at from public.loyalty_members where id = v_gone) is null then
    raise exception 'FALLA 2: quien no volvió en 24 meses debía salir del programa sin sus datos';
  end if;
  if (select name from public.loyalty_members where id = v_stays) <> 'PRUEBA F-181 Vuelve'
     or (select withdrawn_at from public.loyalty_members where id = v_stays) is not null then
    raise exception 'FALLA 2: quien pidió dentro de la ventana se queda';
  end if;
  raise notice 'OK 2: sin pedidos en la ventana, sale del programa sin sus datos; con pedidos, se queda';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Lo retirado antes
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from public.loyalty_members
              where withdrawn_at is not null and name not in ('Cliente retirado', 'Cliente sin actividad')) then
    raise exception 'FALLA 3: queda un cliente retirado con su nombre';
  end if;
  raise notice 'OK 3: ningún cliente retirado conserva su nombre';
end $$;
