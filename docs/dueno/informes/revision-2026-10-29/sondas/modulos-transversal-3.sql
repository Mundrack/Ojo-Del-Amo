-- =====================================================================
-- Sonda modulos-transversal-3 · E5, grupo «Buenas prácticas, código muerto,
-- seguridad y cobertura» (plan maestro del 29-oct, §11 E9; regla S15 de
-- docs/00). Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que SIEMPRE se deshace). Datos: solo «PRUEBA …».
--
-- Pregunta: ¿la reautenticación fuerte (S15) y la validación de
-- Configuración (validate_app_setting) se pueden saltar escribiendo
-- app_settings directo por la API (PATCH /rest/v1/app_settings), como lo
-- permiten la policy app_settings_admin_all (ALL para el dueño) y el
-- permiso de tabla de authenticated (INSERT, UPDATE, DELETE)?
--
-- Actor: un dueño de prueba con la sesión en aal2 pero SIN reautenticación
-- reciente (sin session_id ni amr: recent_strong_auth() = false), que es
-- exactamente lo que S15 quiere frenar (una sesión robada o abierta).
--   1) por la RPC: set_app_setting cambia el plazo de contacto → debe pedir
--      la reautenticación;
--   2) directo: UPDATE del mismo plazo, uno fuera de rango, un tope de la IA
--      alto, una clave que validate_app_setting no conoce y un DELETE;
--   3) qué queda en la bitácora de cada camino y qué hace la conservación
--      con el plazo fuera de rango.
-- =====================================================================

create or replace function pg_temp.as_owner(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
end $$;

create or replace function pg_temp.direct(p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare n int; v_res text;
begin
  begin
    perform pg_temp.as_owner(p_uid);
    set local role authenticated;
    execute p_sql;
    get diagnostics n = row_count;
    reset role;
    v_res := case when n = 0 then '0 filas' else 'PASA: ' || n || ' fila(s)' end;
  exception when others then
    v_res := 'FRENADO: ' || left(sqlerrm, 100);
  end;
  reset role;
  return v_res;
end $$;

do $$
declare
  v_owner uuid := gen_random_uuid();
  v_rpc   jsonb;
  v_val   jsonb;
  v_ret   jsonb;
  v_logs_before int;
begin
  insert into auth.users (id, email) values (v_owner, 'prueba-transversal-duenio-' || v_owner || '@ci.test');
  update public.profiles set role = 'admin' where id = v_owner;

  raise notice 'Antes · contact_retention_days = % · ai_weekly_budget_usd = % · ai_weekly_cap() = %',
    (select value from public.app_settings where key = 'contact_retention_days'),
    (select value from public.app_settings where key = 'ai_weekly_budget_usd'),
    public.ai_weekly_cap();

  -- 1) Por la RPC (el camino del panel).
  perform pg_temp.as_owner(v_owner);
  set local role authenticated;
  raise notice '1 · is_admin() con esta sesión: %', public.is_admin();
  v_rpc := public.set_app_setting('contact_retention_days', '120'::jsonb, 'PRUEBA motivo de la sonda');
  reset role;
  -- recent_strong_auth es interna (sin EXECUTE para authenticated): se mira como postgres con los mismos claims.
  raise notice '1 · recent_strong_auth() con esos claims: %', public.recent_strong_auth();
  raise notice '1 · set_app_setting(contact_retention_days, 120) → ok=% error=%', v_rpc->>'ok', v_rpc->>'error';

  select count(*) into v_logs_before from public.audit_log where target_type = 'app_setting' or action like 'config.%';

  -- 2) Directo por la API (lo que haría un PATCH/POST/DELETE de PostgREST).
  raise notice '2a · UPDATE contact_retention_days = 120 directo → %',
    pg_temp.direct(v_owner, $q$update public.app_settings set value = '120'::jsonb where key = 'contact_retention_days'$q$);
  raise notice '     valor guardado ahora: %', (select value from public.app_settings where key = 'contact_retention_days');
  v_val := to_jsonb(public.validate_app_setting('contact_retention_days', '10'::jsonb));
  raise notice '2b · validate_app_setting(contact_retention_days, 10) diría: %', v_val;
  raise notice '2b · UPDATE contact_retention_days = 10 directo → %',
    pg_temp.direct(v_owner, $q$update public.app_settings set value = '10'::jsonb where key = 'contact_retention_days'$q$);
  raise notice '2c · UPDATE ai_weekly_budget_usd = 100 directo → % · ai_weekly_cap() queda en %',
    pg_temp.direct(v_owner, $q$update public.app_settings set value = '100'::jsonb where key = 'ai_weekly_budget_usd'$q$),
    public.ai_weekly_cap();
  raise notice '2d · INSERT de una clave que validate_app_setting no conoce → %',
    pg_temp.direct(v_owner, $q$insert into public.app_settings (key, value) values ('zz_prueba_sonda', '"PRUEBA"'::jsonb)$q$);
  raise notice '2e · DELETE de prep_percentile → %',
    pg_temp.direct(v_owner, $q$delete from public.app_settings where key = 'prep_percentile'$q$);

  -- 3) La bitácora y la conservación.
  raise notice '3 · filas nuevas de bitácora de ajustes por el camino directo: % · acciones: %',
    (select count(*) from public.audit_log where target_type = 'app_setting' or action like 'config.%') - v_logs_before,
    (select string_agg(distinct action, ', ') from public.audit_log
      where (target_type = 'app_setting' or action like 'config.%') and actor = v_owner);
  raise notice '3 · ¿alguna guarda el antes y el después? %',
    (select bool_or(detail <> '{}'::jsonb) from public.audit_log
      where (target_type = 'app_setting' or action like 'config.%') and actor = v_owner);
  v_ret := public.run_scheduled_retention('cron');
  raise notice '3 · la conservación mensual con el plazo en 10 días → ok=% error=% message=%',
    v_ret->>'ok', v_ret->>'error', v_ret->>'message';
end $$;
