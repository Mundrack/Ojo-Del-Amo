-- =====================================================================
-- Las lecturas del dueño miran el negocio de la fila (B9.3, auditoría final
-- parte 1, F-127; migración 20261027140000) · pruebas como postgres (CI y
-- npm run ci:local). Cada bloque va en una transacción que se deshace.
--
-- 1) Ninguna policy de una tabla con tenant_id abre por is_admin() sin
--    mirar el negocio (la misma consulta de la auditoría: cero filas).
-- 2) Con un segundo negocio, el dueño del primero no ve por la API sus
--    avisos de las automatizaciones ni sus interruptores de módulos; los
--    suyos, sí (el control).
-- =====================================================================
\set ON_ERROR_STOP on

-- ---------------------------------------------------------------------
-- 1) Ninguna lectura del dueño sin el negocio
-- ---------------------------------------------------------------------
begin;
do $$
declare v_list text;
begin
  select string_agg(p.tablename || '.' || p.policyname, ', ' order by p.tablename, p.policyname) into v_list
    from pg_policies p
    join pg_class c on c.relname = p.tablename
    join pg_namespace n on n.oid = c.relnamespace and n.nspname = p.schemaname
   where p.schemaname = 'public'
     and exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'tenant_id' and not a.attisdropped)
     and (coalesce(p.qual, '') || coalesce(p.with_check, '')) ~ 'is_admin'
     and (coalesce(p.qual, '') || coalesce(p.with_check, '')) !~ '(tenant_id|current_tenant_id)';
  if v_list is not null then
    raise exception 'FALLA §1: abren por is_admin() sin mirar el negocio: %', v_list;
  end if;
  raise notice 'OK §1: ninguna policy de una tabla con tenant_id abre por is_admin() sin el negocio';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) El segundo negocio
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin  uuid := gen_random_uuid();
  v_other  uuid;
  -- Una clave de la lista (module_switches_key_check) que el negocio de la base ya tiene.
  v_key    text := 'module_caja';
  v_seen   text;
begin
  insert into auth.users (id, email) values (v_admin, 'f127-' || v_admin || '@ci.test');
  update public.profiles set role = 'admin' where id = v_admin;
  -- El otro negocio es más nuevo: current_tenant_id() sigue siendo el de la base.
  insert into public.tenants (slug, name)
  values ('ci-f127-' || substr(md5(random()::text), 1, 8), 'CI F-127 otro negocio') returning id into v_other;
  if public.current_tenant_id() = v_other then
    raise exception 'FALLA §2: la prueba necesita que el negocio de la base sea el más viejo';
  end if;
  insert into public.automation_notices (tenant_id, jobname, message)
  values (v_other, 'unpaid-expiry', 'CI F-127 aviso ajeno'),
         (public.current_tenant_id(), 'unpaid-expiry', 'CI F-127 aviso propio');
  insert into public.module_switches (tenant_id, key, enabled)
  values (v_other, v_key, true), (public.current_tenant_id(), v_key, false)
  on conflict (tenant_id, key) do nothing;

  perform set_config('request.jwt.claims',
    json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  v_seen := (select count(*) from public.automation_notices where message = 'CI F-127 aviso ajeno') || ' '
         || (select count(*) from public.automation_notices where message = 'CI F-127 aviso propio') || ' '
         || (select count(*) from public.module_switches where key = v_key and tenant_id = v_other) || ' '
         || (select count(*) from public.module_switches where key = v_key and tenant_id = public.current_tenant_id());
  execute 'reset role';
  if v_seen <> '0 1 0 1' then
    raise exception 'FALLA §2: el dueño debía ver solo lo de su negocio (ajeno, propio, interruptor ajeno, propio): %', v_seen;
  end if;
  raise notice 'OK §2: el dueño no ve los avisos ni los interruptores de otro negocio; los suyos, sí';
end $$;
rollback;
