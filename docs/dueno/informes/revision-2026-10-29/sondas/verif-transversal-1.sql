-- =====================================================================
-- Sonda verif-transversal-1 · verificación adversaria del grupo
-- «Buenas prácticas, código muerto, seguridad y cobertura» (plan maestro
-- del 29-oct, §11 E9; regla S15 de docs/00). Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que SIEMPRE se deshace). Datos: solo «PRUEBA …».
--
-- Amplía la sonda modulos-transversal-3 (hallazgo transversal-1): ¿qué más
-- puede cambiar el dueño, o una sesión suya robada (aal2 pero SIN
-- reautenticación reciente), escribiendo app_settings y payment_settings
-- directo por la API (PATCH/POST/DELETE de PostgREST) y por las RPC que no
-- piden recent_strong_auth()?
--   1) admin_mfa_required y staff_mfa_required: por set_app_setting (la RPC)
--      y por UPDATE directo. Si pasan sin reautenticación, una sesión robada
--      apaga la exigencia de la app autenticadora (permisos → Alta).
--   2) DELETE directo de un ajuste: ¿deja alguna fila en la bitácora?
--      (el trigger trg_audit_app_setting es AFTER INSERT OR UPDATE).
--   3) payment_settings (la cuenta a la que transfieren los clientes):
--      INSERT directo y update_payment_settings, sin reautenticación.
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
  v_logs  int;
  v_logs2 int;
begin
  insert into auth.users (id, email) values (v_owner, 'prueba-verif-transversal-' || v_owner || '@ci.test');
  update public.profiles set role = 'admin' where id = v_owner;

  raise notice 'Antes · admin_mfa_required = % · staff_mfa_required = % · payment_settings filas = %',
    (select value from public.app_settings where key = 'admin_mfa_required'),
    (select value from public.app_settings where key = 'staff_mfa_required'),
    (select count(*) from public.payment_settings);

  perform pg_temp.as_owner(v_owner);
  raise notice '0 · recent_strong_auth() con esta sesión: %', public.recent_strong_auth();

  -- 1) La exigencia de MFA, por la RPC y directo.
  perform pg_temp.as_owner(v_owner);
  set local role authenticated;
  v_rpc := public.set_app_setting('admin_mfa_required', 'true'::jsonb, 'PRUEBA motivo de la sonda');
  reset role;
  raise notice '1a · set_app_setting(admin_mfa_required, true) sin reautenticación → ok=% error=%', v_rpc->>'ok', v_rpc->>'error';
  perform pg_temp.as_owner(v_owner);
  set local role authenticated;
  v_rpc := public.set_app_setting('admin_mfa_required', 'false'::jsonb, 'PRUEBA motivo de la sonda');
  reset role;
  raise notice '1b · set_app_setting(admin_mfa_required, false) sin reautenticación → ok=% error=%', v_rpc->>'ok', v_rpc->>'error';
  raise notice '1c · UPDATE directo admin_mfa_required = false → %',
    pg_temp.direct(v_owner, $q$update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required'$q$);
  raise notice '1d · UPDATE directo staff_mfa_required = false → %',
    pg_temp.direct(v_owner, $q$update public.app_settings set value = 'false'::jsonb where key = 'staff_mfa_required'$q$);
  raise notice '1e · UPDATE directo admin_mfa_required = "PRUEBA texto" (tipo inválido) → %',
    pg_temp.direct(v_owner, $q$update public.app_settings set value = '"PRUEBA texto"'::jsonb where key = 'admin_mfa_required'$q$);
  raise notice '     admin_mfa_required queda en: %', (select value from public.app_settings where key = 'admin_mfa_required');

  -- 2) DELETE directo: ¿deja rastro?
  select count(*) into v_logs from public.audit_log;
  raise notice '2 · DELETE directo de cash_alert_days → %',
    pg_temp.direct(v_owner, $q$delete from public.app_settings where key = 'cash_alert_days'$q$);
  select count(*) into v_logs2 from public.audit_log;
  raise notice '2 · filas nuevas en audit_log por el DELETE: % · ¿sigue cash_alert_days? %',
    v_logs2 - v_logs, (select count(*) from public.app_settings where key = 'cash_alert_days');

  -- 3) payment_settings: directo y por la RPC, sin reautenticación.
  raise notice '3a · INSERT directo en payment_settings (datos PRUEBA) → %',
    pg_temp.direct(v_owner, $q$insert into public.payment_settings (id, bank, account_type, account_number, holder_name, holder_id, email, show_holder_id)
      values (1, 'PRUEBA Banco', 'Ahorros', '123456789012', 'PRUEBA Titular', '9900000001', 'prueba@ci.test', false)
      on conflict (id) do update set account_number = excluded.account_number, holder_name = excluded.holder_name$q$);
  raise notice '     cuenta guardada ahora: %', (select account_number from public.payment_settings where id = 1);
  perform pg_temp.as_owner(v_owner);
  set local role authenticated;
  v_rpc := public.update_payment_settings(jsonb_build_object(
    'bank', 'PRUEBA Banco 2', 'account_type', 'Corriente', 'account_number', '999999999999',
    'holder_name', 'PRUEBA Titular 2', 'holder_id', '9900000001', 'email', 'prueba2@ci.test', 'show_holder_id', false));
  reset role;
  raise notice '3b · update_payment_settings(…) sin reautenticación → ok=% error=% · cuenta ahora: %',
    v_rpc->>'ok', v_rpc->>'error', (select account_number from public.payment_settings where id = 1);
  raise notice '3c · bitácora de payment_settings (acciones, con detalle): %',
    (select string_agg(action || ' detail=' || (detail <> '{}'::jsonb)::text, '; ') from public.audit_log
      where target_type in ('payment_settings', 'payment_setting') or action like '%payment%');
end $$;
