-- =====================================================================
-- Apagar la exigencia del código y cambiar la cuenta bancaria piden la
-- reautenticación fuerte y el motivo (D56; F-334 y la parte de la RPC de
-- F-335; 29-oct).
--
-- Hasta aquí una sesión del dueño en aal2 sin reautenticación reciente (lo
-- que S15 quiere frenar: una sesión robada o abierta) apagaba
-- `admin_mfa_required` con `set_app_setting`, y desde ahí bastaba la
-- contraseña, porque `is_admin()` solo pide aal2 con el interruptor en
-- `true`; `staff_mfa_required` igual. Y `update_payment_settings` cambiaba
-- el banco, el tipo, el número, el titular y la cédula de la cuenta donde
-- transfieren los clientes con solo `is_admin()`: la web mostraba la cuenta
-- nueva en cada transferencia y cada anticipo, y la bitácora guardaba
-- `config.payment_updated` sin el antes, el después ni el motivo (sonda
-- `modulos-web-marketing-config-3.sql`, pasos a y b). S15 ya lo pedía para
-- cambios de menos riesgo (un tope de la IA de centavos). El camino directo
-- por la API lo cerró D55 (20261029170000).
--
-- Qué cambia (las firmas, los permisos y lo demás de cada función, igual):
-- 1) `setting_needs_strong_auth` v2 = v1 más una rama: `admin_mfa_required`
--    y `staff_mfa_required` la piden al APAGARSE (de `true` a otra cosa).
--    Encenderlas o guardar `true` otra vez no la piden. `set_app_setting` no
--    cambia: con eso exige el motivo y `recent_strong_auth()` y deja
--    `config.sensitive_setting_changed` con el antes, el después y el motivo.
--    Como `is_admin()` va primero, con la exigencia encendida una sesión sin
--    el código ni siquiera llega aquí (forbidden).
-- 2) `update_payment_settings` v2 = v1 (copiada de 20261010190000) más, tras
--    las validaciones y antes de guardar, la fila de antes bloqueada: si ya
--    había una cuenta y cambia el banco, el tipo, el número, el titular o su
--    cédula (comparados ya normalizados, como se guardan), pide el motivo
--    (`reason`, de 3 a 300) y `recent_strong_auth()`; sin ellos responde
--    `reauth_required` sin tocar nada. El correo y «mostrar la cédula» no la
--    piden, ni la primera cuenta (cuando no hay fila: así se configura la
--    primera vez; pregunta 31 del dueño). Tras guardar un cambio así deja
--    `config.payment_account_changed` con el motivo, el antes y el después
--    enmascarados (banco, tipo, titular y los últimos 4 dígitos) y si cambió
--    la cédula del titular, nunca el número entero ni la cédula. El
--    disparador `audit_payment_settings` sigue dejando `config.payment_updated`.
--
-- `rate_limits_disabled_until` (F-351) no entra: la usa verify:schema con la
-- sesión del dueño en toda la corrida; queda para después de E11.
-- Idempotente (create or replace, revoke y grant) y no destructiva: no cambia
-- datos. Se revierte volviendo a crear las v1 en una migración nueva.
-- =====================================================================

-- 1) Apagar la exigencia del código pide la reautenticación fuerte.
create or replace function public.setting_needs_strong_auth(p_key text, p_old jsonb, p_new jsonb)
returns boolean
language sql
immutable
set search_path = public
as $$
  select case
    when p_key in ('contact_retention_days', 'billing_retention_years', 'driver_retention_days')
      then p_new is distinct from p_old
    when p_key in ('ai_weekly_budget_usd', 'ai_monthly_budget_usd', 'ai_translation_monthly_cap_usd',
                   'ai_image_weekly_budget_usd', 'ai_video_monthly_budget_usd')
      -- Sin valor guardado cuenta como 0: el primero que se pone es una subida.
      then jsonb_typeof(p_new) = 'number'
           and (p_old is null or jsonb_typeof(p_old) <> 'number'
                or (p_new #>> '{}')::numeric > (p_old #>> '{}')::numeric)
    when p_key in ('admin_mfa_required', 'staff_mfa_required')
      -- D56: solo al apagarla (de true a otra cosa); encenderla no la pide.
      then p_old is not distinct from 'true'::jsonb
           and p_new is distinct from 'true'::jsonb
    else false
  end;
$$;

revoke all on function public.setting_needs_strong_auth(text, jsonb, jsonb) from public, anon, authenticated;
comment on function public.setting_needs_strong_auth(text, jsonb, jsonb) is
  'S15 (B9.1): si cambiar ese ajuste pide la reautenticación fuerte: los plazos de conservación siempre que cambian; los topes de la IA solo al subirlos. D56 (20261029180000): admin_mfa_required y staff_mfa_required al apagarse (de true a otra cosa).';

-- 2) Cambiar la cuenta bancaria ya guardada pide la reautenticación fuerte.
create or replace function public.update_payment_settings(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_holder_id text;
  v_email     text;
  v_show      boolean;
  v_old       public.payment_settings%rowtype;
  v_strong    boolean := false;
  v_reason    text := '';
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia la configuración.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los datos no tienen el formato esperado.');
  end if;
  if nullif(trim(coalesce(p->>'bank', '')), '') is null or char_length(p->>'bank') > 80
     or nullif(trim(coalesce(p->>'account_type', '')), '') is null or char_length(p->>'account_type') > 40
     or nullif(trim(coalesce(p->>'holder_name', '')), '') is null or char_length(p->>'holder_name') > 120 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Banco, tipo de cuenta y titular son obligatorios.');
  end if;
  if coalesce(p->>'account_number', '') !~ '^[0-9]{6,20}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El número de cuenta tiene de 6 a 20 dígitos.');
  end if;
  v_holder_id := nullif(trim(coalesce(p->>'holder_id', '')), '');
  if v_holder_id is not null and not public.is_valid_billing_id(v_holder_id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La cédula o RUC del titular no es válida.');
  end if;
  v_email := nullif(trim(coalesce(p->>'email', '')), '');
  if v_email is not null and (char_length(v_email) > 254
     or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El correo de la cuenta no es válido.');
  end if;
  v_show := lower(coalesce(p->>'show_holder_id', 'true')) in ('true', 't', '1');

  -- D56 (F-335): la cuenta de antes, bloqueada (dos cambios a la vez van en
  -- fila y la bitácora dice el «antes» verdadero). Cambiar a dónde transfieren
  -- los clientes pide el motivo y la reautenticación fuerte; el correo y
  -- «mostrar la cédula», no, ni la primera cuenta.
  select * into v_old from public.payment_settings where id = 1 for update;
  if found then
    v_strong := v_old.bank is distinct from trim(p->>'bank')
      or v_old.account_type is distinct from trim(p->>'account_type')
      or v_old.account_number is distinct from (p->>'account_number')
      or v_old.holder_name is distinct from trim(p->>'holder_name')
      or v_old.holder_id is distinct from v_holder_id;
  end if;
  if v_strong then
    v_reason := btrim(coalesce(p->>'reason', ''));
    -- Sin motivo, el pedido no pasó por el cuadro de la reautenticación: se
    -- pide aunque la sesión ya sea fuerte, así el panel abre el cuadro.
    if v_reason = '' or not public.recent_strong_auth() then
      return public.reauth_required();
    end if;
    if char_length(v_reason) not between c_reason_min and c_reason_max then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
    end if;
  end if;

  insert into public.payment_settings (id, bank, account_type, account_number, holder_name, holder_id, email, show_holder_id)
  values (1, trim(p->>'bank'), trim(p->>'account_type'), p->>'account_number',
          trim(p->>'holder_name'), v_holder_id, v_email, v_show)
  on conflict (id) do update set
    bank = excluded.bank, account_type = excluded.account_type,
    account_number = excluded.account_number, holder_name = excluded.holder_name,
    holder_id = excluded.holder_id, email = excluded.email,
    show_holder_id = excluded.show_holder_id, updated_at = now();
  if v_strong then
    -- Enmascarado: ni el número entero ni la cédula salen a la bitácora.
    perform public.log_audit('config.payment_account_changed', 'payment_settings', '1',
      jsonb_build_object(
        'reason', v_reason,
        'from', jsonb_build_object('bank', v_old.bank, 'account_type', v_old.account_type,
                                   'holder_name', v_old.holder_name,
                                   'account_last4', right(v_old.account_number, 4)),
        'to', jsonb_build_object('bank', trim(p->>'bank'), 'account_type', trim(p->>'account_type'),
                                 'holder_name', trim(p->>'holder_name'),
                                 'account_last4', right(p->>'account_number', 4)),
        'holder_id_changed', v_old.holder_id is distinct from v_holder_id));
  end if;
  return jsonb_build_object('ok', true);
exception when others then
  raise warning 'update_payment_settings falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No se pudieron guardar los datos de pago.');
end $fn$;

revoke all on function public.update_payment_settings(jsonb) from public, anon, authenticated;
grant execute on function public.update_payment_settings(jsonb) to authenticated;
comment on function public.update_payment_settings(jsonb) is
  'H07: guarda la cuenta para transferencias (solo el admin), validada. D56 (20261029180000): cambiar el banco, el tipo, el número, el titular o su cédula de una cuenta ya guardada pide el motivo y la reautenticación fuerte (reauth_required si falta) y deja config.payment_account_changed con el antes y el después enmascarados; el correo, «mostrar la cédula» y la primera cuenta no la piden.';
