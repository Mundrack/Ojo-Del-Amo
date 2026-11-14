-- =====================================================================
-- Los avisos con el teléfono bloqueado (6.9, Web Push) · pruebas como
-- postgres (CI). Cada bloque va en una transacción que se deshace. Las
-- claves son las del ejemplo del RFC 8291: no son de nadie.
--
-- 1) El interruptor: se prende solo con las claves y el correo de
--    privacidad; get_push_config da la clave pública solo encendido.
-- 2) save_push_subscription: apagado no; con el endpoint de un servicio de
--    push conocido (el simulado, solo en la pila local), las claves con su
--    forma y textos cortos de los eventos del seguimiento; un pedido
--    terminado no; hasta 3 teléfonos; el mismo teléfono se actualiza.
-- 3) El despertador: un cambio de estado o de pago con teléfonos suscritos
--    encola la llamada a push-order (pg_net) con el cambio; sin suscritos o
--    apagado, nada; cerrar como «No retirado» (B6.6, F-95) no avisa
--    «Entregado».
-- 4) push_result: entregado, ya no existe (404/410), 5 fallas y el último
--    aviso del pedido; al terminar no quedan el endpoint ni las claves.
-- 5) push_store_keys: una sola vez, la privada en Vault.
-- 6) La API: el público solo lee la configuración y se suscribe; el resto,
--    solo service_role o el dueño; las tablas, cerradas.
-- 7) La conservación mensual termina las suscripciones que quedaron vivas.
-- =====================================================================
\set ON_ERROR_STOP on

-- Una sesión simulada (auth.uid() lee el «sub» de los claims). Null = sin sesión.
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
$$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'push-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Las claves y el contacto listos, y el interruptor como se pida.
create or replace function pg_temp.push_ready(p_on boolean) returns void language plpgsql as $$
begin
  insert into public.push_vapid (id, public_key)
  values (1, 'BP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A8')
  -- En una base que dura (ci:local), la e2e ya pudo preparar claves de verdad:
  -- la de prueba las reemplaza dentro de la transacción, que se deshace.
  on conflict (id) do update set public_key = excluded.public_key;
  update public.business_profile set privacy_email = 'privacidad@ci.test'
   where tenant_id = public.current_tenant_id();
  insert into public.app_settings (key, value) values ('push_notifications', jsonb_build_object('enabled', p_on))
  on conflict (key) do update set value = excluded.value;
  if not exists (select 1 from vault.secrets where name = 'jobs_base_url') then
    perform vault.create_secret('http://kong:8000/functions/v1', 'jobs_base_url');
  end if;
  if not exists (select 1 from vault.secrets where name = 'jobs_dispatch_token') then
    perform vault.create_secret('token-de-prueba-6-9-avisos-push', 'jobs_dispatch_token');
  end if;
end $$;
-- Un pedido del local, sin cobrar, en el estado que se pida.
create or replace function pg_temp.open_order(p_status text default 'nueva') returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total, branch_id)
  values ('CI 6.9', 'para_llevar', p_status::public.order_status, 'pendiente', 'efectivo', 9, 9,
          (select id from public.branches where is_default limit 1))
  returning id into v_id;
  return v_id;
end $$;
-- Una suscripción válida de un «teléfono» (el endpoint cambia con el sufijo).
create or replace function pg_temp.sub(p_order uuid, p_suffix text) returns jsonb language sql as $$
  select jsonb_build_object(
    'order_id', p_order,
    'endpoint', 'https://fcm.googleapis.com/fcm/send/ci-' || p_suffix,
    'p256dh', 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4',
    'auth', 'BTBZMqHH6r4Tts7J_aSIgg',
    'texts', jsonb_build_object('preparing', 'Tu pedido: En preparación', 'paid', 'Tu pago fue confirmado ✔'));
$$;

-- 1) El interruptor -------------------------------------------------------
begin;
do $$
declare v_cfg jsonb;
begin
  delete from public.app_settings where key = 'push_notifications';
  if public.validate_app_setting('push_notifications', '{"enabled": false}') is not null then
    raise exception 'FALLA §1a: apagarlo siempre se puede';
  end if;
  if public.validate_app_setting('push_notifications', '{"enabled": "si"}') is null
     or public.validate_app_setting('push_notifications', '{"enabled": true, "x": 1}') is null then
    raise exception 'FALLA §1b: lo que no es {enabled: booleano} debió rechazarse';
  end if;
  if not exists (select 1 from public.push_vapid)
     and public.validate_app_setting('push_notifications', '{"enabled": true}') not like 'Primero prepara los avisos%' then
    raise exception 'FALLA §1c: sin las claves no se prende';
  end if;
  insert into public.push_vapid (id, public_key)
  values (1, 'BP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A8')
  -- En una base que dura (ci:local), la e2e ya pudo preparar claves de verdad:
  -- la de prueba las reemplaza dentro de la transacción, que se deshace.
  on conflict (id) do update set public_key = excluded.public_key;
  update public.business_profile set privacy_email = null where tenant_id = public.current_tenant_id();
  if public.validate_app_setting('push_notifications', '{"enabled": true}') not like 'Falta el correo de privacidad%' then
    raise exception 'FALLA §1d: sin el correo de privacidad (el contacto de VAPID) no se prende';
  end if;
  update public.business_profile set privacy_email = 'privacidad@ci.test' where tenant_id = public.current_tenant_id();
  if public.validate_app_setting('push_notifications', '{"enabled": true}') is not null then
    raise exception 'FALLA §1e: con las claves y el correo se prende';
  end if;
  v_cfg := public.get_push_config();
  if (v_cfg->>'enabled')::boolean or v_cfg->>'public_key' is not null then
    raise exception 'FALLA §1f: apagado, la web no recibe la clave: %', v_cfg;
  end if;
  insert into public.app_settings (key, value) values ('push_notifications', '{"enabled": true}');
  v_cfg := public.get_push_config();
  if not (v_cfg->>'enabled')::boolean or v_cfg->>'public_key' not like 'BP4z9%' then
    raise exception 'FALLA §1g: encendido, la web recibe la clave pública: %', v_cfg;
  end if;
  raise notice 'OK §1: el interruptor pide las claves y el correo de privacidad; la clave pública solo encendido';
end $$;
rollback;

-- 2) Suscribirse ---------------------------------------------------------
begin;
do $$
declare
  v_order uuid;
  v_done  uuid;
  v_r     jsonb;
begin
  perform pg_temp.push_ready(false);
  v_order := pg_temp.open_order();
  v_r := public.save_push_subscription(pg_temp.sub(v_order, 'a'));
  if v_r->>'error' is distinct from 'module_disabled' then
    raise exception 'FALLA §2a: apagado no se suscribe nadie: %', v_r;
  end if;
  perform pg_temp.push_ready(true);
  v_r := public.save_push_subscription(pg_temp.sub(v_order, 'a'));
  if (v_r->>'ok')::boolean is not true then
    raise exception 'FALLA §2b: un teléfono con el endpoint de FCM y sus claves se suscribe: %', v_r;
  end if;
  -- Endpoints que no son de un servicio de push: nunca.
  foreach v_r in array array[
      pg_temp.sub(v_order, 'b') || '{"endpoint": "https://evil.example.com/push"}',
      pg_temp.sub(v_order, 'b') || '{"endpoint": "http://fcm.googleapis.com/fcm/send/x"}',
      pg_temp.sub(v_order, 'b') || '{"endpoint": "https://fcm.googleapis.com.evil.com/x"}',
      pg_temp.sub(v_order, 'b') || '{"p256dh": "corta"}',
      pg_temp.sub(v_order, 'b') || '{"auth": "BTBZMqHH6r4Tts7J_aSIg"}',
      pg_temp.sub(v_order, 'b') || '{"texts": {"nueva": "hola"}}',
      pg_temp.sub(v_order, 'b') || jsonb_build_object('texts', jsonb_build_object('paid', repeat('x', 121))),
      pg_temp.sub(v_order, 'b') || '{"texts": {"paid": 7}}'] loop
    if public.save_push_subscription(v_r)->>'error' is distinct from 'invalid_input' then
      raise exception 'FALLA §2c: debió rechazarse: %', v_r - 'p256dh';
    end if;
  end loop;
  -- El simulado solo existe en la pila local (jobs_base_url de kong).
  v_r := pg_temp.sub(v_order, 'b') || jsonb_build_object('endpoint',
    'http://kong:8000/functions/v1/push-simulado/aaa.bbb.ccc?b=ddd');
  if (public.save_push_subscription(v_r)->>'ok')::boolean is not true then
    raise exception 'FALLA §2d: en la pila local, el servicio simulado se acepta';
  end if;
  perform vault.update_secret((select id from vault.secrets where name = 'jobs_base_url'),
                              'https://proyecto.supabase.co/functions/v1');
  if public.push_endpoint_ok('http://kong:8000/functions/v1/push-simulado/aaa.bbb.ccc') then
    raise exception 'FALLA §2e: fuera de la pila local, el simulado no es un servicio de push';
  end if;
  perform vault.update_secret((select id from vault.secrets where name = 'jobs_base_url'),
                              'http://kong:8000/functions/v1');
  -- El mismo teléfono se actualiza; el cuarto no entra.
  v_r := public.save_push_subscription(pg_temp.sub(v_order, 'a') || '{"texts": {"paid": "Pagado"}}');
  if (v_r->>'ok')::boolean is not true
     or (select count(*) from public.push_subscriptions where order_id = v_order and ended_at is null) <> 2
     or (select texts->>'paid' from public.push_subscriptions
          where order_id = v_order and endpoint like '%/ci-a') <> 'Pagado' then
    raise exception 'FALLA §2f: el mismo teléfono se actualiza, no se repite: %', v_r;
  end if;
  perform public.save_push_subscription(pg_temp.sub(v_order, 'c'));
  v_r := public.save_push_subscription(pg_temp.sub(v_order, 'd'));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §2g: el cuarto teléfono no entra: %', v_r;
  end if;
  -- Un pedido que ya terminó, o que no existe, no.
  v_done := pg_temp.open_order('entregado');
  if public.save_push_subscription(pg_temp.sub(v_done, 'a'))->>'error' is distinct from 'invalid_state'
     or public.save_push_subscription(pg_temp.sub(gen_random_uuid(), 'a'))->>'error' is distinct from 'not_found' then
    raise exception 'FALLA §2h: un pedido terminado o que no existe no recibe suscripciones';
  end if;
  raise notice 'OK §2: solo encendido, con un servicio de push conocido, claves y textos con forma, pedidos abiertos y hasta 3 teléfonos';
end $$;
rollback;

-- 3) El despertador -------------------------------------------------------
begin;
do $$
declare
  v_order  uuid;
  v_other  uuid;
  v_closed uuid;
  v_before bigint;
  v_body   jsonb;
begin
  if to_regclass('net.http_request_queue') is null then
    raise notice 'OMITIDO §3: sin pg_net en esta base';
    return;
  end if;
  perform pg_temp.push_ready(true);
  v_order := pg_temp.open_order();
  v_other := pg_temp.open_order();
  perform public.save_push_subscription(pg_temp.sub(v_order, 'a'));
  select count(*) into v_before from net.http_request_queue;
  update public.orders set status = 'preparando' where id = v_order;
  if (select count(*) from net.http_request_queue) <> v_before + 1 then
    raise exception 'FALLA §3a: el cambio de estado con un teléfono suscrito no encoló el aviso';
  end if;
  select convert_from(body, 'UTF8')::jsonb into v_body from net.http_request_queue order by id desc limit 1;
  if v_body->>'action' <> 'notify' or v_body->>'order_id' <> v_order::text
     or v_body->>'status' <> 'preparando' or v_body->>'previous_status' <> 'nueva'
     or (select url from net.http_request_queue order by id desc limit 1) not like '%/push-order' then
    raise exception 'FALLA §3b: el aviso no lleva el cambio a push-order: %', v_body;
  end if;
  update public.orders set payment_status = 'pagada' where id = v_order;
  if (select count(*) from net.http_request_queue) <> v_before + 2 then
    raise exception 'FALLA §3c: el pago también se avisa';
  end if;
  -- Sin suscritos, o con el interruptor apagado, nada.
  update public.orders set status = 'preparando' where id = v_other;
  perform pg_temp.push_ready(false);
  update public.orders set status = 'retirada' where id = v_order;
  if (select count(*) from net.http_request_queue) <> v_before + 2 then
    raise exception 'FALLA §3d: sin suscritos o apagado no se despierta a nadie';
  end if;
  -- B6.6 (F-95): cerrar como «No retirado» pasa el pedido a «entregado» sin
  -- avisarle «Entregado» a quien nunca lo retiró.
  perform pg_temp.push_ready(true);
  v_closed := pg_temp.open_order('retirada');
  update public.orders set payment_status = 'pagada' where id = v_closed;
  perform public.save_push_subscription(pg_temp.sub(v_closed, 'a'));
  select count(*) into v_before from net.http_request_queue;
  perform pg_temp.as_user(pg_temp.mk_admin());
  if not coalesce((public.close_not_picked_up(jsonb_build_object('order_id', v_closed))->>'ok')::boolean, false) then
    raise exception 'FALLA §3e: no se pudo cerrar el pedido como «No retirado»';
  end if;
  perform pg_temp.as_user(null);
  if (select count(*) from net.http_request_queue) <> v_before then
    raise exception 'FALLA §3e: cerrar como «No retirado» avisó «Entregado»';
  end if;
  raise notice 'OK §3: un cambio de estado o de pago con teléfonos suscritos despierta a push-order con el cambio; si no, nada; «No retirado» no avisa';
end $$;
rollback;

-- 4) Cómo le fue a cada aviso ------------------------------------------
begin;
do $$
declare
  v_order uuid;
  v_ids   uuid[];
  i       int;
begin
  perform pg_temp.push_ready(true);
  v_order := pg_temp.open_order();
  perform public.save_push_subscription(pg_temp.sub(v_order, 'a'));
  perform public.save_push_subscription(pg_temp.sub(v_order, 'b'));
  perform public.save_push_subscription(pg_temp.sub(v_order, 'c'));
  select array_agg(id order by endpoint) into v_ids from public.push_subscriptions where order_id = v_order;
  perform public.push_result(jsonb_build_object('order_id', v_order, 'results', jsonb_build_array(
    jsonb_build_object('id', v_ids[1], 'status', 201), jsonb_build_object('id', v_ids[2], 'status', 410))));
  if (select sent_count from public.push_subscriptions where id = v_ids[1]) <> 1
     or (select end_reason from public.push_subscriptions where id = v_ids[2]) <> 'rechazado'
     or (select endpoint from public.push_subscriptions where id = v_ids[2]) is not null then
    raise exception 'FALLA §4a: entregado cuenta; 410 termina la suscripción sin su endpoint';
  end if;
  for i in 1..5 loop
    perform public.push_result(jsonb_build_object('order_id', v_order, 'results', jsonb_build_array(
      jsonb_build_object('id', v_ids[3], 'status', 500))));
  end loop;
  if (select end_reason from public.push_subscriptions where id = v_ids[3]) <> 'fallas' then
    raise exception 'FALLA §4b: tras 5 fallas seguidas la suscripción termina';
  end if;
  perform public.push_result(jsonb_build_object('order_id', v_order, 'final', true, 'results', '[]'::jsonb));
  if exists (select 1 from public.push_subscriptions where order_id = v_order and ended_at is null)
     or (select end_reason from public.push_subscriptions where id = v_ids[1]) <> 'cerrado'
     or exists (select 1 from public.push_subscriptions where order_id = v_order
                 and (endpoint is not null or p256dh is not null or auth is not null)) then
    raise exception 'FALLA §4c: tras el último aviso no queda ninguna viva ni sus claves';
  end if;
  if (select sent_count from public.push_subscriptions where id = v_ids[1]) <> 1 then
    raise exception 'FALLA §4d: la fila conserva sus cuentas (R6)';
  end if;
  raise notice 'OK §4: entregado, 404/410, 5 fallas y el último aviso; al terminar quedan la fila y sus cuentas, sin endpoint ni claves';
end $$;
rollback;

-- 5) Las claves VAPID ------------------------------------------------------
begin;
do $$
declare v_r jsonb;
begin
  -- Si la base ya tiene claves (una corrida anterior), se apartan dentro de la transacción.
  delete from public.push_vapid;
  perform vault.update_secret(id, null, 'push_vapid_private_apartada_' || id::text)
     from vault.secrets where name = 'push_vapid_private';
  if public.push_store_keys('{"public_key": "B123", "private_key": "x"}')->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §5a: unas claves sin forma no se guardan';
  end if;
  v_r := public.push_store_keys(jsonb_build_object(
    'public_key', 'BP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A8',
    'private_key', 'yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw'));
  if (v_r->>'created')::boolean is not true
     or (select decrypted_secret from vault.decrypted_secrets where name = 'push_vapid_private')
        <> 'yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw' then
    raise exception 'FALLA §5b: la primera vez guarda la pública y la privada en Vault: %', v_r;
  end if;
  v_r := public.push_store_keys(jsonb_build_object(
    'public_key', 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4',
    'private_key', 'q1dXpw3UpT5VOmu_cf_v6ih07Aems3njxI-JWgLcM94'));
  if (v_r->>'created')::boolean is not false
     or (select public_key from public.push_vapid) not like 'BP4z9%' then
    raise exception 'FALLA §5c: una segunda vez no cambia las claves: %', v_r;
  end if;
  raise notice 'OK §5: las claves se guardan una sola vez, la privada en Vault';
end $$;
rollback;

-- 6) La API -----------------------------------------------------------------
begin;
do $$
declare
  v_fn    text;
  v_admin uuid := pg_temp.mk_admin();
begin
  foreach v_fn in array array['public.get_push_config()', 'public.save_push_subscription(jsonb)'] loop
    if not has_function_privilege('anon', v_fn, 'EXECUTE') then
      raise exception 'FALLA §6a: el público debe poder ejecutar %', v_fn;
    end if;
  end loop;
  foreach v_fn in array array['public.push_targets(jsonb)', 'public.push_result(jsonb)', 'public.push_store_keys(jsonb)',
                              'public.push_ready_for(uuid)', 'public.push_enabled_for(uuid)', 'public.push_endpoint_ok(text)',
                              'public.orders_push_notify()'] loop
    if has_function_privilege('anon', v_fn, 'EXECUTE') or has_function_privilege('authenticated', v_fn, 'EXECUTE') then
      raise exception 'FALLA §6b: la API no ejecuta %', v_fn;
    end if;
  end loop;
  if has_table_privilege('anon', 'public.push_subscriptions', 'SELECT')
     or has_table_privilege('authenticated', 'public.push_subscriptions', 'SELECT')
     or has_table_privilege('authenticated', 'public.push_subscriptions', 'INSERT')
     or has_table_privilege('authenticated', 'public.push_vapid', 'SELECT') then
    raise exception 'FALLA §6c: las tablas de los avisos no se tocan por la API';
  end if;
  perform pg_temp.as_user(gen_random_uuid());
  if public.get_push_status()->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §6d: el estado de los avisos es solo del dueño';
  end if;
  perform pg_temp.as_user(v_admin);
  if (public.get_push_status()->>'ok')::boolean is not true then
    raise exception 'FALLA §6e: el dueño ve el estado de los avisos';
  end if;
  perform pg_temp.as_user(null);
  raise notice 'OK §6: el público lee la configuración y se suscribe; lo demás es de service_role o del dueño; las tablas, cerradas';
end $$;
rollback;

-- 7) La conservación mensual -------------------------------------------
begin;
do $$
declare
  v_open   uuid;
  v_closed uuid;
begin
  perform pg_temp.push_ready(true);
  v_open := pg_temp.open_order();
  v_closed := pg_temp.open_order();
  perform public.save_push_subscription(pg_temp.sub(v_open, 'a'));
  perform public.save_push_subscription(pg_temp.sub(v_closed, 'a'));
  -- El pedido se cerró sin que su último aviso terminara la suscripción.
  update public.orders set status = 'cancelada' where id = v_closed;
  perform public.run_scheduled_retention('manual');
  if (select end_reason from public.push_subscriptions where order_id = v_closed) is distinct from 'conservacion'
     or (select ended_at from public.push_subscriptions where order_id = v_open) is not null then
    raise exception 'FALLA §7: la conservación termina la de un pedido cerrado y deja la de uno abierto';
  end if;
  raise notice 'OK §7: la conservación mensual termina las suscripciones que quedaron vivas';
end $$;
rollback;
