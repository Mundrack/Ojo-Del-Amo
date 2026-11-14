-- =====================================================================
-- S15 completa (B9.1, migración 20261027070000; respuestas del dueño a
-- Q-B9.3 y Q-B8.4) · pruebas como postgres (CI y npm run ci:local). Cada
-- bloque va en una transacción que se deshace. Las sesiones se fabrican con
-- los claims (débil: solo contraseña, aal1; fuerte: contraseña y código de
-- la app más vieja de la cuenta, aal2), como verificar-automatizaciones.sql.
--
-- 1) set_app_setting: un plazo de conservación que cambia pide la
--    reautenticación fuerte y el motivo (sin cambio, no); la validación va
--    primero; con los dos, guarda y deja el antes, el después y el motivo.
-- 2) Los topes de la IA: bajarlos no espera; subirlos (o poner el primero)
--    pide lo mismo.
-- 3) save_sri_issuer: el tope de consumidor final y el recargo de servicio
--    piden lo mismo; los demás datos del emisor, no.
-- 4) save_branch: mover una sucursal a otra entidad legal pide lo mismo;
--    renombrarla, no.
-- 5) Quién: un cliente no cambia nada; la función que decide qué es
--    sensible es interna.
-- 6) D55 (migración 20261029170000): app_settings y payment_settings no se
--    escriben por la API, tampoco el dueño con la reautenticación fuerte;
--    él las lee y las cambia por las RPC; un cliente no las ve.
-- 7) D56 (migración 20261029180000): apagar la exigencia del código
--    (admin_mfa_required, staff_mfa_required) pide la reautenticación fuerte
--    y el motivo, con bitácora; encenderla o guardar true otra vez, no.
-- 8) D56: cambiar el banco, el tipo, el número, el titular o la cédula de una
--    cuenta bancaria ya guardada pide lo mismo; el correo y «mostrar la
--    cédula», no. D97 (migración 20261030130000): la primera cuenta también
--    lo pide (antes de D97, §8a afirmaba que no), y su bitácora dice que es
--    la primera, sin «antes». La bitácora guarda el antes y el después sin
--    el número entero ni la cédula. Las identificaciones son inventadas
--    (provincia 30 y ceros, como verificar-datos-por-cedula.sql).
-- 9) D79 (migración 20261029330000): apagar los límites de intentos del
--    público (ponerle una fecha a rate_limits_disabled_until) pide la
--    reautenticación fuerte y el motivo, con bitácora, también si la fecha
--    ya pasó; volver a encenderlos (null) no. rate_limits_active() lo refleja.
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
-- La sesión de la app del dueño: su factor verificado de hace 48 horas, subido a aal2.
create or replace function pg_temp.owner_session(p_uid uuid) returns uuid language plpgsql as $$
declare v_factor uuid := gen_random_uuid(); v_session uuid := gen_random_uuid();
begin
  insert into auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
  values (v_factor, p_uid, 'CI S15 ' || v_factor, 'totp', 'verified', now() - interval '48 hours', now());
  insert into auth.sessions (id, user_id, created_at, updated_at, factor_id, aal)
  values (v_session, p_uid, now(), now(), v_factor, 'aal2');
  return v_session;
end $$;
-- Fuerte: contraseña y código de ahora, en aal2, con la app del dueño.
create or replace function pg_temp.strong(p_uid uuid, p_session uuid) returns void language sql as $$
  select pg_temp.session(p_uid, 'aal2',
    jsonb_build_array(pg_temp.amr('totp', 0), pg_temp.amr('password', 0)), p_session);
$$;
-- Débil: solo la contraseña, en aal1 (entrar al panel sin la app).
create or replace function pg_temp.weak(p_uid uuid) returns void language sql as $$
  select pg_temp.session(p_uid, 'aal1', jsonb_build_array(pg_temp.amr('password', 0)));
$$;
create or replace function pg_temp.mk_user(p_role text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 's15-' || v_id || '@ci.test');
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
-- 1) Los plazos de conservación
-- ---------------------------------------------------------------------
begin;
-- Sin la app exigida para entrar al panel (las sesiones débiles son de admin igual).
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin   uuid := pg_temp.mk_user('admin');
  v_session uuid := pg_temp.owner_session(v_admin);
  v_before  bigint := (select coalesce(max(id), 0) from public.audit_log);
  v_now     int;
  v_r       jsonb;
  v_audit   public.audit_log%rowtype;
begin
  insert into public.app_settings (key, value) values ('contact_retention_days', '365')
  on conflict (key) do update set value = excluded.value;
  v_now := (pg_temp.val('contact_retention_days') #>> '{}')::int;
  perform pg_temp.weak(v_admin);
  if pg_temp.code(public.set_app_setting('contact_retention_days', to_jsonb(v_now))) <> 'ok' then
    raise exception 'FALLA §1: guardar el mismo plazo pidió la reautenticación';
  end if;
  if pg_temp.code(public.set_app_setting('contact_retention_days', '5')) <> 'invalid_input' then
    raise exception 'FALLA §1: la validación tiene que ir antes que la reautenticación';
  end if;
  if pg_temp.code(public.set_app_setting('contact_retention_days', '400', 'Lo pidió el abogado')) <> 'reauth_required'
     or (pg_temp.val('contact_retention_days') #>> '{}')::int <> v_now then
    raise exception 'FALLA §1: el plazo cambió con la sesión débil';
  end if;
  perform pg_temp.strong(v_admin, v_session);
  if pg_temp.code(public.set_app_setting('contact_retention_days', '400')) <> 'reauth_required'
     or pg_temp.code(public.set_app_setting('contact_retention_days', '400', 'no')) <> 'invalid_input'
     or (pg_temp.val('contact_retention_days') #>> '{}')::int <> v_now then
    raise exception 'FALLA §1: sin motivo (o con uno corto) el plazo cambió, o no se pidió el cuadro';
  end if;
  v_r := public.set_app_setting('contact_retention_days', '400', '  Lo pidió el abogado  ');
  select * into v_audit from public.audit_log
   where id > v_before and action = 'config.sensitive_setting_changed' and target_id = 'contact_retention_days'
   order by id desc limit 1;
  if pg_temp.code(v_r) <> 'ok' or (pg_temp.val('contact_retention_days') #>> '{}')::int <> 400
     or (v_audit.detail->>'from')::int <> v_now or (v_audit.detail->>'to')::int <> 400
     or v_audit.detail->>'reason' <> 'Lo pidió el abogado' or v_audit.actor <> v_admin then
    raise exception 'FALLA §1: con la reautenticación el plazo no cambió o la bitácora no tiene antes, después y motivo: % / %',
      v_r, to_jsonb(v_audit);
  end if;
  -- Un ajuste que no es sensible no la pide.
  perform pg_temp.weak(v_admin);
  if pg_temp.code(public.set_app_setting('abandoned_new_days', '3')) <> 'ok' then
    raise exception 'FALLA §1: un ajuste que no es sensible pidió la reautenticación';
  end if;
  raise notice 'OK §1: los plazos de conservación piden la reautenticación y el motivo, con bitácora';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Los topes de la IA: bajar no espera; subir pide la reautenticación
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin   uuid := pg_temp.mk_user('admin');
  v_session uuid := pg_temp.owner_session(v_admin);
  v_r       jsonb;
begin
  insert into public.app_settings (key, value) values ('ai_weekly_budget_usd', '1')
  on conflict (key) do update set value = excluded.value;
  perform pg_temp.weak(v_admin);
  -- La llamada que cambia va en su propia sentencia: dentro de un «or», Postgres
  -- puede leer el valor antes de cambiarlo.
  v_r := public.set_app_setting('ai_weekly_budget_usd', '0.5');
  if pg_temp.code(v_r) <> 'ok' or (pg_temp.val('ai_weekly_budget_usd') #>> '{}')::numeric <> 0.5 then
    raise exception 'FALLA §2: bajar el tope esperó la reautenticación';
  end if;
  if pg_temp.code(public.set_app_setting('ai_weekly_budget_usd', '1.5', 'Semana de lanzamiento')) <> 'reauth_required'
     or (pg_temp.val('ai_weekly_budget_usd') #>> '{}')::numeric <> 0.5 then
    raise exception 'FALLA §2: subir el tope no pidió la reautenticación';
  end if;
  -- Sin valor guardado, el primero que se pone cuenta como subida.
  delete from public.app_settings where key = 'ai_video_monthly_budget_usd';
  if pg_temp.code(public.set_app_setting('ai_video_monthly_budget_usd', '2')) <> 'reauth_required' then
    raise exception 'FALLA §2: el primer tope del video no pidió la reautenticación';
  end if;
  perform pg_temp.strong(v_admin, v_session);
  v_r := public.set_app_setting('ai_weekly_budget_usd', '1.5', 'Semana de lanzamiento');
  if pg_temp.code(v_r) <> 'ok'
     or (pg_temp.val('ai_weekly_budget_usd') #>> '{}')::numeric <> 1.5
     or not exists (select 1 from public.audit_log where action = 'config.sensitive_setting_changed'
                     and target_id = 'ai_weekly_budget_usd' and detail->>'reason' = 'Semana de lanzamiento') then
    raise exception 'FALLA §2: con la reautenticación el tope no subió o no quedó en la bitácora';
  end if;
  raise notice 'OK §2: bajar un tope de la IA no espera; subirlo pide la reautenticación y el motivo';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) El emisor: el tope de consumidor final y el recargo de servicio
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin   uuid := pg_temp.mk_user('admin');
  v_session uuid := pg_temp.owner_session(v_admin);
  v_main    uuid := (select id from public.legal_entities where tenant_id = public.current_tenant_id() and is_default);
  v_before  bigint := (select coalesce(max(id), 0) from public.audit_log);
  v_issuer  jsonb;
  v_r       jsonb;
  v_audit   public.audit_log%rowtype;
begin
  -- El emisor como lo deja la suite: sin catastro, 0 % y 50 USD, y lo que sale
  -- en la factura como lo manda la prueba (desde F-164 cambiarlo también pide
  -- la reautenticación).
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, tourism_registry,
                                          luaf_until, service_charge_pct, final_consumer_cap, trade_name,
                                          special_taxpayer, withholding_agent, card_payment_code)
  values (v_main, 'CI matriz S15', false, null, 0, 50, 'El Ojo CI', null, null, '19')
  on conflict (legal_entity_id) do update
    set tourism_registry = false, luaf_until = null, service_charge_pct = 0, final_consumer_cap = 50,
        head_office_address = 'CI matriz S15', trade_name = 'El Ojo CI', special_taxpayer = null,
        withholding_agent = null, card_payment_code = '19';
  v_issuer := jsonb_build_object('legal_entity_id', v_main, 'head_office_address', 'CI matriz S15',
                                 'final_consumer_cap', 50, 'service_charge_pct', 0, 'tourism_registry', false,
                                 'trade_name', 'El Ojo CI');
  perform pg_temp.weak(v_admin);
  if pg_temp.code(public.save_sri_issuer(v_issuer || '{"sender_email": "facturas@ci.test"}'::jsonb)) <> 'ok' then
    raise exception 'FALLA §3: guardar el emisor sin tocar el dinero pidió la reautenticación';
  end if;
  if pg_temp.code(public.save_sri_issuer(v_issuer || '{"final_consumer_cap": 40}'::jsonb)) <> 'reauth_required'
     or pg_temp.code(public.save_sri_issuer(v_issuer || '{"service_charge_pct": 10}'::jsonb)) <> 'reauth_required'
     or (select (final_consumer_cap, service_charge_pct) from public.sri_issuer_settings where legal_entity_id = v_main)
        is distinct from (50.00::numeric(12, 2), 0.00::numeric(5, 2)) then
    raise exception 'FALLA §3: el tope o el recargo cambiaron con la sesión débil';
  end if;
  perform pg_temp.strong(v_admin, v_session);
  v_r := public.save_sri_issuer(v_issuer || '{"service_charge_pct": 10, "reason": "Cobramos el 10 % de servicio"}'::jsonb);
  select * into v_audit from public.audit_log
   where id > v_before and action = 'sri.issuer_saved' and target_id = v_main::text order by id desc limit 1;
  if pg_temp.code(v_r) <> 'ok'
     or (select service_charge_pct from public.sri_issuer_settings where legal_entity_id = v_main) <> 10
     or (v_audit.detail->>'service_charge_pct_from')::numeric <> 0
     or (v_audit.detail->>'service_charge_pct_to')::numeric <> 10
     or v_audit.detail->>'reason' <> 'Cobramos el 10 % de servicio' then
    raise exception 'FALLA §3: con la reautenticación el recargo no cambió o la bitácora no lo dice: % / %', v_r, to_jsonb(v_audit);
  end if;
  raise notice 'OK §3: el tope de consumidor final y el recargo piden la reautenticación; lo demás del emisor, no';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Mover una sucursal a otra entidad legal
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
-- Para crear una entidad legal aparte (la prueba no toca la del negocio).
insert into public.module_switches (key, enabled) values ('module_sucursales', true)
on conflict (tenant_id, key) do update set enabled = true;
-- D116 (4-nov): con Facturación encendida, mover una sucursal abierta pide
-- además el emisor de la entidad de destino (verificar-sucursales-separadas.sql
-- §3). Este bloque prueba la reautenticación: Facturación, apagada como en una
-- base nueva.
update public.module_switches set enabled = false where key = 'module_facturacion';
do $$
declare
  v_admin   uuid := pg_temp.mk_user('admin');
  v_session uuid := pg_temp.owner_session(v_admin);
  v_branch  public.branches;
  v_other   uuid;
  v_base    jsonb;
  v_r       jsonb;
begin
  select * into v_branch from public.branches where tenant_id = public.current_tenant_id() and is_default;
  perform pg_temp.weak(v_admin);
  v_other := (public.save_legal_entity(jsonb_build_object('legal_name', 'CI S15 entidad', 'ruc', '9900000150001',
                'keeps_books', false, 'regime', 'rimpe_emprendedor'))->>'id')::uuid;
  if v_other is null then
    raise exception 'FALLA §4: no se creó la entidad de prueba';
  end if;
  v_base := jsonb_build_object('id', v_branch.id, 'name', v_branch.name, 'address', v_branch.address,
                               'city', v_branch.city, 'status', v_branch.status);
  if pg_temp.code(public.save_branch(v_base || jsonb_build_object('legal_entity_id', v_branch.legal_entity_id))) <> 'ok' then
    raise exception 'FALLA §4: guardar la sucursal sin moverla pidió la reautenticación';
  end if;
  if pg_temp.code(public.save_branch(v_base || jsonb_build_object('legal_entity_id', v_other,
       'reason', 'Pasa a la otra empresa'))) <> 'reauth_required'
     or (select legal_entity_id from public.branches where id = v_branch.id) <> v_branch.legal_entity_id then
    raise exception 'FALLA §4: la sucursal se movió con la sesión débil';
  end if;
  perform pg_temp.strong(v_admin, v_session);
  if pg_temp.code(public.save_branch(v_base || jsonb_build_object('legal_entity_id', v_other))) <> 'reauth_required' then
    raise exception 'FALLA §4: sin motivo no se pidió el cuadro';
  end if;
  v_r := public.save_branch(v_base || jsonb_build_object('legal_entity_id', v_other, 'reason', 'Pasa a la otra empresa'));
  if pg_temp.code(v_r) <> 'ok'
     or (select legal_entity_id from public.branches where id = v_branch.id) <> v_other
     or not exists (select 1 from public.audit_log where target_id = v_branch.id::text
                     and detail->>'legal_entity_to' = v_other::text
                     and detail->>'reason' = 'Pasa a la otra empresa') then
    raise exception 'FALLA §4: con la reautenticación la sucursal no se movió o la bitácora no lo dice: %', v_r;
  end if;
  raise notice 'OK §4: mover una sucursal de entidad legal pide la reautenticación y el motivo';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Quién
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_client uuid := pg_temp.mk_user('cliente');
begin
  perform pg_temp.weak(v_client);
  if pg_temp.code(public.set_app_setting('contact_retention_days', '400', 'motivo')) <> 'forbidden' then
    raise exception 'FALLA §5: un cliente cambió un plazo';
  end if;
  set local role authenticated;
  begin
    perform public.setting_needs_strong_auth('contact_retention_days', '1', '2');
    reset role;
    raise exception 'FALLA §5: authenticated llamó a la función interna';
  exception when insufficient_privilege then
    reset role;
  end;
  raise notice 'OK §5: un cliente no cambia nada y lo interno no sale por la API';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) D55: la configuración no se escribe por la API (F-333, F-335)
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin    uuid := pg_temp.mk_user('admin');
  v_session  uuid := pg_temp.owner_session(v_admin);
  v_client   uuid := pg_temp.mk_user('cliente');
  v_privacy  jsonb := pg_temp.val('privacy_version');
  v_stmt     text;
  v_denied   int := 0;
  v_settings int;
  v_accounts int;
  v_r        jsonb;
begin
  -- Una fila de cada una, para que el UPDATE y el DELETE tengan qué tocar.
  insert into public.app_settings (key, value) values ('abandoned_new_days', '3')
  on conflict (key) do update set value = excluded.value;
  -- D82 (docs/09): la base nueva de la CI ya trae una cuenta de prueba (la
  -- pone la CI antes de las suites); la fila de este bloque es la suya, así
  -- que la pisa, como hace verificar-tarjeta-en-linea.sql. La aserción no cambia.
  insert into public.payment_settings (id, bank, account_type, account_number, holder_name)
  values (1, 'PRUEBA Banco S15', 'Ahorros', '0000000123', 'PRUEBA Titular S15')
  on conflict (id) do update set bank = excluded.bank, account_type = excluded.account_type,
    account_number = excluded.account_number, holder_name = excluded.holder_name;
  -- El dueño con la reautenticación fuerte, como un PATCH, POST o DELETE de
  -- PostgREST: el privilegio de tabla lo niega antes que la policy.
  perform pg_temp.strong(v_admin, v_session);
  set local role authenticated;
  foreach v_stmt in array array[
    'insert into public.app_settings (key, value) values (''zzz_ci_prueba'', ''1'')',
    'update public.app_settings set value = ''5'' where key = ''abandoned_new_days''',
    'update public.app_settings set value = ''"PRUEBA texto"'' where key = ''admin_mfa_required''',
    'delete from public.app_settings where key = ''privacy_version''',
    'insert into public.payment_settings (id, bank, account_type, account_number, holder_name)
       values (1, ''PRUEBA'', ''Ahorros'', ''0000000001'', ''PRUEBA'') on conflict (id) do nothing',
    'update public.payment_settings set account_number = ''0000000999'' where id = 1',
    'delete from public.payment_settings where id = 1']
  loop
    begin
      execute v_stmt;
      raise exception 'FALLA §6: el dueño escribió la configuración por la API: %', v_stmt;
    exception when insufficient_privilege then
      v_denied := v_denied + 1;
    end;
  end loop;
  -- Lo que el panel sí hace: leer las dos y guardar por la RPC.
  select count(*) into v_settings from public.app_settings;
  select count(*) into v_accounts from public.payment_settings;
  v_r := public.set_app_setting('abandoned_new_days', '4');
  reset role;
  if v_denied <> 7 then
    raise exception 'FALLA §6: escrituras negadas % de 7', v_denied;
  end if;
  if v_settings < 1 or v_accounts <> 1 then
    raise exception 'FALLA §6: el dueño no lee la configuración (ajustes %, cuentas %)', v_settings, v_accounts;
  end if;
  if pg_temp.code(v_r) <> 'ok' or (pg_temp.val('abandoned_new_days') #>> '{}')::int <> 4
     or pg_temp.val('privacy_version') is distinct from v_privacy
     or (select account_number from public.payment_settings where id = 1) <> '0000000123' then
    raise exception 'FALLA §6: la RPC no guardó o algo cambió por la API: %', v_r;
  end if;
  -- Un cliente no ve ninguna de las dos.
  perform pg_temp.weak(v_client);
  set local role authenticated;
  select count(*) into v_settings from public.app_settings;
  select count(*) into v_accounts from public.payment_settings;
  reset role;
  if v_settings <> 0 or v_accounts <> 0 then
    raise exception 'FALLA §6: un cliente leyó la configuración (ajustes %, cuentas %)', v_settings, v_accounts;
  end if;
  raise notice 'OK §6: la configuración no se escribe por la API, tampoco el dueño con la reautenticación fuerte; él la lee y la cambia por la RPC; un cliente no la ve';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) D56: apagar la exigencia del código pide la reautenticación fuerte
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin   uuid := pg_temp.mk_user('admin');
  v_session uuid := pg_temp.owner_session(v_admin);
  v_before  bigint := (select coalesce(max(id), 0) from public.audit_log);
  v_r       jsonb;
  v_audit   public.audit_log%rowtype;
begin
  -- La exigencia del dueño encendida (como la deja el panel con su app).
  insert into public.app_settings (key, value) values ('admin_mfa_required', 'true')
  on conflict (key) do update set value = excluded.value;
  -- Sin el código (aal1) ya no es admin: is_admin() va primero.
  perform pg_temp.weak(v_admin);
  v_r := public.set_app_setting('admin_mfa_required', 'false', 'Perdí el celular');
  if pg_temp.code(v_r) <> 'forbidden' or pg_temp.val('admin_mfa_required') is distinct from 'true'::jsonb then
    raise exception 'FALLA §7: una sesión sin el código apagó la exigencia: %', v_r;
  end if;
  -- En aal2 pero sin reautenticación reciente (sin amr ni sesión): lo que
  -- deja una sesión robada.
  perform pg_temp.session(v_admin, 'aal2', null);
  v_r := public.set_app_setting('admin_mfa_required', 'false', 'Perdí el celular');
  if pg_temp.code(v_r) <> 'reauth_required' or pg_temp.val('admin_mfa_required') is distinct from 'true'::jsonb then
    raise exception 'FALLA §7: una sesión aal2 sin la reautenticación apagó la exigencia: %', v_r;
  end if;
  -- Guardar true otra vez no la pide.
  if pg_temp.code(public.set_app_setting('admin_mfa_required', 'true')) <> 'ok' then
    raise exception 'FALLA §7: guardar la exigencia encendida otra vez pidió la reautenticación';
  end if;
  -- La fuerte sin motivo: el panel tiene que abrir el cuadro.
  perform pg_temp.strong(v_admin, v_session);
  v_r := public.set_app_setting('admin_mfa_required', 'false');
  if pg_temp.code(v_r) <> 'reauth_required' or pg_temp.val('admin_mfa_required') is distinct from 'true'::jsonb then
    raise exception 'FALLA §7: sin motivo la exigencia se apagó, o no se pidió el cuadro: %', v_r;
  end if;
  v_r := public.set_app_setting('admin_mfa_required', 'false', '  Cambio de celular  ');
  select * into v_audit from public.audit_log
   where id > v_before and action = 'config.sensitive_setting_changed' and target_id = 'admin_mfa_required'
   order by id desc limit 1;
  if pg_temp.code(v_r) <> 'ok' or pg_temp.val('admin_mfa_required') is distinct from 'false'::jsonb
     or v_audit.detail->'from' is distinct from 'true'::jsonb
     or v_audit.detail->'to' is distinct from 'false'::jsonb
     or v_audit.detail->>'reason' is distinct from 'Cambio de celular' or v_audit.actor <> v_admin then
    raise exception 'FALLA §7: con la reautenticación no se apagó o la bitácora no tiene antes, después y motivo: % / %',
      v_r, to_jsonb(v_audit);
  end if;
  -- Encenderla no la pide (apagada, la sesión débil vuelve a ser admin).
  perform pg_temp.weak(v_admin);
  v_r := public.set_app_setting('admin_mfa_required', 'true');
  if pg_temp.code(v_r) <> 'ok' or pg_temp.val('admin_mfa_required') is distinct from 'true'::jsonb then
    raise exception 'FALLA §7: encender la exigencia pidió la reautenticación: %', v_r;
  end if;
  -- La del personal, igual (con la del dueño apagada: la débil es admin).
  update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
  insert into public.app_settings (key, value) values ('staff_mfa_required', 'true')
  on conflict (key) do update set value = excluded.value;
  v_r := public.set_app_setting('staff_mfa_required', 'false', 'Lo pidió el gerente');
  if pg_temp.code(v_r) <> 'reauth_required' or pg_temp.val('staff_mfa_required') is distinct from 'true'::jsonb then
    raise exception 'FALLA §7: la exigencia del personal se apagó con la sesión débil: %', v_r;
  end if;
  if pg_temp.code(public.set_app_setting('staff_mfa_required', 'true')) <> 'ok' then
    raise exception 'FALLA §7: guardar la del personal encendida otra vez pidió la reautenticación';
  end if;
  perform pg_temp.strong(v_admin, v_session);
  v_r := public.set_app_setting('staff_mfa_required', 'false', 'Lo pidió el gerente');
  if pg_temp.code(v_r) <> 'ok' or pg_temp.val('staff_mfa_required') is distinct from 'false'::jsonb
     or not exists (select 1 from public.audit_log
                     where id > v_before and action = 'config.sensitive_setting_changed'
                       and target_id = 'staff_mfa_required' and detail->>'reason' = 'Lo pidió el gerente') then
    raise exception 'FALLA §7: con la reautenticación la del personal no se apagó o no quedó en la bitácora: %', v_r;
  end if;
  perform pg_temp.weak(v_admin);
  v_r := public.set_app_setting('staff_mfa_required', 'true');
  if pg_temp.code(v_r) <> 'ok' or pg_temp.val('staff_mfa_required') is distinct from 'true'::jsonb then
    raise exception 'FALLA §7: encender la exigencia del personal pidió la reautenticación: %', v_r;
  end if;
  raise notice 'OK §7: apagar la exigencia del código (del dueño y del personal) pide la reautenticación y el motivo, con bitácora; encenderla, no';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 8) D56: cambiar la cuenta bancaria ya guardada pide la reautenticación
--    (y, desde D97, también guardar la primera)
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
-- Sin cuenta, para probar la primera (la prueba se deshace al final).
delete from public.payment_settings;
do $$
declare
  v_admin   uuid := pg_temp.mk_user('admin');
  v_session uuid := pg_temp.owner_session(v_admin);
  v_before  bigint := (select coalesce(max(id), 0) from public.audit_log);
  -- Las dos identificaciones inventadas, cada una en su línea (el escáner de
  -- secretos no acepta un número así junto al nombre del campo).
  c_id_a    constant text := '3000000020';
  c_id_b    constant text := '3000000038';
  v_account jsonb := jsonb_build_object('bank', 'PRUEBA Banco S15', 'account_type', 'Ahorros',
                       'account_number', '0000012345', 'holder_name', 'PRUEBA Titular S15',
                       'holder_id', c_id_a, 'email', 'pagos@ci.test', 'show_holder_id', false);
  v_change  jsonb;
  v_r       jsonb;
  v_audit   public.audit_log%rowtype;
  v_text    text;
  v_saved   text;
begin
  perform pg_temp.weak(v_admin);
  -- a) D97 (docs/09): la primera cuenta (sin fila) también pide la
  --    reautenticación fuerte y el motivo. Antes de D97 este paso afirmaba lo
  --    contrario (D56 la dejaba fuera hasta que el dueño decidiera: pregunta
  --    37 del PDF, «la primera también»).
  v_r := public.update_payment_settings(v_account || '{"reason": "Primera cuenta"}');
  if pg_temp.code(v_r) <> 'reauth_required' or exists (select 1 from public.payment_settings) then
    raise exception 'FALLA §8a: la primera cuenta no pidió la reautenticación (sesión débil): %', v_r;
  end if;
  -- La fuerte sin motivo: el panel abre el cuadro y no se guarda nada.
  perform pg_temp.strong(v_admin, v_session);
  v_r := public.update_payment_settings(v_account);
  if pg_temp.code(v_r) <> 'reauth_required' or exists (select 1 from public.payment_settings) then
    raise exception 'FALLA §8a: la primera cuenta sin motivo se guardó, o no se pidió el cuadro: %', v_r;
  end if;
  -- Con la reautenticación y el motivo se guarda, y la bitácora dice que es la
  -- primera: sin «antes», sin «otra cédula» y enmascarada.
  v_r := public.update_payment_settings(v_account || '{"reason": "  Primera cuenta  "}');
  select * into v_audit from public.audit_log
   where id > v_before and action = 'config.payment_account_changed' order by id desc limit 1;
  v_text := coalesce(v_audit.detail::text, '');
  if pg_temp.code(v_r) <> 'ok'
     or (select account_number from public.payment_settings where id = 1) is distinct from '0000012345'
     or v_audit.id is null or v_audit.actor is distinct from v_admin
     or v_audit.detail->>'reason' is distinct from 'Primera cuenta'
     or v_audit.detail->>'first' is distinct from 'true'
     or v_audit.detail->'from' is distinct from 'null'::jsonb
     or v_audit.detail->'to'->>'account_last4' is distinct from '2345'
     or v_audit.detail->'to'->>'bank' is distinct from 'PRUEBA Banco S15'
     or (v_audit.detail->>'holder_id_changed')::boolean is not false
     or position('0000012345' in v_text) > 0 or position(c_id_a in v_text) > 0 then
    raise exception 'FALLA §8a: la primera cuenta no se guardó o su bitácora no es la esperada: % / %',
      v_r, to_jsonb(v_audit);
  end if;
  perform pg_temp.weak(v_admin);
  -- b) El correo y «mostrar la cédula» no la piden; la misma cuenta con
  --    espacios que la base quita, tampoco.
  v_r := public.update_payment_settings(v_account || '{"email": "otro@ci.test", "show_holder_id": true}');
  if pg_temp.code(v_r) <> 'ok'
     or (select (email, show_holder_id) from public.payment_settings where id = 1)
        is distinct from ('otro@ci.test'::text, true) then
    raise exception 'FALLA §8b: el correo o «mostrar la cédula» pidieron la reautenticación: %', v_r;
  end if;
  v_r := public.update_payment_settings(v_account || '{"bank": "  PRUEBA Banco S15  ", "holder_name": " PRUEBA Titular S15 "}');
  if pg_temp.code(v_r) <> 'ok' then
    raise exception 'FALLA §8b: la misma cuenta, con espacios, pidió la reautenticación: %', v_r;
  end if;
  -- c) Con la sesión débil, cada dato de la cuenta la pide, también con
  --    motivo, y la fila no cambia.
  select bank || account_type || account_number || holder_name || coalesce(holder_id, '')
    into v_saved from public.payment_settings where id = 1;
  foreach v_change in array array[
    '{"account_number": "0000099999"}'::jsonb, '{"bank": "PRUEBA Otro banco"}'::jsonb,
    '{"account_type": "Corriente"}'::jsonb, '{"holder_name": "PRUEBA Otro titular"}'::jsonb,
    jsonb_build_object('holder_id', c_id_b), '{"holder_id": null}'::jsonb]
  loop
    v_r := public.update_payment_settings(v_account || v_change || '{"reason": "Cuenta nueva"}');
    select bank || account_type || account_number || holder_name || coalesce(holder_id, '')
      into v_text from public.payment_settings where id = 1;
    if pg_temp.code(v_r) <> 'reauth_required' or v_text is distinct from v_saved then
      raise exception 'FALLA §8c: % cambió la cuenta sin la reautenticación: %', v_change, v_r;
    end if;
  end loop;
  -- d) La fuerte sin motivo: el panel abre el cuadro; con uno corto, no se guarda.
  perform pg_temp.strong(v_admin, v_session);
  v_r := public.update_payment_settings(v_account || '{"account_number": "0000099999"}');
  if pg_temp.code(v_r) <> 'reauth_required' then
    raise exception 'FALLA §8d: sin motivo no se pidió el cuadro: %', v_r;
  end if;
  v_r := public.update_payment_settings(v_account || '{"account_number": "0000099999", "reason": "no"}');
  select bank || account_type || account_number || holder_name || coalesce(holder_id, '')
    into v_text from public.payment_settings where id = 1;
  if pg_temp.code(v_r) <> 'invalid_input' or v_text is distinct from v_saved then
    raise exception 'FALLA §8d: con un motivo corto la cuenta cambió: %', v_r;
  end if;
  -- e) Con la reautenticación y el motivo se guarda, y la bitácora dice qué
  --    cambió, enmascarado: sin el número entero ni la cédula.
  v_r := public.update_payment_settings(v_account || jsonb_build_object('account_number', '0000099999',
           'holder_id', c_id_b, 'reason', '  Cambiamos de banco  '));
  select * into v_audit from public.audit_log
   where id > v_before and action = 'config.payment_account_changed' order by id desc limit 1;
  v_text := coalesce(v_audit.detail::text, '');
  if pg_temp.code(v_r) <> 'ok'
     or (select (account_number, holder_id) from public.payment_settings where id = 1)
        is distinct from ('0000099999'::text, c_id_b)
     or v_audit.id is null or v_audit.actor is distinct from v_admin
     or v_audit.target_type is distinct from 'payment_settings'
     or v_audit.detail->>'reason' is distinct from 'Cambiamos de banco'
     or v_audit.detail->'from'->>'account_last4' is distinct from '2345'
     or v_audit.detail->'to'->>'account_last4' is distinct from '9999'
     or v_audit.detail->'from'->>'bank' is distinct from 'PRUEBA Banco S15'
     or v_audit.detail->'to'->>'holder_name' is distinct from 'PRUEBA Titular S15'
     or (v_audit.detail->>'holder_id_changed')::boolean is not true
     or position('0000012345' in v_text) > 0 or position('0000099999' in v_text) > 0
     or position(c_id_a in v_text) > 0 or position(c_id_b in v_text) > 0 then
    raise exception 'FALLA §8e: con la reautenticación no se guardó o la bitácora no es la esperada: % / %',
      v_r, to_jsonb(v_audit);
  end if;
  -- El disparador de siempre también la anota (config.payment_updated).
  if not exists (select 1 from public.audit_log where id > v_before and action = 'config.payment_updated') then
    raise exception 'FALLA §8e: el disparador dejó de anotar config.payment_updated';
  end if;
  raise notice 'OK §8: guardar la primera cuenta bancaria (D97) y cambiar la ya guardada piden la reautenticación y el motivo, con el antes y el después enmascarados; el correo y «mostrar la cédula», no';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 9) D79: apagar los límites de intentos del público pide la reautenticación
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
-- Los límites encendidos, como los deja la base (la prueba se deshace al final).
insert into public.app_settings (key, value) values ('rate_limits_disabled_until', 'null')
on conflict (key) do update set value = excluded.value;
do $$
declare
  v_admin   uuid := pg_temp.mk_user('admin');
  v_session uuid := pg_temp.owner_session(v_admin);
  v_before  bigint := (select coalesce(max(id), 0) from public.audit_log);
  v_until   jsonb := to_jsonb(now() + interval '15 minutes');
  v_r       jsonb;
  v_audit   public.audit_log%rowtype;
begin
  if not public.rate_limits_active() then
    raise exception 'FALLA §9: los límites no empiezan encendidos';
  end if;
  -- Sin la exigencia del código, la sesión débil (solo la contraseña) es admin.
  perform pg_temp.weak(v_admin);
  v_r := public.set_app_setting('rate_limits_disabled_until', v_until, 'Pruebas de carga');
  if pg_temp.code(v_r) <> 'reauth_required'
     or pg_temp.val('rate_limits_disabled_until') is distinct from 'null'::jsonb
     or not public.rate_limits_active() then
    raise exception 'FALLA §9: una sesión débil apagó los límites de intentos: %', v_r;
  end if;
  -- En aal2 pero sin reautenticación reciente (sin amr ni sesión): lo que
  -- deja una sesión robada.
  perform pg_temp.session(v_admin, 'aal2', null);
  v_r := public.set_app_setting('rate_limits_disabled_until', v_until, 'Pruebas de carga');
  if pg_temp.code(v_r) <> 'reauth_required'
     or pg_temp.val('rate_limits_disabled_until') is distinct from 'null'::jsonb then
    raise exception 'FALLA §9: una sesión aal2 sin la reautenticación apagó los límites: %', v_r;
  end if;
  -- La fuerte sin motivo: el panel tendría que abrir el cuadro.
  perform pg_temp.strong(v_admin, v_session);
  v_r := public.set_app_setting('rate_limits_disabled_until', v_until);
  if pg_temp.code(v_r) <> 'reauth_required'
     or pg_temp.val('rate_limits_disabled_until') is distinct from 'null'::jsonb then
    raise exception 'FALLA §9: sin motivo los límites se apagaron, o no se pidió el cuadro: %', v_r;
  end if;
  -- Con la reautenticación y el motivo se apagan, y queda en la bitácora.
  v_r := public.set_app_setting('rate_limits_disabled_until', v_until, '  Pruebas de carga  ');
  select * into v_audit from public.audit_log
   where id > v_before and action = 'config.sensitive_setting_changed'
     and target_id = 'rate_limits_disabled_until'
   order by id desc limit 1;
  if pg_temp.code(v_r) <> 'ok' or pg_temp.val('rate_limits_disabled_until') is distinct from v_until
     or public.rate_limits_active()
     or v_audit.detail->'from' is distinct from 'null'::jsonb
     or v_audit.detail->'to' is distinct from v_until
     or v_audit.detail->>'reason' is distinct from 'Pruebas de carga' or v_audit.actor <> v_admin then
    raise exception 'FALLA §9: con la reautenticación no se apagaron o la bitácora no tiene antes, después y motivo: % / %',
      v_r, to_jsonb(v_audit);
  end if;
  -- Volver a encenderlos no la pide, ni con la sesión débil.
  perform pg_temp.weak(v_admin);
  v_r := public.set_app_setting('rate_limits_disabled_until', null);
  if pg_temp.code(v_r) <> 'ok'
     or pg_temp.val('rate_limits_disabled_until') is distinct from 'null'::jsonb
     or not public.rate_limits_active() then
    raise exception 'FALLA §9: volver a encender los límites pidió la reautenticación: %', v_r;
  end if;
  -- Una fecha ya pasada también es ponerle una fecha: la regla no tiene excepciones.
  v_r := public.set_app_setting('rate_limits_disabled_until', to_jsonb(now() - interval '1 day'), 'Pruebas');
  if pg_temp.code(v_r) <> 'reauth_required'
     or pg_temp.val('rate_limits_disabled_until') is distinct from 'null'::jsonb then
    raise exception 'FALLA §9: una fecha ya pasada no pidió la reautenticación: %', v_r;
  end if;
  raise notice 'OK §9: apagar los límites de intentos del público pide la reautenticación y el motivo, con bitácora; volver a encenderlos, no';
end $$;
rollback;
