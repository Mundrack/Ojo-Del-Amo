-- =====================================================================
-- F-164 · Los cambios críticos del emisor piden la reautenticación fuerte
-- y el motivo (S15; migración 20261027380000, docs/02) · pruebas como
-- postgres (CI). Cada bloque va en una transacción que se deshace.
--
-- Con una sesión del dueño sin reautenticar (aal2, sin la contraseña y el
-- código de los últimos 5 minutos):
-- 1) save_sri_issuer: cambiar contribuyente especial, agente de retención,
--    la matriz, el nombre comercial o el código de pago con tarjeta pide
--    reautenticarse; un correo, no.
-- 2) enable_sri_production con la lista completa pide reautenticarse.
-- 3) remove_signing_certificate pide reautenticarse.
-- 4) update_business_profile: cambiar el RUC o la razón social ya puestos
--    pide reautenticarse; un teléfono, no.
-- 5) Con la reautenticación y el motivo, cada uno pasa a su siguiente
--    control (y la bitácora del emisor guarda el antes y el después).
-- 6) Una firma borrada por cualquier camino no deja sus secretos en Vault.
--
-- Desde D77 y D78 (migración 20261029320000, 29-oct):
-- 7) F-314: el RUC del proveedor sale en cada factura: cambiarlo o borrarlo
--    pide reautenticarse y queda con el antes y el después; un JSON sin él
--    no lo toca.
-- 8) F-312: el remitente y la copia que el JSON no trae se conservan, vacíos
--    se borran, se validan como un correo simple (en minúsculas) y no piden
--    reautenticarse.
-- 9) F-311: los cuatro secuenciales de un punto de emisión (pruebas y
--    producción, factura y nota de crédito); lo que no viene no se toca; el
--    punto que ya emitió no cambia, y si uno no puede, no cambia ninguno;
--    la vista sri_emission_point_status dice cuál emitió.
-- 10) F-313: las tarifas por fecha llevan el par de la Tabla 17, el 8 % solo
--    para el catastro turístico, y no se cruzan; una general nueva sin fin
--    cierra la vigente el día anterior, y una con fin dentro de la vigente
--    no entra.
-- 11) D130: con una app autenticadora en la cuenta, fijar o cambiar el
--    código o un secuencial del punto de emisión pide la reautenticación
--    fuerte y un motivo (reauth_required sin ellos, y no cambia nada); sin
--    cambios no se pide; sin app autenticadora, como en §9.
-- =====================================================================
\set ON_ERROR_STOP on

-- Sesión del dueño sin reautenticar.
create or replace function pg_temp.as_weak(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
-- Sesión reautenticada: app autenticadora de más de 24 horas, la sesión con
-- ese factor y la contraseña y el código de ahora (como verificar-rrhh.sql).
create or replace function pg_temp.as_strong(p_uid uuid) returns void language plpgsql as $$
declare v_factor uuid := gen_random_uuid(); v_session uuid := gen_random_uuid();
begin
  insert into auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
  values (v_factor, p_uid, 'CI ' || v_factor, 'totp', 'verified', now() - interval '48 hours', now());
  insert into auth.sessions (id, user_id, created_at, updated_at, factor_id, aal)
  values (v_session, p_uid, now(), now(), v_factor, 'aal2');
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2',
    'session_id', v_session,
    'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', floor(extract(epoch from now()))),
                            json_build_object('method', 'password', 'timestamp', floor(extract(epoch from now())))))::text,
    true);
end $$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'f164-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.code(p jsonb) returns text language sql as $$
  select case when p->>'ok' = 'true' then 'ok' else coalesce(p->>'error', 'sin_error') end;
$$;
-- Lo que manda Configuración → Facturación, con un cambio encima.
create or replace function pg_temp.issuer(p_extra jsonb default '{}'::jsonb) returns jsonb language sql as $$
  select jsonb_build_object('head_office_address', 'Matriz de prueba', 'trade_name', 'Prueba',
           'special_taxpayer', null, 'withholding_agent', null, 'card_payment_code', '19',
           'service_charge_pct', 0, 'final_consumer_cap', 50, 'environment', 1,
           'sender_email', 'facturas@ci.test') || p_extra;
$$;
-- Lo que manda Configuración → Negocio, con un cambio encima.
create or replace function pg_temp.business(p_extra jsonb default '{}'::jsonb) returns jsonb language sql as $$
  select jsonb_build_object('trade_name', 'El Ojo del Amo', 'legal_name', 'RAZON DE PRUEBA',
           'ruc', '1790000000001', 'address_line1', 'Calle de prueba', 'city', 'Quito', 'country', 'Ecuador',
           'country_code', 'EC', 'phones', jsonb_build_array('0990000000')) || p_extra;
$$;

-- ---------------------------------------------------------------------
-- 1) a 5)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_check  jsonb := jsonb_build_object('accountant', true, 'issuer_authorized', true, 'web_point', true,
                      'signature', true, 'test_invoices', true, 'email', true, 'backup_plan', true,
                      'terms_v3', true, 'first_supervised', true);
  v        text;
begin
  -- Un emisor y un negocio ya puestos (como los dejó el dueño).
  delete from public.sri_issuer_settings where legal_entity_id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, trade_name, environment, sender_email)
  values (v_entity, 'Matriz de prueba', 'Prueba', 1, 'facturas@ci.test');
  insert into public.business_profile (trade_name, legal_name, ruc, address_line1, city, country, country_code, phones)
  values ('El Ojo del Amo', 'RAZON DE PRUEBA', '1790000000001', 'Calle de prueba', 'Quito', 'Ecuador', 'EC',
          array['0990000000'])
  on conflict (tenant_id) do update set legal_name = excluded.legal_name, ruc = excluded.ruc;

  perform pg_temp.as_weak(v_owner);
  v := pg_temp.code(public.save_sri_issuer(pg_temp.issuer('{"special_taxpayer": "123"}'))) || ' '
    || pg_temp.code(public.save_sri_issuer(pg_temp.issuer('{"withholding_agent": "1"}'))) || ' '
    || pg_temp.code(public.save_sri_issuer(pg_temp.issuer('{"head_office_address": "Otra matriz"}'))) || ' '
    || pg_temp.code(public.save_sri_issuer(pg_temp.issuer('{"trade_name": "Otro nombre"}'))) || ' '
    || pg_temp.code(public.save_sri_issuer(pg_temp.issuer('{"card_payment_code": "16"}'))) || ' '
    || pg_temp.code(public.save_sri_issuer(pg_temp.issuer('{"sender_email": "otro@ci.test"}')));
  if v <> 'reauth_required reauth_required reauth_required reauth_required reauth_required ok' then
    raise exception 'FALLA 1: lo que sale en la factura debía pedir reautenticarse (el correo no): %', v;
  end if;
  raise notice 'OK 1: lo que sale en cada factura pide reautenticarse; el correo, no';

  v := pg_temp.code(public.enable_sri_production(jsonb_build_object('checklist', v_check,
         'accountant_name', 'Contador de prueba', 'confirm', 'PRODUCCION')));
  if v <> 'reauth_required' then
    raise exception 'FALLA 2: pasar a producción debía pedir reautenticarse: %', v;
  end if;
  raise notice 'OK 2: pasar a producción pide reautenticarse';

  v := pg_temp.code(public.remove_signing_certificate(v_entity));
  if v <> 'reauth_required' then
    raise exception 'FALLA 3: quitar la firma debía pedir reautenticarse: %', v;
  end if;
  raise notice 'OK 3: quitar la firma pide reautenticarse';

  v := pg_temp.code(public.update_business_profile(pg_temp.business('{"ruc": "1790011674001"}'))) || ' '
    || pg_temp.code(public.update_business_profile(pg_temp.business('{"legal_name": "OTRA RAZON"}'))) || ' '
    || pg_temp.code(public.update_business_profile(pg_temp.business('{"phones": ["0991111111"]}')));
  if v <> 'reauth_required reauth_required ok' then
    raise exception 'FALLA 4: cambiar el RUC o la razón social debía pedir reautenticarse (un teléfono no): %', v;
  end if;
  raise notice 'OK 4: el RUC y la razón social piden reautenticarse; un teléfono, no';

  perform pg_temp.as_strong(v_owner);
  v := pg_temp.code(public.save_sri_issuer(pg_temp.issuer('{"special_taxpayer": "123", "reason": "Resolución del SRI"}'))) || ' '
    || pg_temp.code(public.enable_sri_production(jsonb_build_object('checklist', v_check,
         'accountant_name', 'Contador de prueba', 'confirm', 'PRODUCCION', 'reason', 'Aprobado por el contador'))) || ' '
    || pg_temp.code(public.remove_signing_certificate(v_entity, 'La firma venció')) || ' '
    || pg_temp.code(public.update_business_profile(pg_temp.business('{"ruc": "1790011674001", "reason": "Cambio de RUC"}')));
  if v <> 'ok not_configured not_found ok'
     or not exists (select 1 from public.audit_log where action = 'sri.issuer_saved'
                     and detail->>'special_taxpayer_to' = '123' and detail->>'reason' = 'Resolución del SRI') then
    raise exception 'FALLA 5: con la reautenticación y el motivo debían pasar a su siguiente control: %', v;
  end if;
  raise notice 'OK 5: reautenticado y con motivo, cada uno sigue (y la bitácora guarda el antes y el después)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) Una firma borrada por cualquier camino no deja sus secretos en Vault
--    (migración 20261027390000).
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_p12    uuid := vault.create_secret('cHJ1ZWJh', 'ci_f164_p12_' || gen_random_uuid(), 'prueba F-164');
  v_pass   uuid := vault.create_secret('clave', 'ci_f164_pass_' || gen_random_uuid(), 'prueba F-164');
begin
  delete from public.sri_signing_certificates where legal_entity_id = v_entity;
  insert into public.sri_signing_certificates (legal_entity_id, p12_secret_id, password_secret_id, fingerprint,
                                               expires_on, subject)
  values (v_entity, v_p12, v_pass, 'ci-f164', current_date + 30, 'PRUEBA F-164');
  delete from public.sri_signing_certificates where legal_entity_id = v_entity;
  if exists (select 1 from vault.secrets where id in (v_p12, v_pass)) then
    raise exception 'FALLA 6: la firma borrada dejó sus secretos en Vault';
  end if;
  raise notice 'OK 6: una firma borrada no deja sus secretos en Vault';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) F-314 (D77): el RUC del proveedor pide reautenticarse
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_before bigint := (select coalesce(max(id), 0) from public.audit_log);
  v_audit  public.audit_log%rowtype;
  v        text;
begin
  delete from public.sri_issuer_settings where legal_entity_id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, trade_name, environment, sender_email)
  values (v_entity, 'Matriz de prueba', 'Prueba', 1, 'facturas@ci.test');

  perform pg_temp.as_weak(v_owner);
  v := pg_temp.code(public.save_sri_issuer(pg_temp.issuer('{"provider_ruc": "1790000000001"}')));
  if v <> 'reauth_required'
     or (select provider_ruc from public.sri_issuer_settings where legal_entity_id = v_entity) is not null then
    raise exception 'FALLA 7a: poner el RUC del proveedor debía pedir reautenticarse: %', v;
  end if;
  perform pg_temp.as_strong(v_owner);
  v := pg_temp.code(public.save_sri_issuer(pg_temp.issuer('{"provider_ruc": "1790000000001", "reason": "Lo pidió el contador"}')));
  select * into v_audit from public.audit_log where id > v_before and action = 'sri.issuer_saved' order by id desc limit 1;
  if v <> 'ok'
     or (select provider_ruc from public.sri_issuer_settings where legal_entity_id = v_entity) is distinct from '1790000000001'
     or v_audit.detail->>'provider_ruc_to' is distinct from '1790000000001'
     or v_audit.detail->'provider_ruc_from' is distinct from 'null'::jsonb
     or v_audit.detail->>'reason' is distinct from 'Lo pidió el contador' then
    raise exception 'FALLA 7b: con la reautenticación el RUC del proveedor no quedó o la bitácora no tiene el antes y el después: % / %', v, v_audit.detail;
  end if;
  -- Un JSON sin la clave no lo toca ni pide nada; vacío lo borra, y eso también pide reautenticarse.
  perform pg_temp.as_weak(v_owner);
  v := pg_temp.code(public.save_sri_issuer(pg_temp.issuer())) || ' '
    || pg_temp.code(public.save_sri_issuer(pg_temp.issuer('{"provider_ruc": ""}')));
  if v <> 'ok reauth_required'
     or (select provider_ruc from public.sri_issuer_settings where legal_entity_id = v_entity) is distinct from '1790000000001' then
    raise exception 'FALLA 7c: sin la clave debía quedar igual, y borrarlo pedir reautenticarse: %', v;
  end if;
  raise notice 'OK 7: el RUC del proveedor pide reautenticarse y queda en la bitácora; sin la clave no se toca';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 8) F-312 (D77): el remitente y la copia no se borran solos
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v        text;
  v_mails  text;
begin
  delete from public.sri_issuer_settings where legal_entity_id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, trade_name, environment,
                                          sender_email, copy_email)
  values (v_entity, 'Matriz de prueba', 'Prueba', 1, 'f@ci.test', 'copia@ci.test');

  -- Lo que manda un JSON sin los dos correos (el formulario de antes): quedan.
  perform pg_temp.as_weak(v_owner);
  v := pg_temp.code(public.save_sri_issuer(pg_temp.issuer() - 'sender_email'));
  select coalesce(sender_email, '-') || ' ' || coalesce(copy_email, '-') into v_mails
    from public.sri_issuer_settings where legal_entity_id = v_entity;
  if v <> 'ok' or v_mails <> 'f@ci.test copia@ci.test' then
    raise exception 'FALLA 8a: guardar sin los correos los borró: % / %', v, v_mails;
  end if;
  -- Vacío borra el remitente; la copia sigue.
  v := pg_temp.code(public.save_sri_issuer(pg_temp.issuer('{"sender_email": ""}')));
  select coalesce(sender_email, '-') || ' ' || coalesce(copy_email, '-') into v_mails
    from public.sri_issuer_settings where legal_entity_id = v_entity;
  if v <> 'ok' or v_mails <> '- copia@ci.test' then
    raise exception 'FALLA 8b: el remitente vacío debía borrarse y la copia seguir: % / %', v, v_mails;
  end if;
  -- Lo que no es un correo simple no entra, y no cambia nada.
  v := pg_temp.code(public.save_sri_issuer(pg_temp.issuer('{"copy_email": "no es correo"}'))) || ' '
    || pg_temp.code(public.save_sri_issuer(pg_temp.issuer('{"copy_email": "<copia@ci.test>"}'))) || ' '
    || pg_temp.code(public.save_sri_issuer(pg_temp.issuer('{"copy_email": "a@ci.test,b@ci.test"}'))) || ' '
    || pg_temp.code(public.save_sri_issuer(pg_temp.issuer(jsonb_build_object('sender_email', repeat('a', 250) || '@ci.test'))));
  select coalesce(sender_email, '-') || ' ' || coalesce(copy_email, '-') into v_mails
    from public.sri_issuer_settings where legal_entity_id = v_entity;
  if v <> 'invalid_input invalid_input invalid_input invalid_input' or v_mails <> '- copia@ci.test' then
    raise exception 'FALLA 8c: un correo que no es simple entró o cambió algo: % / %', v, v_mails;
  end if;
  -- Se guarda en minúsculas y sin reautenticarse (no sale en la factura).
  v := pg_temp.code(public.save_sri_issuer(pg_temp.issuer('{"copy_email": " Copia@CI.test ", "sender_email": "Facturas@CI.test"}')));
  select coalesce(sender_email, '-') || ' ' || coalesce(copy_email, '-') into v_mails
    from public.sri_issuer_settings where legal_entity_id = v_entity;
  if v <> 'ok' or v_mails <> 'facturas@ci.test copia@ci.test' then
    raise exception 'FALLA 8d: los correos debían quedar en minúsculas sin pedir reautenticarse: % / %', v, v_mails;
  end if;
  raise notice 'OK 8: el remitente y la copia se conservan, se borran vacíos y se validan';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 9) F-311 (D77): los cuatro secuenciales de un punto de emisión
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner    uuid := pg_temp.mk_owner();
  v_branch   uuid := (select id from public.branches where is_default limit 1);
  v_entity   uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_register uuid;
  v_r        jsonb;
  v_seqs     text;
  v_emitted  text;
  v_audit    public.audit_log%rowtype;
  v_before   bigint := (select coalesce(max(id), 0) from public.audit_log);
  v          text;
begin
  insert into public.sri_establishments (branch_id, code, address)
  values (v_branch, '001', 'Prueba de la CI')
  on conflict (branch_id) do nothing;
  insert into public.cash_registers (branch_id, name, kind) values (v_branch, 'CI F-311', 'pos')
  returning id into v_register;

  perform pg_temp.as_weak(v_owner);
  v_r := public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '903',
           'next_sequential', 5, 'production_next_sequential', 1000, 'production_credit_next_sequential', 7));
  select string_agg(environment || '-' || doc_type || '=' || next_sequential, ' ' order by environment, doc_type),
         string_agg(emitted::text, ' ' order by environment, doc_type)
    into v_seqs, v_emitted
    from public.sri_emission_point_status where cash_register_id = v_register;
  if pg_temp.code(v_r) <> 'ok' or v_seqs <> '1-01=5 1-04=1 2-01=1000 2-04=7'
     or v_emitted <> 'false false false false' then
    raise exception 'FALLA 9a: los cuatro puntos no quedaron con sus secuenciales: % / % / %', v_r, v_seqs, v_emitted;
  end if;
  select * into v_audit from public.audit_log where id > v_before and action = 'sri.emission_point_saved'
     and target_id = v_register::text order by id desc limit 1;
  if v_audit.detail->'sequentials' is distinct from '{"1-01": 5, "2-01": 1000, "2-04": 7}'::jsonb
     or v_audit.detail->>'code' is distinct from '903' then
    raise exception 'FALLA 9b: la bitácora no tiene el código y los secuenciales que vinieron: %', v_audit.detail;
  end if;

  -- El punto de pruebas emite una factura: la vista lo dice solo de él.
  insert into public.electronic_invoices (legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id, buyer_name,
    subtotal, tax_total, total, payment_code, totals_by_rate)
  select v_entity, p.id, 1, '001', '903', 5, repeat('7', 49), current_date, '{}', '07',
         '9999999999999', 'CONSUMIDOR FINAL', 1, 0.15, 1.15, '01', '[]'
    from public.sri_emission_points p
   where p.cash_register_id = v_register and p.environment = 1 and p.doc_type = '01';
  select string_agg(emitted::text, ' ' order by environment, doc_type) into v_emitted
    from public.sri_emission_point_status where cash_register_id = v_register;
  if v_emitted <> 'true false false false' then
    raise exception 'FALLA 9c: la vista no dice qué punto emitió: %', v_emitted;
  end if;

  -- Sin next_sequential, el de pruebas no se toca y el de producción cambia
  -- (la v1 lo volvía a 1 y respondía «ya emitió»).
  v_r := public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '903',
           'production_next_sequential', 2000));
  select string_agg(environment || '-' || doc_type || '=' || next_sequential, ' ' order by environment, doc_type)
    into v_seqs from public.sri_emission_points where cash_register_id = v_register;
  if pg_temp.code(v_r) <> 'ok' or v_seqs <> '1-01=5 1-04=1 2-01=2000 2-04=7' then
    raise exception 'FALLA 9d: lo que no vino debía quedar y el de producción cambiar: % / %', v_r, v_seqs;
  end if;

  -- El que ya emitió no cambia su secuencial ni el código de la caja.
  v_r := public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '903',
           'next_sequential', 6));
  v := pg_temp.code(v_r) || ' '
    || pg_temp.code(public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '904')));
  if v <> 'invalid_state invalid_state' or v_r->>'message' not like '%ya emitió comprobantes (pruebas, factura)%' then
    raise exception 'FALLA 9e: el punto que ya emitió cambió su secuencial o su código: % / %', v, v_r;
  end if;

  -- El de producción emite: si uno no puede cambiar, no cambia ninguno
  -- (la nota de crédito de pruebas, que va antes en el bucle, tampoco).
  insert into public.electronic_invoices (legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id, buyer_name,
    subtotal, tax_total, total, payment_code, totals_by_rate, keep_until)
  select v_entity, p.id, 2, '001', '903', 2000, repeat('6', 49), current_date, '{}', '07',
         '9999999999999', 'CONSUMIDOR FINAL', 1, 0.15, 1.15, '01', '[]', current_date + interval '7 years'
    from public.sri_emission_points p
   where p.cash_register_id = v_register and p.environment = 2 and p.doc_type = '01';
  v_r := public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '903',
           'credit_next_sequential', 9, 'production_next_sequential', 2001));
  select string_agg(environment || '-' || doc_type || '=' || next_sequential, ' ' order by environment, doc_type)
    into v_seqs from public.sri_emission_points where cash_register_id = v_register;
  if pg_temp.code(v_r) <> 'invalid_state' or v_r->>'message' not like '%(producción, factura)%'
     or v_seqs <> '1-01=5 1-04=1 2-01=2000 2-04=7' then
    raise exception 'FALLA 9f: con un punto que no puede cambiar, otro cambió: % / %', v_r, v_seqs;
  end if;

  -- Lo que viene es un entero de 1 a 999 999 999.
  v := pg_temp.code(public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '903',
         'production_credit_next_sequential', 7.5))) || ' '
    || pg_temp.code(public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '903',
         'credit_next_sequential', 0))) || ' '
    || pg_temp.code(public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '903',
         'credit_next_sequential', 1000000000))) || ' '
    || pg_temp.code(public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '903',
         'credit_next_sequential', 'diez'))) || ' '
    || pg_temp.code(public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '903',
         'credit_next_sequential', '1e30')));
  if v <> 'invalid_input invalid_input invalid_input invalid_input invalid_input' then
    raise exception 'FALLA 9g: un secuencial que no es un entero de 1 a 999 999 999 entró: %', v;
  end if;
  -- Y lo que no emitió sí cambia (la nota de crédito de pruebas).
  v_r := public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '903',
           'credit_next_sequential', 9));
  if pg_temp.code(v_r) <> 'ok'
     or (select next_sequential from public.sri_emission_points
          where cash_register_id = v_register and environment = 1 and doc_type = '04') <> 9 then
    raise exception 'FALLA 9h: la nota de crédito de pruebas, que no emitió, no cambió: %', v_r;
  end if;
  raise notice 'OK 9: los cuatro secuenciales se fijan por ambiente y tipo; lo que no viene y lo que emitió no cambian';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 10) F-313 (D78): las tarifas por fecha, de la Tabla 17 y sin cruces
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_general uuid;
  v_before  bigint := (select coalesce(max(id), 0) from public.audit_log);
  v_r       jsonb;
  v_id      uuid;
  v_audit   public.audit_log%rowtype;
  v_rate    record;
  v         text;
begin
  -- Un punto de partida conocido: solo la general del 15 % desde el 1 de abril de 2024, sin fin.
  delete from public.tax_rate_periods where tenant_id = public.current_tenant_id();
  insert into public.tax_rate_periods (starts_on, ends_on, rate, sri_code, tourism_only, decree)
  values (date '2024-04-01', null, 15, '4', false, 'D.E. 198')
  returning id into v_general;

  perform pg_temp.as_strong(v_owner);
  -- El par porcentaje–código de la Tabla 17, y el 8 % solo para el catastro turístico.
  v := pg_temp.code(public.save_tax_rate_period(jsonb_build_object('starts_on', '2099-01-01', 'rate', 15,
         'sri_code', '2', 'tourism_only', false, 'reason', 'Prueba F-313'))) || ' '
    || pg_temp.code(public.save_tax_rate_period(jsonb_build_object('starts_on', '2099-01-01', 'ends_on', '2099-01-02',
         'rate', 8, 'sri_code', '8', 'tourism_only', false, 'reason', 'Prueba F-313'))) || ' '
    || pg_temp.code(public.save_tax_rate_period(jsonb_build_object('starts_on', '2099-01-01', 'ends_on', '2099-01-02',
         'rate', 15, 'sri_code', '4', 'tourism_only', true, 'reason', 'Prueba F-313'))) || ' '
    || pg_temp.code(public.save_tax_rate_period(jsonb_build_object('starts_on', '2099-01-01', 'rate', 0,
         'sri_code', '7', 'tourism_only', false, 'reason', 'Prueba F-313')));
  if v <> 'invalid_input invalid_input invalid_input invalid_input'
     or (select count(*) from public.tax_rate_periods where tenant_id = public.current_tenant_id()) <> 1 then
    raise exception 'FALLA 10a: entró una tarifa que no es de la Tabla 17 o un 8 %% fuera del catastro: %', v;
  end if;

  -- Dos decretos que se cruzan: el segundo no entra; uno que empieza al día siguiente, sí.
  v := pg_temp.code(public.save_tax_rate_period(jsonb_build_object('starts_on', '2099-02-10', 'ends_on', '2099-02-11',
         'rate', 8, 'sri_code', '8', 'tourism_only', true, 'reason', 'Decreto de prueba'))) || ' ';
  v_r := public.save_tax_rate_period(jsonb_build_object('starts_on', '2099-02-11', 'ends_on', '2099-02-12',
           'rate', 8, 'sri_code', '8', 'tourism_only', true, 'reason', 'Decreto de prueba'));
  v := v || pg_temp.code(v_r) || ' '
    || pg_temp.code(public.save_tax_rate_period(jsonb_build_object('starts_on', '2099-02-12', 'ends_on', '2099-02-13',
         'rate', 8, 'sri_code', '8', 'tourism_only', true, 'reason', 'Decreto de prueba')));
  if v <> 'ok invalid_input ok' or v_r->>'message' not like '%se cruza%' then
    raise exception 'FALLA 10b: dos decretos se cruzaron o uno seguido no entró: % / %', v, v_r;
  end if;

  -- Una general con fin dentro de la vigente no entra (cerrarla dejaría sin tarifa los días de después).
  v_r := public.save_tax_rate_period(jsonb_build_object('starts_on', '2099-03-01', 'ends_on', '2099-03-31',
           'rate', 12, 'sri_code', '2', 'tourism_only', false, 'reason', 'Tarifa temporal de prueba'));
  if pg_temp.code(v_r) <> 'invalid_input'
     or (select ends_on from public.tax_rate_periods where id = v_general) is not null then
    raise exception 'FALLA 10c: una general con fin dentro de la vigente entró o la cerró: %', v_r;
  end if;

  -- El cambio de la tarifa general: la nueva, sin fin, cierra la vigente el día anterior.
  v_r := public.save_tax_rate_period(jsonb_build_object('starts_on', '2099-06-01', 'rate', 15,
           'sri_code', '4', 'tourism_only', false, 'reason', 'Decreto de prueba de la tarifa general'));
  v_id := (v_r->>'id')::uuid;
  select * into v_audit from public.audit_log where id > v_before and action = 'sri.tax_period_saved'
     and target_id = v_id::text order by id desc limit 1;
  if pg_temp.code(v_r) <> 'ok'
     or (select ends_on from public.tax_rate_periods where id = v_general) is distinct from date '2099-05-31'
     or v_audit.detail->'closed_previous' is distinct from jsonb_build_array(v_general)
     or v_audit.detail->>'code' is distinct from '4' then
    raise exception 'FALLA 10d: la general nueva no cerró la vigente el día anterior o la bitácora no lo dice: % / %', v_r, v_audit.detail;
  end if;
  -- Ya cerrada, una general que cae en sus días se cruza; y la misma fecha de inicio también.
  v := pg_temp.code(public.save_tax_rate_period(jsonb_build_object('starts_on', '2099-03-01', 'ends_on', '2099-03-31',
         'rate', 12, 'sri_code', '2', 'tourism_only', false, 'reason', 'Tarifa temporal de prueba'))) || ' '
    || pg_temp.code(public.save_tax_rate_period(jsonb_build_object('starts_on', '2099-06-01', 'rate', 13,
         'sri_code', '10', 'tourism_only', false, 'reason', 'Otra tarifa general de prueba')));
  if v <> 'invalid_input invalid_input' then
    raise exception 'FALLA 10e: una general que se cruza con otra entró: %', v;
  end if;
  -- La factura toma la tarifa de su fecha.
  select * into v_rate from public.sri_tax_rate('general', date '2099-07-01', 'general', false);
  if v_rate.rate <> 15 or v_rate.code <> '4' then
    raise exception 'FALLA 10f: el 1 de julio de 2099 debía salir el 15 %% (código 4): %', v_rate;
  end if;
  select * into v_rate from public.sri_tax_rate('general', date '2099-02-11', 'general', true);
  if v_rate.rate <> 8 or v_rate.code <> '8' then
    raise exception 'FALLA 10g: con catastro, en el decreto debía salir el 8 %% (código 8): %', v_rate;
  end if;
  raise notice 'OK 10: las tarifas llevan el par de la Tabla 17 y no se cruzan; la general nueva cierra la vigente';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 11) D130: cambiar el número de factura pide la reautenticación fuerte
-- ---------------------------------------------------------------------
-- Con una app autenticadora en la cuenta, fijar o cambiar el código o un
-- secuencial pide recent_strong_auth y un motivo (reauth_required sin ellos,
-- y no cambia nada); si no cambia nada, no se pide; sin app autenticadora,
-- como antes (§9).
begin;
do $$
declare
  v_owner    uuid := pg_temp.mk_owner();
  v_branch   uuid := (select id from public.branches where is_default limit 1);
  v_register uuid;
  v_r        jsonb;
  v_seqs     text;
  v_before   bigint;
  v_audit    public.audit_log%rowtype;
  v_strong   text;
begin
  insert into public.sri_establishments (branch_id, code, address)
  values (v_branch, '001', 'Prueba de la CI')
  on conflict (branch_id) do nothing;
  insert into public.cash_registers (branch_id, name, kind) values (v_branch, 'CI D130', 'pos')
  returning id into v_register;

  -- El dueño con su app autenticadora: la primera vez, sin reautenticar, no.
  -- Una sola app y una sola sesión fuerte (dos apps con la misma fecha
  -- dejarían a recent_strong_auth eligiendo al azar la más antigua).
  perform pg_temp.as_strong(v_owner);
  v_strong := current_setting('request.jwt.claims', true);
  perform pg_temp.as_weak(v_owner);
  v_r := public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '905',
           'next_sequential', 731));
  if pg_temp.code(v_r) <> 'reauth_required'
     or exists (select 1 from public.sri_emission_points where cash_register_id = v_register) then
    raise exception 'FALLA 11a: fijar el secuencial sin reautenticar responde reauth_required y no guarda nada: %', v_r;
  end if;
  -- Reautenticado pero sin motivo, tampoco (el panel abre el cuadro).
  perform set_config('request.jwt.claims', v_strong, true);
  v_r := public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '905',
           'next_sequential', 731));
  if pg_temp.code(v_r) <> 'reauth_required' then
    raise exception 'FALLA 11b: sin motivo se pide el cuadro: %', v_r;
  end if;
  -- Con la reautenticación y el motivo, sí, y la bitácora lo guarda.
  v_before := (select coalesce(max(id), 0) from public.audit_log);
  v_r := public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '905',
           'next_sequential', 731, 'reason', 'Seguimos la numeración de las facturas a mano'));
  select string_agg(environment || '-' || doc_type || '=' || next_sequential, ' ' order by environment, doc_type)
    into v_seqs from public.sri_emission_points where cash_register_id = v_register;
  select * into v_audit from public.audit_log
   where id > v_before and action = 'sri.emission_point_saved' order by id desc limit 1;
  if pg_temp.code(v_r) <> 'ok' or v_seqs <> '1-01=731 1-04=1 2-01=1 2-04=1'
     or v_audit.detail->>'reason' <> 'Seguimos la numeración de las facturas a mano' then
    raise exception 'FALLA 11c: con la reautenticación y el motivo se guarda, con el motivo en la bitácora: % / % / %',
      v_r, v_seqs, v_audit.detail;
  end if;
  -- Lo mismo otra vez, sin reautenticar: no cambia nada, no se pide.
  perform pg_temp.as_weak(v_owner);
  v_r := public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '905',
           'next_sequential', 731));
  if pg_temp.code(v_r) <> 'ok' then
    raise exception 'FALLA 11d: guardar lo mismo no pide la reautenticación: %', v_r;
  end if;
  -- Otro secuencial o el código, sin reautenticar: reauth_required y queda como estaba.
  v_r := public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '905',
           'production_next_sequential', 5000));
  if pg_temp.code(v_r) <> 'reauth_required' then
    raise exception 'FALLA 11e: otro secuencial pide la reautenticación: %', v_r;
  end if;
  v_r := public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '906'));
  select string_agg(distinct code, ',') into v_seqs from public.sri_emission_points where cash_register_id = v_register;
  if pg_temp.code(v_r) <> 'reauth_required' or v_seqs <> '905' then
    raise exception 'FALLA 11f: el código pide la reautenticación y no cambia: % / %', v_r, v_seqs;
  end if;
  -- Un motivo de 2 letras no vale.
  perform set_config('request.jwt.claims', v_strong, true);
  v_r := public.save_sri_emission_point(jsonb_build_object('cash_register_id', v_register, 'code', '906', 'reason', 'no'));
  if pg_temp.code(v_r) <> 'invalid_input' then
    raise exception 'FALLA 11g: el motivo va de 3 a 300 caracteres: %', v_r;
  end if;
  raise notice 'OK 11: con app autenticadora, cambiar el número de factura pide la reautenticación y el motivo; sin cambios, no';
end $$;
rollback;
