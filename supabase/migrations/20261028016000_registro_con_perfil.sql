-- =====================================================================
-- F-238 · La cuenta sin perfil y su reparación (ARQ-15 de docs/11)
--
-- handle_new_user (AFTER INSERT en auth.users) atrapa cualquier error con
-- un WARNING y sigue: el registro nunca falla (docs/06), pero la cuenta
-- podía nacer sin su fila en public.profiles. Falla cerrado (sin perfil no
-- hay rol ni panel), pero «Mi cuenta» no aparecía, un alta del personal
-- respondía bien sin pasar la cuenta a `personal` y la reparación que
-- docs/06 llama «reparable» nunca se construyó.
--
-- 1) handle_new_user v5: el perfil se crea con «on conflict (id) do
--    nothing» y se va «when unique_violation then null»: solo «el perfil ya
--    existe» pasa en silencio; cualquier otro error (también un correo
--    repetido) deja su WARNING. El registro sigue sin fallar.
-- 2) staff_account_complete v2: si la cuenta nueva no tiene perfil, lanza.
--    La llamada se deshace entera (la ficha sigue pendiente) y la Edge
--    Function staff-accounts, que ya lo hacía ante cualquier error, intenta
--    borrar la cuenta de Auth y borra la ficha pendiente con abort. Hoy no
--    revisa si el borrado de Auth salió bien (pendiente en la Edge Function).
-- 3) ensure_my_profile() (nueva, solo authenticated): crea el perfil que le
--    falta a la propia cuenta, como cliente y con el correo de Auth; si ya
--    existe no cambia nada. La llama /mis-pedidos cuando no lo encuentra.
--    No todo se repara: un correo que ya está en otro perfil
--    (profiles_email_key) o de más de 254 caracteres (profiles_email_len)
--    choca igual que en el registro; responde internal_error, deja su
--    WARNING y la cuenta sigue sin perfil hasta que alguien lo revise.
-- 4) Nadie crea perfiles por la API: sin la policy profiles_insert_own y
--    sin el privilegio INSERT para anon y authenticated. Los crean solo
--    handle_new_user y ensure_my_profile, siempre con el correo de Auth.
--
-- Idempotente (create or replace, drop … if exists, revoke) y no
-- destructiva: no cambia firmas, columnas ni datos. Prueba:
-- scripts/sql/verificar-registro-con-perfil.sql.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) handle_new_user v5 · solo «el perfil ya existe» pasa en silencio
-- ---------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_meta    jsonb;
  v_consent text;
  v_version text;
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
    )
    -- F-238: solo «el perfil ya existe» pasa en silencio; cualquier otro
    -- error deja su WARNING. ensure_my_profile lo repara después, salvo un
    -- correo que ya está en otro perfil o que no cabe: ese choca igual.
    on conflict (id) do nothing;
  exception
    when others then
      raise warning 'handle_new_user falló para %: % / %', new.id, sqlstate, sqlerrm;
  end;
  -- H16: casillas opcionales del registro (sin marcar por defecto). Solo con
  -- module_clientes encendido y solo si el perfil existe; un fallo aquí no
  -- impide crear la cuenta.
  begin
    if public.is_module_enabled('module_clientes')
       and exists (select 1 from public.profiles where id = new.id) then
      select value #>> '{}' into v_version from public.app_settings where key = 'loyalty_consent_version';
      if v_meta->>'loyalty_optin' = 'true' then
        insert into public.customer_consents (profile_id, purpose, text_version, channel, recorded_by)
        values (new.id, 'cliente_frecuente', v_version, 'web', new.id) on conflict do nothing;
      end if;
      if v_meta->>'promotions_optin' = 'true' then
        insert into public.customer_consents (profile_id, purpose, text_version, channel, recorded_by)
        values (new.id, 'contacto_promociones', v_version, 'web', new.id) on conflict do nothing;
      end if;
    end if;
  exception when others then
    raise warning 'handle_new_user no pudo guardar los consentimientos de %: % / %', new.id, sqlstate, sqlerrm;
  end;
  return new;
end $$;
revoke all on function public.handle_new_user() from public, anon, authenticated;
comment on function public.handle_new_user() is
  'Crea el perfil cliente de cada cuenta nueva de auth.users con el consentimiento del registro (y, con module_clientes, sus casillas opcionales); nunca hace fallar el registro. Desde F-238 solo «el perfil ya existe» pasa en silencio: otro error deja un WARNING. ensure_my_profile lo repara después, salvo un correo que ya está en otro perfil (profiles_email_key) o de más de 254 caracteres (profiles_email_len), que chocan igual y quedan para revisar a mano.';

-- ---------------------------------------------------------------------
-- 2) staff_account_complete v2 · sin perfil, el alta se deshace
-- ---------------------------------------------------------------------
create or replace function public.staff_account_complete(
  p_action text, p_member uuid, p_user uuid, p_actor uuid
)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_member public.staff_members%rowtype;
  v_assign jsonb;
  v_action text;
begin
  select * into v_member from public.staff_members where id = p_member;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta del personal no existe.');
  end if;

  if p_action = 'abort' then
    -- Auth no pudo crear la cuenta: se borra la ficha pendiente.
    delete from public.staff_members where id = p_member and status = 'pending' and user_id is null;
    return jsonb_build_object('ok', true);
  end if;

  if p_action = 'create' then
    if v_member.status <> 'pending' or v_member.user_id is not null or p_user is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa ficha ya tiene cuenta.');
    end if;
    v_assign := v_member.pending_assignment;
    update public.staff_members
       set user_id = p_user, status = 'active', must_change_password = true,
           pending_assignment = null, updated_at = now()
     where id = p_member;
    -- La cuenta nace como cliente (handle_new_user); aquí pasa a personal.
    perform set_config('ojo.bypass_profile_guard', '1', true);
    update public.profiles
       set role = 'personal', full_name = v_member.full_name, phone = v_member.phone
     where id = p_user;
    -- F-238: sin perfil no hay a quién pasar a personal. Lanzar deshace la
    -- llamada entera; la Edge Function intenta borrar la cuenta de Auth y,
    -- con abort, borra la ficha pendiente. Va antes del perform: PERFORM
    -- también cambia FOUND.
    if not found then
      raise exception 'La cuenta % no tiene perfil', p_user;
    end if;
    perform set_config('ojo.bypass_profile_guard', '', true);
    if v_assign is not null and public.try_uuid(v_assign->>'role_id') is not null then
      insert into public.staff_roles (user_id, role_id, branch_id, org_unit_id, created_by)
      values (p_user, public.try_uuid(v_assign->>'role_id'), public.try_uuid(v_assign->>'branch_id'),
              public.try_uuid(v_assign->>'org_unit_id'), p_actor);
    end if;
    v_action := 'staff.account_created';
  elsif p_action = 'reset_password' then
    update public.staff_members
       set must_change_password = true, password_reset_at = now(), password_reset_by = p_actor, updated_at = now()
     where id = p_member;
    v_action := 'staff.password_reset';
  elsif p_action = 'first_password' then
    if v_member.user_id is distinct from p_user then
      return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Esa no es tu cuenta.');
    end if;
    update public.staff_members set must_change_password = false, updated_at = now() where id = p_member;
    v_action := 'staff.password_changed';
  else
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Acción no válida.');
  end if;

  -- Bitácora con quien hizo la acción (sin JWT aquí, auth.uid() es nulo).
  insert into public.audit_log (actor, action, target_type, target_id, detail)
  values (p_actor, v_action, 'staff_member', p_member::text, '{}'::jsonb);
  return jsonb_build_object('ok', true, 'member_id', p_member);
end $$;
revoke all on function public.staff_account_complete(text, uuid, uuid, uuid) from public, anon, authenticated;
grant execute on function public.staff_account_complete(text, uuid, uuid, uuid) to service_role;

-- ---------------------------------------------------------------------
-- 3) ensure_my_profile · la reparación que docs/06 promete
-- ---------------------------------------------------------------------
create or replace function public.ensure_my_profile()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid   uuid := auth.uid();
  v_email text;
  v_n     int;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  -- El correo es el de Auth, nunca uno que mande el navegador. Una sesión
  -- de una cuenta ya borrada no tiene a quién crearle el perfil.
  select u.email into v_email from auth.users u where u.id = v_uid;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta ya no existe.');
  end if;
  -- El mismo permiso temporal que usa handle_new_user. Nace como cliente
  -- (el rol lo cambia solo el dueño) y sin consentimiento: la persona
  -- acepta la política en «Mi cuenta» o al pedir, con la hora de ese día.
  perform set_config('ojo.bypass_profile_guard', '1', true);
  insert into public.profiles (id, email, role)
  values (v_uid, v_email, 'cliente'::public.profile_role)
  on conflict (id) do nothing;
  get diagnostics v_n = row_count;
  perform set_config('ojo.bypass_profile_guard', '', true);
  return jsonb_build_object('ok', true, 'created', v_n > 0);
exception when others then
  -- Por ejemplo, un correo que ya está en otro perfil (profiles_email_key)
  -- o de más de 254 caracteres (profiles_email_len): no se repara solo y
  -- queda este WARNING para revisarlo.
  raise warning 'ensure_my_profile falló para %: % / %', v_uid, sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No pudimos completar tu perfil. Escríbenos y lo revisamos.');
end $$;
revoke all on function public.ensure_my_profile() from public, anon;
grant execute on function public.ensure_my_profile() to authenticated;
comment on function public.ensure_my_profile() is
  'F-238 (ARQ-15): crea el perfil cliente que le falta a la propia cuenta, con el correo de Auth, si handle_new_user no pudo; si ya existe no cambia nada. Un correo que ya está en otro perfil o de más de 254 caracteres no se repara: internal_error con WARNING. {ok:true, created} o {ok:false, error, message}.';

-- ---------------------------------------------------------------------
-- 4) Nadie crea perfiles por la API, tampoco el dueño
-- ---------------------------------------------------------------------
-- La policy profiles_insert_own (20261007100300) dejaba a una cuenta sin
-- perfil crearse uno por REST, y guard_profile, en el INSERT, mira el rol y
-- la cédula pero no el correo: el perfil podía nacer con un correo ajeno
-- libre (Gerencia → Roles y el alta del personal confían en
-- profiles.email), y el 409 de profiles_email_key decía si un correo ya
-- tenía cuenta. Nada del repositorio crea perfiles por la API: los crean
-- handle_new_user y ensure_my_profile (SECURITY DEFINER, con el correo de
-- Auth) y los scripts SQL insertan como postgres. Como con los pedidos
-- (revisión de P2, 20261016020000), sin la policy y sin el privilegio un
-- INSERT por la API responde 403 (42501) antes de mirar el correo. Leer y
-- editar el propio perfil no cambia.
drop policy if exists "profiles_insert_own" on public.profiles;
revoke insert on public.profiles from anon, authenticated;
