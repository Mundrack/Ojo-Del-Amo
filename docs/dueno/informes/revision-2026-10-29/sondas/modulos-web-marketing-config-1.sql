-- =====================================================================
-- Sonda modulos-web-marketing-config-1 · E5, Configuración y Automatizaciones
-- (plan maestro del 29-oct, §7.8). Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- que abre una transacción y SIEMPRE la deshace. Datos: solo cuentas
-- «prueba-config-…@ci.test» y la clave «zzz_prueba_clave», creadas aquí.
--
-- Qué mide, como lo haría la API (rol authenticated con request.jwt.claims):
--   A) set_app_setting de un plazo de conservación sin reautenticación
--      fuerte (S15): debe pedir la reautenticación.
--   B) el mismo cambio por escritura directa a app_settings (un PATCH de
--      PostgREST con la sesión del dueño): ¿pasa? ¿con un valor fuera del
--      rango de validate_app_setting? ¿una clave inventada? ¿un DELETE de
--      privacy_version y de admin_mfa_required? ¿qué deja la bitácora?
--   C) list_automations como dueño (cuántas, si todas existen) y
--      set_automation sin reautenticación y como personal.
-- =====================================================================

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
create or replace function pg_temp.mk_user(p_tag text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'prueba-config-' || p_tag || '-' || v_id || '@ci.test');
  return v_id;
end $$;

create temp table sonda_ids (k text primary key, id uuid);
grant all on sonda_ids to authenticated;
insert into sonda_ids values ('owner', pg_temp.mk_user('duenio')), ('staff', pg_temp.mk_user('personal'));
update public.profiles set role = 'admin' where id = (select id from sonda_ids where k = 'owner');
update public.profiles set role = 'personal' where id = (select id from sonda_ids where k = 'staff');
insert into public.staff_members (user_id, full_name, email, status, must_change_password)
select id, 'PRUEBA personal config', 'prueba-config-staff-' || id || '@ci.test', 'active', false
  from sonda_ids where k = 'staff';

select 'antes' as paso, key, value from public.app_settings
 where key in ('contact_retention_days', 'privacy_version', 'admin_mfa_required') order by key;
select 'bitacora antes' as paso, count(*) from public.audit_log where target_type = 'app_setting';

-- ---------- A) set_app_setting sin reautenticación fuerte ----------
select pg_temp.as_user((select id from sonda_ids where k = 'owner'));
set local role authenticated;
select 'A set_app_setting contacto 31' as paso,
       public.set_app_setting('contact_retention_days', '31'::jsonb, 'PRUEBA sonda') as r;
select 'A set_app_setting contacto 5 (fuera de rango)' as paso,
       public.set_app_setting('contact_retention_days', '5'::jsonb, 'PRUEBA sonda') as r;

-- ---------- B) escritura directa (lo que haría un PATCH/POST/DELETE) ----------
with u as (
  update public.app_settings set value = '5'::jsonb, updated_at = now()
   where key = 'contact_retention_days' returning key, value)
select 'B UPDATE directo contacto = 5' as paso, (select count(*) from u) as filas,
       (select value from u) as valor;
with i as (
  insert into public.app_settings (key, value) values ('zzz_prueba_clave', '"PRUEBA"'::jsonb)
  returning key)
select 'B INSERT directo clave inventada' as paso, (select count(*) from i) as filas;
with d as (
  delete from public.app_settings where key in ('privacy_version', 'admin_mfa_required')
  returning key)
select 'B DELETE directo privacy_version y admin_mfa_required' as paso,
       (select count(*) from d) as filas, (select string_agg(key, ',' order by key) from d) as claves;
reset role;

select 'despues' as paso, key, value from public.app_settings
 where key in ('contact_retention_days', 'privacy_version', 'admin_mfa_required', 'zzz_prueba_clave')
 order by key;
select 'bitacora despues' as paso, action, target_id, detail
  from public.audit_log
 where target_type = 'app_setting'
   and actor = (select id from sonda_ids where k = 'owner')
 order by created_at, id;
-- Lo que la base haría con el próximo pedido de la web: sin privacy_version,
-- la comparación de create_order (v_policy ~ '^[0-9]{4}-…' ) no corre.
select 'B privacy_version tras el DELETE' as paso,
       (select value #>> '{}' from public.app_settings where key = 'privacy_version') as v_policy,
       coalesce((select value #>> '{}' from public.app_settings where key = 'privacy_version'), '')
         ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' as compara_version;

-- ---------- C) Automatizaciones ----------
select pg_temp.as_user((select id from sonda_ids where k = 'owner'));
set local role authenticated;
select 'C list_automations' as paso,
       (r->>'ok') as ok,
       jsonb_array_length(r->'data') as tareas,
       (select count(*) from jsonb_array_elements(r->'data') e where (e->>'exists')::boolean) as existen,
       (select count(*) from jsonb_array_elements(r->'data') e where e->'last_run' is not null
          and jsonb_typeof(e->'last_run') = 'object') as con_corrida,
       (select string_agg(e->>'jobname', ',' order by e->>'jobname')
          from jsonb_array_elements(r->'data') e where not (e->>'active')::boolean) as pausadas
  from (select public.list_automations() as r) x;
select 'C set_automation sin reautenticacion' as paso,
       public.set_automation('{"jobname":"zone-stats-daily","action":"pause","reason":"PRUEBA sonda"}'::jsonb) as r;
reset role;
select pg_temp.as_user((select id from sonda_ids where k = 'staff'));
set local role authenticated;
select 'C set_automation como personal' as paso,
       public.set_automation('{"jobname":"zone-stats-daily","action":"pause","reason":"PRUEBA sonda"}'::jsonb) as r;
select 'C list_automations como personal' as paso, public.list_automations()->>'error' as error;
reset role;
