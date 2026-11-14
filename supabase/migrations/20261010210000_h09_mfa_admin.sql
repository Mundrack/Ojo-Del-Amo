-- =====================================================================
-- H09 · MFA del admin (docs/21, bloque 3; P2; DR14 = sí)
--
-- El admin registra su app autenticadora (TOTP) desde Configuración →
-- Seguridad con la API de Supabase Auth (enroll / challenge / verify); eso
-- no toca este esquema. Lo que sí vive aquí es la exigencia: con el
-- interruptor `admin_mfa_required` encendido, is_admin() solo es verdadero
-- si la sesión llegó al nivel aal2 (contraseña + código). Como is_admin()
-- es la función central de permisos (policies y RPC), la base entera
-- rechaza a un admin que no puso el código, no solo el panel.
--
-- Nace APAGADO. Se enciende desde el panel cuando el dueño ya registró su
-- app. Recuperación (docs/08): apagarlo desde el SQL Editor con
--   update public.app_settings set value = 'false' where key = 'admin_mfa_required';
-- o borrar el factor perdido en Authentication → Users → el admin → MFA.
--
-- Expand e idempotente.
-- =====================================================================

insert into public.app_settings (key, value)
values ('admin_mfa_required', 'false'::jsonb)
on conflict (key) do nothing;

-- validate_app_setting · misma función de H07, con la clave nueva (booleano)
create or replace function public.validate_app_setting(p_key text, p_value jsonb)
returns text
language plpgsql stable
set search_path = public
as $$
declare v text := p_value #>> '{}';
begin
  if p_key = 'rate_limits_disabled_until' then
    if p_value is null or jsonb_typeof(p_value) = 'null' or public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'rate_limits_disabled_until debe ser una fecha y hora, o null.';
  elsif p_key = 'privacy_version' then
    if v ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'privacy_version debe ser una fecha AAAA-MM-DD.';
  elsif p_key in ('abandoned_new_days', 'abandoned_other_days') then
    if public.try_int(v) between 1 and 60 then return null; end if;
    return 'Los días para cancelar un pedido abandonado van de 1 a 60.';
  elsif p_key = 'contact_retention_days' then
    if public.try_int(v) between 30 and 3650 then return null; end if;
    return 'El plazo de contacto va de 30 a 3650 días.';
  elsif p_key = 'billing_retention_years' then
    if public.try_int(v) between 1 and 20 then return null; end if;
    return 'El plazo de facturación va de 1 a 20 años.';
  elsif p_key = 'admin_mfa_required' then
    if p_value is not null and jsonb_typeof(p_value) = 'boolean' then return null; end if;
    return 'admin_mfa_required debe ser true o false.';
  end if;
  return 'Clave de configuración desconocida.';
end $$;
revoke all on function public.validate_app_setting(text, jsonb) from public, anon, authenticated;

-- is_admin() · igual que antes, más la exigencia de aal2 detrás del interruptor.
-- SECURITY DEFINER: lee profiles y app_settings sin pasar por RLS (evita la
-- recursión, igual que en 20261007100200). `auth.jwt()->>'aal'` es 'aal1' con
-- solo contraseña y 'aal2' tras verificar el código.
create or replace function public.is_admin()
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin'
  )
  and (
    coalesce((select value = 'true'::jsonb from public.app_settings where key = 'admin_mfa_required'), false) = false
    or coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
  );
$$;
revoke all on function public.is_admin() from public;
grant execute on function public.is_admin() to anon, authenticated;
comment on function public.is_admin() is
  'Sesión de administrador. Con app_settings.admin_mfa_required = true exige además nivel aal2 (H09, DR14).';
