-- Prueba del guardián de customer_consents (H16) como postgres, que se salta
-- los privilegios de la API: aun así, ninguna columna cambia salvo
-- withdrawn_at, una sola vez y con la marca de la RPC de retiro, y nada se
-- borra directo. También comprueba que ningún camino de marketing ni del
-- programa lee la cédula de facturación (H16, docs/21).
-- Corre en la CI contra el Supabase local:
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f scripts/sql/verificar-guardian-consentimientos.sql
-- Todo va en una transacción que se deshace al final: no deja filas.
begin;

do $$
declare
  v_profile uuid;
  v_id      bigint;
  v_ok      boolean;
begin
  select id into v_profile from public.profiles order by created_at limit 1;
  if v_profile is null then
    raise exception 'H16: no hay perfiles para probar el guardián';
  end if;
  insert into public.customer_consents (profile_id, purpose, text_version, channel)
  values (v_profile, 'contacto_promociones', '2026-10-11', 'web')
  on conflict do nothing
  returning id into v_id;
  if v_id is null then
    select id into v_id from public.customer_consents
     where profile_id = v_profile and purpose = 'contacto_promociones' and withdrawn_at is null;
  end if;

  v_ok := false;
  begin
    update public.customer_consents set text_version = '2000-01-01' where id = v_id;
  exception when others then v_ok := true;
  end;
  if not v_ok then raise exception 'H16: el guardián dejó cambiar text_version'; end if;

  v_ok := false;
  begin
    update public.customer_consents set withdrawn_at = now() where id = v_id;
  exception when others then v_ok := true;
  end;
  if not v_ok then raise exception 'H16: el guardián dejó retirar sin la RPC'; end if;

  v_ok := false;
  begin
    delete from public.customer_consents where id = v_id;
  exception when others then v_ok := true;
  end;
  if not v_ok then raise exception 'H16: el guardián dejó borrar directo'; end if;

  perform set_config('app.consent_withdraw', 'on', true);
  update public.customer_consents set withdrawn_at = now() where id = v_id;
  v_ok := false;
  begin
    update public.customer_consents set withdrawn_at = now() where id = v_id;
  exception when others then v_ok := true;
  end;
  perform set_config('app.consent_withdraw', 'off', true);
  if not v_ok then raise exception 'H16: el guardián dejó retirar dos veces'; end if;

  if exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and (p.proname like 'mkt\_%' or p.proname like '%loyalty%')
       and p.prosrc ~* 'billing'
  ) then
    raise exception 'H16: una función de marketing o del programa menciona billing_*';
  end if;
  if exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname like '%loyalty%'
       and p.prosrc ~* 'profiles'
  ) then
    raise exception 'H16: una función del programa cruza con profiles (cédula de la cuenta)';
  end if;
  raise notice 'H16: guardián de customer_consents y aislamiento de la cédula OK';
end $$;

rollback;
