-- =====================================================================
-- H06c (auditoría 2, parte B) · Minimización de los metadatos de Auth
--
-- Hallazgo de la prueba nueva §8b de scripts/verificar-esquema.mjs
-- (pruebas-8 de docs/26): después de registrarse, `raw_user_meta_data`
-- seguía llevando teléfono y cédula, aunque handle_new_user los borraba.
-- Causa: handle_new_user es AFTER INSERT y limpia con un UPDATE, pero
-- GoTrue vuelve a escribir los metadatos que tiene en memoria (los del
-- formulario) al confirmar el correo (`email_verified: true`) y los
-- restaura. Como ese UPDATE llega después del trigger, la limpieza se
-- perdía: el teléfono y la cédula viajaban en el token de sesión.
--
-- Arreglo: un trigger BEFORE INSERT OR UPDATE OF raw_user_meta_data en
-- auth.users que quita phone y cedula de lo que se va a escribir, cada vez.
-- En el INSERT deja los valores en una variable de la transacción para que
-- handle_new_user (AFTER INSERT, necesario por la FK de profiles) los copie
-- al perfil. Nunca lanza: si algo falla, devuelve la fila tal cual y el
-- registro no se bloquea.
--
-- Las funciones de trigger no se revocan: Postgres no permite llamarlas por
-- la API («trigger functions can only be called as triggers») y
-- supabase_auth_admin, que ejecuta el INSERT de GoTrue, necesita EXECUTE
-- (misma convención que handle_new_user y guard_profile).
--
-- Idempotente. El único dato que toca es la copia redundante de teléfono y
-- cédula en auth.users (el perfil ya los tiene), y lo hace en un bloque que
-- solo avisa si no puede.
-- =====================================================================

create or replace function public.strip_auth_user_metadata()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if new.raw_user_meta_data is not null
     and (new.raw_user_meta_data ? 'phone' or new.raw_user_meta_data ? 'cedula') then
    if tg_op = 'INSERT' then
      -- handle_new_user (AFTER INSERT) lee de aquí el teléfono y la cédula.
      perform set_config('ojo.signup_meta', new.raw_user_meta_data::text, true);
    end if;
    new.raw_user_meta_data := new.raw_user_meta_data - 'phone' - 'cedula';
  end if;
  return new;
exception when others then
  raise warning 'strip_auth_user_metadata no pudo limpiar %: % / %', new.id, sqlstate, sqlerrm;
  return new;
end $$;
comment on function public.strip_auth_user_metadata() is
  'Minimización (H06c): teléfono y cédula nunca se quedan en raw_user_meta_data; el perfil es su único sitio.';

drop trigger if exists on_auth_user_strip_metadata on auth.users;
create trigger on_auth_user_strip_metadata
  before insert or update of raw_user_meta_data on auth.users
  for each row execute function public.strip_auth_user_metadata();

-- handle_new_user: igual que en 20261009160000, pero lee teléfono y cédula
-- de la variable que dejó el trigger anterior (los metadatos ya llegan
-- limpios) y ya no hace el UPDATE de limpieza.
create or replace function public.handle_new_user()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_meta    jsonb;
  v_consent text;
begin
  begin
    v_meta := coalesce(nullif(current_setting('ojo.signup_meta', true), '')::jsonb, new.raw_user_meta_data);
  exception when others then
    v_meta := new.raw_user_meta_data;
  end;
  v_meta := coalesce(v_meta, '{}'::jsonb);
  v_consent := v_meta->>'consent_version';
  if v_consent !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
    v_consent := null;
  end if;
  -- Permiso temporal para que el guardián de perfiles deje pasar este insert.
  perform set_config('ojo.bypass_profile_guard', '1', true);
  begin
    insert into public.profiles (id, email, full_name, phone, cedula, role, consent_version, consent_at)
    values (
      new.id,
      new.email,
      left(coalesce(v_meta->>'full_name', ''), 120),
      left(v_meta->>'phone', 30),
      case when public.is_valid_cedula(v_meta->>'cedula') then v_meta->>'cedula' end,
      'cliente'::public.profile_role,
      v_consent,
      case when v_consent is not null then now() end
    );
  exception
    when unique_violation then null;
    when others then
      raise warning 'handle_new_user falló para %: % / %', new.id, sqlstate, sqlerrm;
  end;
  return new;
end $$;

-- Cuentas ya registradas: retirar la copia redundante si quedó (el perfil
-- ya tiene esos datos). Solo avisa si no puede.
do $$
begin
  update auth.users
     set raw_user_meta_data = raw_user_meta_data - 'phone' - 'cedula'
   where raw_user_meta_data ?| array['phone', 'cedula'];
exception when others then
  raise warning 'No se pudieron limpiar los metadatos de cuentas previas: % / %', sqlstate, sqlerrm;
end $$;
