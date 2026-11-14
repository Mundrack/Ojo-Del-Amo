-- =====================================================================
-- Configuración y Datos personales con su regla en la base (lote 2b, frente
-- «Configuración y textos») · pruebas como postgres (CI y npm run ci:local).
-- Cada bloque va en una transacción que se deshace. Las sesiones se fabrican
-- con los claims, como verificar-reautenticacion-ajustes.sql.
--
-- 1) F-368 (migración 20261030130000): el plazo de facturación no baja de 7
--    años (la factura se conserva al menos 7 años por obligación
--    tributaria): set_app_setting rechaza 6 con el mensaje de la base antes
--    de pedir la reautenticación, y 7 a 20 pasan la validación.
-- 2) F-373 (migración 20261030135000): la cola de comprobantes la marca solo
--    mark_receipts_removed (el dueño, de 1 a 200, con data.receipts_removed
--    en la bitácora); un cliente no; la sesión del dueño no inserta, cambia
--    ni borra la cola por la API (42501), pero la lee.
-- 3) F-373: config.setting_changed guarda el antes y el después; el correo
--    de avisos de la IA, como «***», y un valor muy largo, como «[…]».
-- 4) F-373: la conservación cuenta las reservas que dejó sin contacto, en su
--    respuesta y en retention_runs.
-- Las rutas y los correos son inventados («ci/…», «@ci.test»).
-- =====================================================================
\set ON_ERROR_STOP on

-- Claims de una sesión: aal, amr y session_id tal cual.
create or replace function pg_temp.session(p_uid uuid, p_aal text, p_amr jsonb, p_session uuid default null)
returns void language sql as $$
  select set_config('request.jwt.claims',
    (jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', p_aal)
      || case when p_amr is null then '{}'::jsonb else jsonb_build_object('amr', p_amr) end
      || case when p_session is null then '{}'::jsonb else jsonb_build_object('session_id', p_session) end)::text,
    true);
$$;
create or replace function pg_temp.amr(p_method text, p_age int) returns jsonb language sql as $$
  select jsonb_build_object('method', p_method, 'timestamp', floor(extract(epoch from now())) - p_age);
$$;
-- Débil: solo la contraseña, en aal1 (entrar al panel sin la app).
create or replace function pg_temp.weak(p_uid uuid) returns void language sql as $$
  select pg_temp.session(p_uid, 'aal1', jsonb_build_array(pg_temp.amr('password', 0)));
$$;
create or replace function pg_temp.mk_user(p_role text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'cola-' || v_id || '@ci.test');
  if p_role <> 'cliente' then
    update public.profiles set role = p_role::public.profile_role where id = v_id;
  end if;
  return v_id;
end $$;
create or replace function pg_temp.code(p jsonb) returns text language sql as $$
  select case when p->>'ok' = 'true' then 'ok' else coalesce(p->>'error', 'sin_error') end;
$$;
create or replace function pg_temp.val(p_key text) returns jsonb language sql as $$
  select value from public.app_settings where key = p_key;
$$;

-- ---------------------------------------------------------------------
-- 1) F-368: el plazo de facturación no baja de 7 años
-- ---------------------------------------------------------------------
begin;
-- Sin la app exigida para entrar al panel (la sesión débil es de admin igual).
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
insert into public.app_settings (key, value) values ('billing_retention_years', '7')
on conflict (key) do update set value = excluded.value;
do $$
declare
  v_admin uuid := pg_temp.mk_user('admin');
  v_r     jsonb;
begin
  perform pg_temp.weak(v_admin);
  -- 6 (y 1) no pasan la validación: lo dice la base, antes de la reautenticación.
  foreach v_r in array array[public.set_app_setting('billing_retention_years', '6'),
                             public.set_app_setting('billing_retention_years', '1', 'Prueba')]
  loop
    if pg_temp.code(v_r) <> 'invalid_input'
       or v_r->>'message' is distinct from
          'El plazo de facturación va de 7 a 20 años: la factura se conserva al menos 7 años por obligación tributaria.'
       or pg_temp.val('billing_retention_years') is distinct from '7'::jsonb then
      raise exception 'FALLA §1: un plazo de facturación menor que 7 pasó la validación: %', v_r;
    end if;
  end loop;
  -- 7 (el mismo valor) se guarda sin la reautenticación; 8 y 20 pasan la
  -- validación y piden la reautenticación (es un plazo de conservación, S15);
  -- 21 no pasa.
  if pg_temp.code(public.set_app_setting('billing_retention_years', '7')) <> 'ok'
     or pg_temp.code(public.set_app_setting('billing_retention_years', '8')) <> 'reauth_required'
     or pg_temp.code(public.set_app_setting('billing_retention_years', '20')) <> 'reauth_required'
     or pg_temp.code(public.set_app_setting('billing_retention_years', '21')) <> 'invalid_input'
     or pg_temp.val('billing_retention_years') is distinct from '7'::jsonb then
    raise exception 'FALLA §1: de 7 a 20 años tienen que pasar la validación, y 21 no';
  end if;
  raise notice 'OK §1: el plazo de facturación no baja de 7 años (F-368)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) F-373: la cola de comprobantes se marca solo por la base
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin  uuid := pg_temp.mk_user('admin');
  v_client uuid := pg_temp.mk_user('cliente');
  v_before bigint := (select coalesce(max(id), 0) from public.audit_log);
  v_tag    text := replace(gen_random_uuid()::text, '-', '');
  v_ids    bigint[];
  v_other  bigint;
  v_r      jsonb;
  v_audit  public.audit_log%rowtype;
  v_stmt   text;
  v_denied int := 0;
  v_seen   int;
begin
  with ins as (
    insert into public.receipt_cleanup_queue (path, reason)
    values ('ci/cola-a-' || v_tag || '.png', 'ci'), ('ci/cola-b-' || v_tag || '.png', 'ci')
    returning id)
  select array_agg(id order by id) into v_ids from ins;
  insert into public.receipt_cleanup_queue (path, reason)
  values ('ci/cola-c-' || v_tag || '.png', 'ci') returning id into v_other;

  -- Un cliente no marca nada.
  perform pg_temp.weak(v_client);
  v_r := public.mark_receipts_removed(v_ids);
  if pg_temp.code(v_r) <> 'forbidden'
     or exists (select 1 from public.receipt_cleanup_queue where id = any (v_ids) and processed_at is not null) then
    raise exception 'FALLA §2: un cliente marcó la cola: %', v_r;
  end if;
  -- El dueño: la entrada se valida antes de tocar nada.
  perform pg_temp.weak(v_admin);
  if pg_temp.code(public.mark_receipts_removed(null)) <> 'invalid_input'
     or pg_temp.code(public.mark_receipts_removed('{}'::bigint[])) <> 'invalid_input'
     or pg_temp.code(public.mark_receipts_removed(array[v_ids[1], null])) <> 'invalid_input'
     or pg_temp.code(public.mark_receipts_removed(array(select generate_series(1, 201)::bigint))) <> 'invalid_input'
     or exists (select 1 from public.receipt_cleanup_queue where id = any (v_ids) and processed_at is not null) then
    raise exception 'FALLA §2: una lista vacía, nula, con un nulo o de más de 200 pasó la validación';
  end if;
  -- Marca las dos (y no la tercera) y lo deja en la bitácora, con quién.
  v_r := public.mark_receipts_removed(v_ids);
  select * into v_audit from public.audit_log
   where id > v_before and action = 'data.receipts_removed' order by id desc limit 1;
  if pg_temp.code(v_r) <> 'ok' or (v_r->>'marked')::int <> 2
     or (select count(*) from public.receipt_cleanup_queue where id = any (v_ids) and processed_at is not null) <> 2
     or (select processed_at from public.receipt_cleanup_queue where id = v_other) is not null
     or v_audit.id is null or v_audit.actor is distinct from v_admin
     or (v_audit.detail->>'count')::int <> 2 or v_audit.detail->'ids' is distinct from to_jsonb(v_ids)
     or position('ci/cola-' in v_audit.detail::text) > 0 then
    raise exception 'FALLA §2: el dueño no marcó la cola o la bitácora no es la esperada: % / %', v_r, to_jsonb(v_audit);
  end if;
  -- Otra vez, nada que marcar: responde 0 y no toca lo ya marcado.
  if (public.mark_receipts_removed(v_ids)->>'marked')::int <> 0 then
    raise exception 'FALLA §2: volvió a marcar lo ya marcado';
  end if;
  -- Por la API (como PostgREST), la sesión del dueño no escribe la cola,
  -- pero la lee; un cliente no la ve.
  set local role authenticated;
  foreach v_stmt in array array[
    format('update public.receipt_cleanup_queue set processed_at = now() where id = %s', v_other),
    format('delete from public.receipt_cleanup_queue where id = %s', v_other),
    'insert into public.receipt_cleanup_queue (path, reason) values (''ci/cola-api.png'', ''ci'')']
  loop
    begin
      execute v_stmt;
      raise exception 'FALLA §2: el dueño escribió la cola por la API: %', v_stmt;
    exception when insufficient_privilege then
      v_denied := v_denied + 1;
    end;
  end loop;
  select count(*) into v_seen from public.receipt_cleanup_queue where id = v_other;
  reset role;
  if v_denied <> 3 or v_seen <> 1
     or (select processed_at from public.receipt_cleanup_queue where id = v_other) is not null then
    raise exception 'FALLA §2: escrituras negadas % de 3, o el dueño no lee la cola (%)', v_denied, v_seen;
  end if;
  perform pg_temp.weak(v_client);
  set local role authenticated;
  select count(*) into v_seen from public.receipt_cleanup_queue where id = v_other;
  reset role;
  if v_seen <> 0 then
    raise exception 'FALLA §2: un cliente leyó la cola';
  end if;
  raise notice 'OK §2: la cola de comprobantes la marca solo mark_receipts_removed, con bitácora; por la API nadie la escribe y solo el dueño la lee';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) F-373: la bitácora de los ajustes guarda el antes y el después
-- ---------------------------------------------------------------------
begin;
insert into public.app_settings (key, value) values ('billing_retention_years', '7')
on conflict (key) do update set value = excluded.value;
insert into public.app_settings (key, value) values ('ai_notify_email', '""')
on conflict (key) do update set value = excluded.value;
do $$
declare
  v_before bigint := (select coalesce(max(id), 0) from public.audit_log);
  v_det    jsonb;
  v_steps  jsonb[];
begin
  -- Un número: el de antes y el de ahora.
  update public.app_settings set value = '8' where key = 'billing_retention_years';
  select detail into v_det from public.audit_log
   where id > v_before and action = 'config.setting_changed' and target_id = 'billing_retention_years'
   order by id desc limit 1;
  if v_det->'from' is distinct from '7'::jsonb or v_det->'to' is distinct from '8'::jsonb then
    raise exception 'FALLA §3: config.setting_changed no guardó el antes y el después: %', v_det;
  end if;
  -- El correo de avisos: que cambió, no cuál (vacío sí se ve: no es un dato).
  update public.app_settings set value = '"equipo@ci.test"' where key = 'ai_notify_email';
  update public.app_settings set value = '"otro@ci.test"' where key = 'ai_notify_email';
  update public.app_settings set value = '""' where key = 'ai_notify_email';
  select array_agg(detail order by id) into v_steps from public.audit_log
   where id > v_before and action = 'config.setting_changed' and target_id = 'ai_notify_email';
  if array_length(v_steps, 1) <> 3
     or v_steps[1] is distinct from '{"from": "", "to": "***"}'::jsonb
     or v_steps[2] is distinct from '{"from": "***", "to": "***"}'::jsonb
     or v_steps[3] is distinct from '{"from": "***", "to": ""}'::jsonb
     or position('@ci.test' in array_to_string(v_steps, ' ')) > 0 then
    raise exception 'FALLA §3: el correo de avisos quedó en la bitácora: %', v_steps;
  end if;
  -- Una clave nueva no tiene «antes»; un valor muy largo no se copia.
  insert into public.app_settings (key, value) values ('zzz_ci_valor_largo', to_jsonb(repeat('x', 700)));
  select detail into v_det from public.audit_log
   where id > v_before and action = 'config.setting_changed' and target_id = 'zzz_ci_valor_largo'
   order by id desc limit 1;
  if v_det is distinct from '{"from": null, "to": "[…]"}'::jsonb then
    raise exception 'FALLA §3: un valor largo se copió a la bitácora, o la clave nueva trajo un «antes»: %', v_det;
  end if;
  raise notice 'OK §3: config.setting_changed guarda el antes y el después, sin el correo de avisos ni lo muy largo';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) F-373: la conservación cuenta las reservas que dejó sin contacto
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_res    uuid;
  v_r      jsonb;
  v_n      int;
begin
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, holder_phone,
                                   advance_plan, status, channel, notes)
  values (v_branch, now() - interval '400 days', 4, 'PRUEBA F-373 Titular', '0999999373',
          'ninguno', 'abierta', 'web', 'PRUEBA nota')
  returning id into v_res;
  v_r := public.run_scheduled_retention('manual', 90, 7);
  select reservations_anonymized into v_n from public.retention_runs where id = (v_r->>'run_id')::bigint;
  if pg_temp.code(v_r) <> 'ok'
     or (select anonymized_at from public.reservations where id = v_res) is null
     or coalesce((v_r->>'reservations_anonymized')::int, 0) < 1
     or v_n is distinct from (v_r->>'reservations_anonymized')::int then
    raise exception 'FALLA §4: la conservación no contó las reservas que dejó sin contacto: % (fila: %)', v_r, v_n;
  end if;
  raise notice 'OK §4: la conservación cuenta las reservas que dejó sin contacto (%), en su respuesta y en la fila', v_n;
end $$;
rollback;
