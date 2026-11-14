-- =====================================================================
-- A domicilio, el local más cercano (6.1, pedido del dueño del 22-oct,
-- docs/42) · pruebas como postgres (CI). Cada bloque se deshace.
--
-- El negocio tiene su pin en Iñaquito; «CI Norte» queda 5 km al norte y la
-- persona marca su punto en Kennedy, 300 m al sur de «CI Norte» (4,7 km del
-- negocio). Tramos: hasta 1 km, $1; hasta 6 km, $3.
-- 1) Con un solo local todo sigue igual: el principal, medido desde el pin
--    del negocio, sin nombrar el local en el mapa.
-- 2) Con dos, el mapa de la web nombra el más cercano y cotiza desde él; el
--    pedido del público va a ese local (el que mande se ignora) con su
--    tarifa y su distancia.
-- 3) El personal registra el domicilio de su local y se mide desde él.
-- 4) Un local sin pedidos de la web, cerrado o sin punto no entrega.
-- 5) Solo el dueño marca o quita el punto de un local.
-- =====================================================================
\set ON_ERROR_STOP on

-- D123 (docs/09): el público pide solo dentro del horario, y esta suite corre
-- a cualquier hora. Lo que prueba no es el horario (eso es
-- verificar-horario-de-pedidos.sql): cada bloque que crea pedidos o reservas
-- de la web abre el local todo el día (00:00 a 00:00) dentro de su
-- transacción, que se deshace.
create or replace function pg_temp.open_all_day() returns void language sql as $$
  update public.business_hours set opens_at = '00:00', closes_at = '00:00', closed = false
   where tenant_id = public.current_tenant_id();
  delete from public.app_settings where key = 'closed_on_holidays';
  -- D125: ni la decisión de un feriado (la base nueva no trae ninguna).
  delete from public.business_hours_exceptions where tenant_id = public.current_tenant_id();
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
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'domicilio-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.item(p_name text) returns uuid language sql as $$
  select id from public.menu_items where name = p_name and archived_at is null order by created_at limit 1;
$$;
-- El mapa encendido, los tramos de la prueba y el pin del negocio en Iñaquito.
create or replace function pg_temp.setup() returns void language plpgsql as $$
begin
  delete from public.rate_limits;
  perform pg_temp.open_all_day();
  perform pg_temp.as_user(null);
  update public.module_switches set enabled = true where key = 'module_mapa';
  insert into public.app_settings (key, value)
  values ('delivery_fee_tiers', '[{"up_to_m": 1000, "fee": 1}, {"up_to_m": 6000, "fee": 3}]'::jsonb),
         ('delivery_fee_beyond', '"whatsapp"'::jsonb)
  on conflict (key) do update set value = excluded.value;
  update public.business_profile set lat = -0.1855, lng = -78.4853;
  update public.branches set lat = null, lng = null;
end $$;
-- «CI Norte»: 5 km al norte del negocio, abierto y con pedidos de la web.
-- D117 (docs/09): cada sucursal lleva su propio stock y una nueva empieza en
-- 0; lo que prueba esta suite es qué local entrega, así que Norte recibe lo
-- que pide la Limonada del domicilio de prueba.
create or replace function pg_temp.norte() returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.branches (legal_entity_id, name, status, web_orders, lat, lng)
  select legal_entity_id, 'CI Norte', 'active', true, -0.1405, -78.4853
    from public.branches where is_default
  returning id into v_id;
  perform public.inventory_apply(rl.inventory_item_id, 'ajuste', 10, null, null, null,
                                 'CI D117: stock de la sucursal nueva', now(), v_id)
     from (select distinct x.inventory_item_id
             from public.recipe_lines_for(pg_temp.item('Limonada'), null, false) x) rl;
  return v_id;
end $$;
-- Una captura recién subida al bucket: desde F-85 (migración 20261028010000)
-- create_order exige que el archivo exista, como attach_order_receipt.
create or replace function pg_temp.receipt() returns text language plpgsql as $$
declare
  v_path text := to_char(now() at time zone 'America/Guayaquil', 'YYYY-MM-DD') || '/'
                 || replace(gen_random_uuid()::text, '-', '') || '.png';
begin
  insert into storage.objects (bucket_id, name) values ('payment-receipts', v_path);
  return public.app_storage_host() || '/storage/v1/object/public/payment-receipts/' || v_path;
end $$;
-- Un domicilio con el punto en Kennedy.
create or replace function pg_temp.delivery(p_extra jsonb) returns jsonb language sql as $$
  select public.create_order(
    jsonb_build_object(
      'client_ref', gen_random_uuid(),
      'customer_name', 'CI Domicilio', 'customer_phone', '09900000' || (10 + floor(random() * 80))::int,
      'order_type', 'domicilio', 'address', 'Av. de prueba 321',
      'payment_method', 'transferencia',
      'payment_receipt_url', pg_temp.receipt(),
      'consent_version', (select value #>> '{}' from public.app_settings where key = 'privacy_version'),
      'location', jsonb_build_object('lat', -0.1432, 'lng', -78.4853, 'source', 'pin')
    ) || coalesce(p_extra, '{}'::jsonb),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.item('Limonada'), 'quantity', 1)));
$$;

-- ---------------------------------------------------------------------
-- 1) Con un solo local, todo como antes
-- ---------------------------------------------------------------------
begin;
do $$
declare
  o jsonb;
  z jsonb;
begin
  perform pg_temp.setup();
  o := public.delivery_origin(-0.1432, -78.4853, null);
  if (o->>'branch_id')::uuid <> public.default_branch_id()
     or (o->>'distance_km')::numeric not between 4.6 and 4.8 or (o->>'many')::boolean then
    raise exception 'FALLA §1a: un solo local entrega desde el pin del negocio: %', o;
  end if;
  z := public.delivery_zone_for(-0.1432, -78.4853);
  if (z->>'ok')::boolean is not true or z ? 'branch' and z->>'branch' is not null
     or (z->>'fee')::numeric <> 3 then
    raise exception 'FALLA §1b: el mapa no nombra el local y cobra el tramo de 4,7 km: %', z;
  end if;
  raise notice 'OK §1: con un solo local el domicilio sigue saliendo del principal';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Con dos locales, el más cercano: en el mapa y en el pedido
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_norte uuid;
  o       jsonb;
  z       jsonb;
  r       jsonb;
begin
  perform pg_temp.setup();
  v_norte := pg_temp.norte();
  o := public.delivery_origin(-0.1432, -78.4853, null);
  if (o->>'branch_id')::uuid <> v_norte or (o->>'distance_km')::numeric not between 0.25 and 0.35
     or (o->>'many')::boolean is not true then
    raise exception 'FALLA §2a: entrega «CI Norte», a 300 m: %', o;
  end if;
  z := public.delivery_zone_for(-0.1432, -78.4853);
  if z->>'branch' is distinct from 'CI Norte' or (z->>'fee')::numeric <> 1 then
    raise exception 'FALLA §2b: el mapa nombra el local que entrega y cotiza desde él: %', z;
  end if;
  -- El local que mande la web para un domicilio con punto no cuenta.
  r := pg_temp.delivery(jsonb_build_object('branch_id', public.default_branch_id()));
  if (r->>'ok')::boolean is not true
     or (select row(branch_id = v_norte, delivery_fee, delivery_fee_source)::text
           from public.orders where id = (r->>'order_id')::uuid) <> '(t,1.00,tarifa)'
     or (select distance_km from public.order_delivery where order_id = (r->>'order_id')::uuid)
        not between 0.25 and 0.35 then
    raise exception 'FALLA §2c: el pedido va al local más cercano con su tarifa y su distancia: %', r;
  end if;
  raise notice 'OK §2: con dos locales, el mapa y el pedido usan el más cercano';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) El personal registra el domicilio de su local
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_norte uuid;
  r       jsonb;
begin
  perform pg_temp.setup();
  v_norte := pg_temp.norte();
  perform pg_temp.as_user(pg_temp.mk_admin());
  r := pg_temp.delivery(null);
  if (r->>'ok')::boolean is not true
     or (select row(branch_id = public.default_branch_id(), delivery_fee)::text
           from public.orders where id = (r->>'order_id')::uuid) <> '(t,3.00)' then
    raise exception 'FALLA §3a: sin elegir, el personal registra en el principal y se mide desde él: %', r;
  end if;
  r := pg_temp.delivery(jsonb_build_object('branch_id', v_norte));
  if (r->>'ok')::boolean is not true
     or (select row(branch_id = v_norte, delivery_fee)::text
           from public.orders where id = (r->>'order_id')::uuid) <> '(t,1.00)' then
    raise exception 'FALLA §3b: el local que elige el personal entrega y se mide desde él: %', r;
  end if;
  raise notice 'OK §3: el personal registra el domicilio de su local';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Sin pedidos de la web, cerrado o sin punto, no entrega
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_norte uuid;
  o       jsonb;
begin
  perform pg_temp.setup();
  v_norte := pg_temp.norte();
  update public.branches set web_orders = false where id = v_norte;
  o := public.delivery_origin(-0.1432, -78.4853, null);
  if (o->>'branch_id')::uuid <> public.default_branch_id() then
    raise exception 'FALLA §4a: un local sin pedidos de la web no entrega: %', o;
  end if;
  update public.branches set web_orders = true, status = 'temporarily_closed' where id = v_norte;
  o := public.delivery_origin(-0.1432, -78.4853, null);
  if (o->>'branch_id')::uuid <> public.default_branch_id() then
    raise exception 'FALLA §4b: un local cerrado no entrega: %', o;
  end if;
  update public.branches set status = 'active', lat = null, lng = null where id = v_norte;
  o := public.delivery_origin(-0.1432, -78.4853, null);
  if (o->>'branch_id')::uuid <> public.default_branch_id() or (o->>'distance_km')::numeric not between 4.6 and 4.8 then
    raise exception 'FALLA §4c: un local sin punto en el mapa no se elige: %', o;
  end if;
  update public.business_profile set lat = null, lng = null;
  o := public.delivery_origin(-0.1432, -78.4853, null);
  if (o->>'branch_id')::uuid <> public.default_branch_id() or o->>'distance_km' is not null then
    raise exception 'FALLA §4d: sin ningún punto, el principal y sin distancia (sin tarifa): %', o;
  end if;
  raise notice 'OK §4: solo entrega un local abierto, con pedidos de la web y con su punto';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Solo el dueño marca o quita el punto de un local
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_norte uuid;
  r       jsonb;
begin
  perform pg_temp.setup();
  v_norte := pg_temp.norte();
  r := public.set_branch_location(jsonb_build_object('branch_id', v_norte, 'lat', -0.1, 'lng', -78.4));
  if r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §5a: el público no marca locales: %', r;
  end if;
  perform pg_temp.as_user(pg_temp.mk_admin());
  r := public.set_branch_location(jsonb_build_object('branch_id', v_norte, 'lat', -0.123456, 'lng', -78.4));
  if (r->>'ok')::boolean is not true
     or (select row(lat, lng)::text from public.branches where id = v_norte) <> '(-0.123456,-78.400000)' then
    raise exception 'FALLA §5b: el dueño marca el punto: %', r;
  end if;
  r := public.set_branch_location(jsonb_build_object('branch_id', v_norte, 'lat', -0.1));
  if r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §5c: sin longitud no se guarda: %', r;
  end if;
  r := public.set_branch_location(jsonb_build_object('branch_id', v_norte, 'lat', 95, 'lng', -78.4));
  if r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §5d: fuera del mundo no se guarda: %', r;
  end if;
  r := public.set_branch_location(jsonb_build_object('branch_id', v_norte, 'lat', '', 'lng', ''));
  if (r->>'ok')::boolean is not true
     or (select lat from public.branches where id = v_norte) is not null then
    raise exception 'FALLA §5e: el dueño quita el punto: %', r;
  end if;
  raise notice 'OK §5: solo el dueño marca o quita el punto de un local';
end $$;
rollback;
