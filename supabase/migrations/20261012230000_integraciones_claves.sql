-- =====================================================================
-- Configuración → Integraciones (pedido del dueño, 2026-10-12): las
-- claves de servicios externos las pone el dueño en el panel, no un
-- archivo del servidor, y la conexión se prueba al guardarlas.
--
--   · anthropic: la clave de la IA (docs/16). La usarán las Edge
--     Functions del trabajo semanal (H23b) y de la traducción;
--   · email: el correo de salida (DR25), de una de dos formas:
--       - smtp: el correo propio del dueño (por ejemplo Gmail con una
--         contraseña de aplicación), por el puerto 465;
--       - resend: un dominio propio verificado en Resend.
--     sri-invoices lo usa para mandar la factura con su XML y su RIDE.
--
-- Igual que la firma .p12 (H25): la Edge Function `integrations` recibe
-- la clave, prueba la conexión y la guarda en Vault con
-- store_integration_secret (solo service_role). La clave nunca vuelve al
-- navegador: el panel ve el proveedor, sus datos no secretos, los últimos
-- 4 caracteres y el resultado de la prueba (regla S14).
-- Idempotente y no destructiva.
-- =====================================================================

create table if not exists public.integration_secrets (
  tenant_id  uuid not null default public.current_tenant_id()
             references public.tenants(id) on delete cascade,
  provider   text not null check (provider in ('anthropic', 'email')),
  secret_id  uuid not null,
  last4      text not null check (char_length(last4) = 4),
  -- Lo que no es secreto: para el correo, el modo, el remitente y el servidor.
  config     jsonb not null default '{}'::jsonb,
  check_ok   boolean,
  check_note text check (check_note is null or char_length(check_note) <= 300),
  checked_at timestamptz,
  set_at     timestamptz not null default now(),
  set_by     uuid,
  primary key (tenant_id, provider)
);

alter table public.integration_secrets enable row level security;
revoke all on public.integration_secrets from anon;
revoke insert, update, delete, truncate on public.integration_secrets from authenticated;
drop policy if exists integration_secrets_admin_select on public.integration_secrets;
create policy integration_secrets_admin_select on public.integration_secrets
  for select to authenticated using ((select public.is_admin()));

-- ---------------------------------------------------------------------
-- Valida una clave y sus datos; devuelve el error o null (interna). La
-- Edge Function valida lo mismo antes de probar la conexión.
-- ---------------------------------------------------------------------
create or replace function public.integration_input_error(p_provider text, p_value text, p_config jsonb)
returns text
language plpgsql immutable
set search_path = ''
as $$
declare
  v_mode   text := coalesce(p_config->>'mode', '');
  v_sender text := coalesce(p_config->>'sender', '');
  v_host   text := coalesce(p_config->>'host', '');
  v_port   text := coalesce(p_config->>'port', '');
begin
  if p_provider = 'anthropic' then
    if coalesce(p_value, '') !~ '^sk-ant-[A-Za-z0-9_-]{20,250}$' then
      return 'La clave de la IA empieza con «sk-ant-»: cópiala completa desde la consola de Anthropic.';
    end if;
    return null;
  end if;
  if p_provider <> 'email' then
    return 'Integración no válida.';
  end if;
  if v_sender !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' or char_length(v_sender) > 254 then
    return 'Escribe el correo desde el que salen los mensajes.';
  end if;
  if v_mode = 'resend' then
    if coalesce(p_value, '') !~ '^re_[A-Za-z0-9_-]{10,250}$' then
      return 'La clave de Resend empieza con «re_»: cópiala completa desde su panel.';
    end if;
    return null;
  end if;
  if v_mode = 'smtp' then
    if v_host !~ '^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$' or v_port !~ '^[0-9]{1,5}$'
       or v_port::int not between 1 and 65535 then
      return 'Revisa el servidor y el puerto del correo (Gmail: smtp.gmail.com, 465).';
    end if;
    if coalesce(p_value, '') !~ '^[^[:space:]]{8,128}$' then
      return 'Pega la contraseña de aplicación completa (Gmail da 16 letras).';
    end if;
    return null;
  end if;
  return 'Elige cómo sale el correo: tu correo (SMTP) o un dominio propio (Resend).';
end $$;
revoke all on function public.integration_input_error(text, text, jsonb) from public, anon, authenticated;

-- Guarda (o reemplaza) una clave con su prueba de conexión. Solo la llama
-- la Edge Function `integrations` (service_role) después de probarla.
create or replace function public.store_integration_secret(
  p_provider text, p_value text, p_config jsonb, p_check jsonb, p_actor uuid
)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_error  text := public.integration_input_error(p_provider, p_value, coalesce(p_config, '{}'::jsonb));
  v_old    public.integration_secrets%rowtype;
  v_id     uuid;
  v_config jsonb;
begin
  if v_error is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_error);
  end if;
  -- Solo los datos conocidos, sin espacios de más.
  v_config := case when p_provider = 'email' then jsonb_strip_nulls(jsonb_build_object(
      'mode', p_config->>'mode', 'sender', lower(btrim(p_config->>'sender')),
      'host', case when p_config->>'mode' = 'smtp' then lower(btrim(p_config->>'host')) end,
      'port', case when p_config->>'mode' = 'smtp' then (p_config->>'port')::int end))
    else '{}'::jsonb end;
  select * into v_old from public.integration_secrets
   where tenant_id = public.current_tenant_id() and provider = p_provider;
  v_id := vault.create_secret(p_value, 'integration_' || p_provider || '_' || gen_random_uuid(),
                              'Clave de ' || p_provider || ' (Configuración → Integraciones)');
  insert into public.integration_secrets (provider, secret_id, last4, config, check_ok, check_note, checked_at, set_by)
  values (p_provider, v_id, right(p_value, 4), v_config, (p_check->>'ok')::boolean,
          left(p_check->>'note', 300), now(), p_actor)
  on conflict (tenant_id, provider) do update set
    secret_id = excluded.secret_id, last4 = excluded.last4, config = excluded.config,
    check_ok = excluded.check_ok, check_note = excluded.check_note, checked_at = excluded.checked_at,
    set_at = now(), set_by = excluded.set_by;
  -- Reemplazar borra el secreto anterior en la misma transacción.
  if v_old.secret_id is not null then
    delete from vault.secrets where id = v_old.secret_id;
  end if;
  insert into public.audit_log (actor, action, target_type, target_id, detail)
  values (p_actor, 'integration.secret_set', 'integration', p_provider,
          jsonb_build_object('mode', v_config->>'mode', 'connected', (p_check->>'ok')::boolean));
  return jsonb_build_object('ok', true, 'last4', right(p_value, 4));
end $$;
revoke all on function public.store_integration_secret(text, text, jsonb, jsonb, uuid) from public, anon, authenticated;
grant execute on function public.store_integration_secret(text, text, jsonb, jsonb, uuid) to service_role;

-- Para las Edge Functions (solo service_role): la clave y sus datos.
create or replace function public.integration_for(p_provider text)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object(
    'value', (select decrypted_secret from vault.decrypted_secrets where id = s.secret_id),
    'config', s.config)
    from public.integration_secrets s
   where s.tenant_id = public.current_tenant_id() and s.provider = p_provider;
$$;
revoke all on function public.integration_for(text) from public, anon, authenticated;
grant execute on function public.integration_for(text) to service_role;

-- El resultado de «Probar conexión» (solo service_role).
create or replace function public.record_integration_check(p_provider text, p_check jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
begin
  update public.integration_secrets
     set check_ok = (p_check->>'ok')::boolean, check_note = left(p_check->>'note', 300), checked_at = now()
   where tenant_id = public.current_tenant_id() and provider = p_provider;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa clave no está cargada.');
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.record_integration_check(text, jsonb) from public, anon, authenticated;
grant execute on function public.record_integration_check(text, jsonb) to service_role;

-- Quitar una clave (el dueño): borra el secreto y la fila.
create or replace function public.remove_integration_secret(p_provider text)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_old public.integration_secrets%rowtype;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño configura las integraciones.');
  end if;
  delete from public.integration_secrets
   where tenant_id = public.current_tenant_id() and provider = p_provider
  returning * into v_old;
  if v_old.secret_id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa clave no está cargada.');
  end if;
  delete from vault.secrets where id = v_old.secret_id;
  perform public.log_audit('integration.secret_removed', 'integration', p_provider, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.remove_integration_secret(text) from public, anon;
grant execute on function public.remove_integration_secret(text) to authenticated;
