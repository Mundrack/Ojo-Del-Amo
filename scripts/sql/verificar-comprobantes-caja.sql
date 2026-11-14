-- =====================================================================
-- F-160 · Quien confirma los cobros ve los comprobantes de su sucursal
-- (migración 20261027350000, docs/02) · pruebas como postgres (CI). Cada
-- bloque va en una transacción que se deshace.
--
-- El bucket payment-receipts solo se leía con is_admin(): el encargado de
-- caja confirma los cobros por transferencia (docs/25 §6.2), pero el botón
-- «Ver comprobante» de su tarjeta siempre fallaba.
-- 1) Con payments.confirm en la matriz, lee el comprobante de un pedido y
--    el de una reserva de la matriz, no el de un pedido de otra sucursal.
-- 2) Sin payments.confirm (solo ver pedidos), no lee ninguno.
-- 3) Un archivo que no es de ningún pedido ni reserva, nadie del personal.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
create or replace function pg_temp.nobody() returns void language sql as $$
  select set_config('request.jwt.claims', '', true);
$$;
-- Personal con un rol propio con esos permisos en una sucursal.
create or replace function pg_temp.mk_member(p_keys text[], p_branch uuid) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'f160-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA F-160', 'f160-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA F-160 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, p_branch);
  return v_id;
end $$;
-- Un archivo subido al bucket; devuelve su ruta.
create or replace function pg_temp.upload() returns text language plpgsql as $$
declare v_path text := to_char(now(), 'YYYY-MM-DD') || '/' || replace(gen_random_uuid()::text, '-', '') || '.png';
begin
  insert into storage.objects (bucket_id, name) values ('payment-receipts', v_path);
  return v_path;
end $$;
create or replace function pg_temp.url(p_path text) returns text language sql as $$
  select public.app_storage_host() || '/storage/v1/object/public/payment-receipts/' || p_path;
$$;
-- Cuántos de esos archivos lee esa persona, como la API de Storage.
create or replace function pg_temp.seen(p_paths text[]) returns text language plpgsql as $$
declare v text := ''; p text; n int;
begin
  foreach p in array p_paths loop
    execute 'set local role authenticated';
    select count(*) into n from storage.objects where bucket_id = 'payment-receipts' and name = p;
    execute 'reset role';
    v := v || n || ' ';
  end loop;
  return btrim(v);
end $$;

-- ---------------------------------------------------------------------
-- 1) a 3)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_main   uuid := (select id from public.branches where is_default limit 1);
  v_other  uuid;
  p_order  text := pg_temp.upload();
  p_resv   text := pg_temp.upload();
  p_away   text := pg_temp.upload();
  p_loose  text := pg_temp.upload();
  v_resv   uuid;
  v_cash   uuid;
  v_emp    uuid;
  v        text;
begin
  insert into public.branches (legal_entity_id, name)
  select legal_entity_id, 'PRUEBA F-160 sucursal' from public.branches where id = v_main
  returning id into v_other;
  perform pg_temp.nobody();
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, branch_id,
                             payment_receipt_url)
  values ('PRUEBA F-160 matriz', 'para_llevar', 'transferencia', 'nueva', 5, 5, v_main, pg_temp.url(p_order)),
         ('PRUEBA F-160 otra', 'para_llevar', 'transferencia', 'nueva', 5, 5, v_other, pg_temp.url(p_away));
  select id into v_resv from public.reservations where branch_id = v_main order by created_at desc limit 1;
  if v_resv is null then
    raise notice 'sin reservas en la base local: se omite el comprobante de reserva';
  else
    insert into public.reservation_payments (reservation_id, amount, method, receipt_url, status)
    values (v_resv, 1, 'transferencia', pg_temp.url(p_resv), 'por_verificar');
  end if;
  v_cash := pg_temp.mk_member(array['orders.view', 'payments.confirm'], v_main);
  v_emp := pg_temp.mk_member(array['orders.view'], v_main);

  perform pg_temp.as_user(v_cash);
  v := pg_temp.seen(array[p_order, p_resv, p_away, p_loose]);
  if v <> (case when v_resv is null then '1 0 0 0' else '1 1 0 0' end) then
    raise exception 'FALLA 1: con payments.confirm en la matriz debía leer los comprobantes de la matriz y no los de otra sucursal ni sueltos: %', v;
  end if;
  raise notice 'OK 1: quien confirma los cobros lee los comprobantes de su sucursal (pedido y reserva)';

  perform pg_temp.as_user(v_emp);
  v := pg_temp.seen(array[p_order, p_resv, p_away, p_loose]);
  if v <> '0 0 0 0' then
    raise exception 'FALLA 2: sin payments.confirm no debía leer ningún comprobante: %', v;
  end if;
  raise notice 'OK 2: sin payments.confirm, ninguno; 3) un archivo suelto, nadie del personal';
end $$;
rollback;
