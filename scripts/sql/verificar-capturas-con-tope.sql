-- =====================================================================
-- F-174 · Las capturas de pago se suben a un lugar reservado, con tope
-- (migración 20261027490000, docs/02) · pruebas como postgres (CI). Cada
-- bloque va en una transacción que se deshace.
--
-- 1) reserve_receipt_upload da una ruta reservada con la forma del bucket;
--    un tipo que no se acepta, invalid_input.
-- 2) La policy solo acepta una ruta reservada y vigente (como anon).
-- 3) El público tiene tope por conexión (10 por hora); el personal no lo
--    comparte (su tope es por persona).
-- 4) La limpieza diaria encola las capturas de más de 24 horas que nadie
--    usa, no las de un pedido ni las recientes, y borra las rutas vencidas.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_anon(p_ip text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true),
         set_config('request.headers', json_build_object('cf-connecting-ip', p_ip)::text, true);
$$;
create or replace function pg_temp.mk_staff() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'f174-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  return v_id;
end $$;
-- Los topes encendidos (la CI puede tenerlos apagados).
create or replace function pg_temp.limits_on() returns void language sql as $$
  update public.app_settings set value = 'null'::jsonb where key = 'rate_limits_disabled_until';
$$;

-- ---------------------------------------------------------------------
-- 1) y 2)
-- ---------------------------------------------------------------------
begin;
create temp table t_f174 (path text);
do $$
declare v_r jsonb;
begin
  perform pg_temp.limits_on();
  perform pg_temp.as_anon('198.51.100.11');
  v_r := public.reserve_receipt_upload('image/png');
  if v_r->>'ok' is distinct from 'true'
     or v_r->>'path' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}/[0-9a-f]{32}\.png$'
     or not public.receipt_slot_ok(v_r->>'path') then
    raise exception 'FALLA 1: debía dar una ruta reservada con la forma del bucket: %', v_r;
  end if;
  insert into t_f174 values (v_r->>'path');
  v_r := public.reserve_receipt_upload('image/gif');
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA 1: un GIF debía dar invalid_input: %', v_r;
  end if;
  if public.receipt_slot_ok('2026-10-25/' || replace(gen_random_uuid()::text, '-', '') || '.png') then
    raise exception 'FALLA 1: una ruta que nadie reservó no vale';
  end if;
  raise notice 'OK 1: la ruta sale reservada y con la forma del bucket; un GIF no';
end $$;
grant select on t_f174 to anon;
set local role anon;
do $$
begin
  insert into storage.objects (bucket_id, name)
  values ('payment-receipts', '2026-10-25/' || replace(gen_random_uuid()::text, '-', '') || '.png');
  raise exception 'FALLA 2: una ruta sin reservar debía rechazarse';
exception when insufficient_privilege then
  null;
end $$;
do $$
begin
  insert into storage.objects (bucket_id, name) values ('payment-receipts', (select path from t_f174));
exception when insufficient_privilege then
  raise exception 'FALLA 2: la ruta reservada debía aceptarse';
end $$;
reset role;
do $$
begin
  update public.receipt_upload_slots set expires_at = now() - interval '1 minute';
  if public.receipt_slot_ok((select path from t_f174)) then
    raise exception 'FALLA 2: una ruta vencida ya no vale';
  end if;
  raise notice 'OK 2: la policy acepta solo la ruta reservada y vigente';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Topes
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_r     jsonb;
  v_staff uuid := pg_temp.mk_staff();
begin
  perform pg_temp.limits_on();
  perform pg_temp.as_anon('198.51.100.22');
  for i in 1..10 loop
    v_r := public.reserve_receipt_upload('image/jpeg');
    if v_r->>'ok' is distinct from 'true' then
      raise exception 'FALLA 3: la captura % de 10 debía pasar: %', i, v_r;
    end if;
  end loop;
  v_r := public.reserve_receipt_upload('image/jpeg');
  if v_r->>'error' is distinct from 'rate_limited' then
    raise exception 'FALLA 3: la captura 11 de la misma conexión debía dar rate_limited: %', v_r;
  end if;
  perform pg_temp.as_anon('198.51.100.23');
  if public.reserve_receipt_upload('image/jpeg')->>'ok' is distinct from 'true' then
    raise exception 'FALLA 3: otra conexión no comparte el tope';
  end if;
  -- El personal desde la misma conexión del local: su tope es por persona.
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  perform set_config('request.headers', json_build_object('cf-connecting-ip', '198.51.100.22')::text, true);
  if public.reserve_receipt_upload('application/pdf')->>'ok' is distinct from 'true' then
    raise exception 'FALLA 3: el personal no comparte el tope de la conexión';
  end if;
  raise notice 'OK 3: 10 por hora por conexión; otra conexión y el personal, aparte';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) La limpieza diaria
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_old    text := '2026-10-20/' || replace(gen_random_uuid()::text, '-', '') || '.png';
  v_used   text := '2026-10-20/' || replace(gen_random_uuid()::text, '-', '') || '.png';
  v_new    text := '2026-10-25/' || replace(gen_random_uuid()::text, '-', '') || '.png';
  v_n      integer;
  v_order  uuid;
begin
  insert into storage.objects (bucket_id, name, created_at)
  values ('payment-receipts', v_old, now() - interval '2 days'),
         ('payment-receipts', v_used, now() - interval '2 days'),
         ('payment-receipts', v_new, now() - interval '1 hour');
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total,
                             payment_receipt_url)
  values ('PRUEBA F-174', 'para_llevar', 'transferencia', 'nueva', 5, 5,
          public.app_storage_host() || '/storage/v1/object/public/payment-receipts/' || v_used)
  returning id into v_order;
  insert into public.receipt_upload_slots (path, expires_at)
  values ('2026-10-20/' || replace(gen_random_uuid()::text, '-', '') || '.png', now() - interval '2 days');
  v_n := public.receipts_enqueue_orphans();
  if not exists (select 1 from public.receipt_cleanup_queue where path = v_old and reason = 'sin_usar')
     or exists (select 1 from public.receipt_cleanup_queue where path in (v_used, v_new))
     or exists (select 1 from public.receipt_upload_slots where expires_at < now() - interval '1 day') then
    raise exception 'FALLA 4: debía encolar solo la vieja sin usar y borrar la ruta vencida (%)', v_n;
  end if;
  if (public.receipts_pending(200) @> jsonb_build_array(jsonb_build_object('path', v_old))) is not true then
    raise exception 'FALLA 4: la limpieza diaria (receipts_pending) debía entregar la captura sin usar';
  end if;
  raise notice 'OK 4: la limpieza encola lo que nadie usó en 24 horas; no lo de un pedido ni lo reciente';
end $$;
rollback;
