-- =====================================================================
-- La primera cuenta bancaria también pide la reautenticación fuerte y el
-- motivo (D97; pregunta 37 del dueño, 30-oct; F-335), y el plazo de
-- facturación no baja de 7 años (F-368). Lote 2b, frente «Configuración y
-- textos» (3-nov).
--
-- 1) update_payment_settings v3 = v2 (20261029180000_reauth_mfa_y_cuenta_bancaria.sql:75)
--    con exactamente esto y nada más:
--    · `v_had boolean := false;` en el declare, después de `v_strong`;
--    · tras el `select … for update`, `v_had := found;` y el `if found then`
--      pasa a `if v_had then`, con un `else v_strong := true;`: sin cuenta
--      guardada, guardar la primera pide `p.reason` (3–300) y
--      `recent_strong_auth()`, como cambiarla (`reauth_required` si falta,
--      sin escribir nada). D56 la había dejado fuera a propósito y pidió
--      decidirlo (pregunta 31); el dueño respondió que sí (pregunta 37 del
--      PDF, decisiones.md §13). Es el destino de cada transferencia y cada
--      anticipo del público: una sesión abierta o robada no la fija sola.
--    · en la bitácora `config.payment_account_changed`, `'first', not v_had`
--      y `'from'` nulo en la primera (no hay «antes»); `holder_id_changed`
--      pasa a `v_had and …`: en la primera no hay «otra cédula».
--    El correo y «mostrar la cédula» de una cuenta ya guardada siguen sin
--    pedirla. Misma firma, mismos permisos y la misma bitácora enmascarada.
-- 2) validate_app_setting v22 = v21 (20261026030000_ia_proveedor_google_topes.sql:579)
--    con solo la rama de `billing_retention_years`: de 1–20 a 7–20 años, con
--    su mensaje (F-368). La factura se conserva al menos 7 años por
--    obligación tributaria (docs/22 §2.8) y los datos de facturación del
--    pedido son su respaldo; con 1 a 6, la conservación (paso d de
--    run_scheduled_retention) se los quitaba antes y la cédula de «Cobrar»
--    dejaba de reusarlos (D64). run_scheduled_retention conserva su piso de 1
--    para los argumentos explícitos (las suites simulan plazos cortos como
--    postgres): el piso es del ajuste que edita el panel. No cambia datos: un
--    valor guardado menor que 7 (en la base local del dueño es 7) queda hasta
--    que se guarde otro.
--
-- Si otra migración posterior redefine alguna de las dos funciones, se arma
-- sobre esta (D83, D84): los cambios exactos están arriba.
-- Idempotente (create or replace, revoke, grant y comment) y no
-- destructiva. Se revierte volviendo a crear la v2 (20261029180000) y la v21
-- (20261026030000) en una migración nueva.
-- =====================================================================

-- 1) La primera cuenta bancaria también pide la reautenticación fuerte.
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
  v_had       boolean := false;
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
  -- «mostrar la cédula», no. D97: la primera cuenta también.
  select * into v_old from public.payment_settings where id = 1 for update;
  v_had := found;
  if v_had then
    v_strong := v_old.bank is distinct from trim(p->>'bank')
      or v_old.account_type is distinct from trim(p->>'account_type')
      or v_old.account_number is distinct from (p->>'account_number')
      or v_old.holder_name is distinct from trim(p->>'holder_name')
      or v_old.holder_id is distinct from v_holder_id;
  else
    -- D97 (pregunta 37 del dueño, 30-oct): sin cuenta guardada, la primera
    -- también. Es el destino de cada transferencia y cada anticipo del
    -- público: una sesión abierta o robada no la fija sola.
    v_strong := true;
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
        -- D97: la primera cuenta no tiene «antes».
        'first', not v_had,
        'from', case when v_had then
                  jsonb_build_object('bank', v_old.bank, 'account_type', v_old.account_type,
                                     'holder_name', v_old.holder_name,
                                     'account_last4', right(v_old.account_number, 4)) end,
        'to', jsonb_build_object('bank', trim(p->>'bank'), 'account_type', trim(p->>'account_type'),
                                 'holder_name', trim(p->>'holder_name'),
                                 'account_last4', right(p->>'account_number', 4)),
        'holder_id_changed', v_had and v_old.holder_id is distinct from v_holder_id));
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
  'H07: guarda la cuenta para transferencias (solo el admin), validada. D56 (20261029180000): cambiar el banco, el tipo, el número, el titular o su cédula de una cuenta ya guardada pide el motivo y la reautenticación fuerte (reauth_required si falta) y deja config.payment_account_changed con el antes y el después enmascarados; el correo y «mostrar la cédula» no la piden. D97 (20261030130000): la primera cuenta también la pide; su bitácora lleva first: true y from nulo.';

-- 2) El plazo de facturación no baja de 7 años.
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
  elsif p_key = 'receipt_deadline_hours_order' then
    -- 6.4 (B6.1): horas para subir la captura de una transferencia.
    if jsonb_typeof(p_value) = 'number' and public.try_int(v) between 1 and 12 then return null; end if;
    return 'El plazo para subir el comprobante de un pedido va de 1 a 12 horas.';
  elsif p_key = 'allergens_in_account_enabled' then
    -- 6.5 (B6.3): recordar las alergias en la cuenta del cliente. Nace
    -- apagado: es un dato de salud y lo enciende la política nueva (9.2).
    if p_value is not null and jsonb_typeof(p_value) = 'boolean' then return null; end if;
    return 'allergens_in_account_enabled debe ser true o false.';
  elsif p_key = 'receipt_deadline_hours_reservation' then
    if jsonb_typeof(p_value) = 'number' and public.try_int(v) between 2 and 72 then return null; end if;
    return 'El plazo para subir el comprobante de una reserva va de 2 a 72 horas.';
  elsif p_key = 'reservation_specials_min_people' then
    -- 6.1: desde cuántas personas una reserva ve los especiales para reservas.
    if public.try_int(v) between 2 and 50 then return null; end if;
    return 'La reserva grande va de 2 a 50 personas.';
  elsif p_key = 'contact_retention_days' then
    if public.try_int(v) between 30 and 3650 then return null; end if;
    return 'El plazo de contacto va de 30 a 3650 días.';
  elsif p_key = 'billing_retention_years' then
    -- F-368: no baja de 7. La factura se conserva al menos 7 años por
    -- obligación tributaria (docs/22 §2.8: art. 41 del Reglamento de
    -- Comprobantes de Venta, reformado por el D.E. 99, R.O. 467 del
    -- 29/12/2023, y art. 50), y los datos de facturación del pedido son su
    -- respaldo (la cédula de «Cobrar» los reusa mientras se conservan, D64):
    -- con menos, la conservación los quitaba antes de tiempo.
    if public.try_int(v) between 7 and 20 then return null; end if;
    return 'El plazo de facturación va de 7 a 20 años: la factura se conserva al menos 7 años por obligación tributaria.';
  elsif p_key = 'admin_mfa_required' then
    if p_value is not null and jsonb_typeof(p_value) = 'boolean' then return null; end if;
    return 'admin_mfa_required debe ser true o false.';
  elsif p_key = 'prep_window_weeks' then
    if public.try_int(v) between 2 and 26 then return null; end if;
    return 'La ventana de la sugerencia de preparación va de 2 a 26 semanas.';
  elsif p_key = 'prep_percentile' then
    if public.try_int(v) between 50 and 95 then return null; end if;
    return 'El percentil de la sugerencia de preparación va de 50 a 95.';
  elsif p_key = 'loyalty_consent_version' then
    if v ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'La versión del consentimiento debe ser una fecha AAAA-MM-DD.';
  elsif p_key = 'loyalty_window_months' then
    if public.try_int(v) between 6 and 36 then return null; end if;
    return 'La ventana del programa va de 6 a 36 meses.';
  elsif p_key = 'mkt_k_min' then
    if public.try_int(v) between 3 and 20 then return null; end if;
    return 'El umbral k (mínimo de personas para mostrar un número) va de 3 a 20.';
  elsif p_key = 'mkt_frequent_min_orders' then
    if public.try_int(v) between 2 and 50 then return null; end if;
    return 'El umbral de cliente frecuente (pedidos en el rango) va de 2 a 50.';
  elsif p_key = 'ai_weekly_budget_usd' then
    -- De 0 al máximo que fijó el dueño (ai_weekly_cap_max, docs/16 §11).
    if jsonb_typeof(p_value) = 'number'
       and public.try_numeric(v) between 0 and public.ai_weekly_cap_max() then
      return null;
    end if;
    return 'El tope semanal de la IA va de 0 a 1,50 dólares.';
  elsif p_key = 'ai_monthly_budget_usd' then
    -- Fila 1.8: de 0 al máximo que fijó el dueño (ai_monthly_cap_max, docs/16 §11).
    if jsonb_typeof(p_value) = 'number'
       and public.try_numeric(v) between 0 and public.ai_monthly_cap_max() then
      return null;
    end if;
    return 'El tope mensual de la IA va de 0 a 6 dólares.';
  elsif p_key = 'purchase_lead_days' then
    if public.try_int(v) between 1 and 30 then return null; end if;
    return 'El plazo de reposición va de 1 a 30 días.';
  elsif p_key = 'purchase_safety_days' then
    if public.try_int(v) between 0 and 30 then return null; end if;
    return 'El margen de seguridad va de 0 a 30 días.';
  elsif p_key = 'driver_retention_days' then
    if public.try_int(v) between 7 and 365 then return null; end if;
    return 'El plazo de los motorizados desactivados va de 7 a 365 días.';
  elsif p_key = 'delivery_message_template' then
    -- Solo los marcadores conocidos; nada de cédula, alergias ni factura.
    if jsonb_typeof(p_value) = 'string' and char_length(v) between 10 and 500
       and regexp_replace(v, '[{](codigo|direccion|referencia|mapa|monto|pago)[}]', '', 'g') !~ '[{}]' then
      return null;
    end if;
    return 'El mensaje va de 10 a 500 caracteres y solo usa {codigo}, {direccion}, {referencia}, {mapa}, {monto} y {pago}.';
  elsif p_key = 'delivery_fee_tiers' then
    return public.delivery_fee_tiers_error(p_value);
  elsif p_key = 'staff_mfa_required' then
    if p_value is not null and jsonb_typeof(p_value) = 'boolean' then return null; end if;
    return 'staff_mfa_required debe ser true o false.';
  elsif p_key in ('cash_default_float', 'cash_approval_threshold', 'cash_difference_threshold') then
    if jsonb_typeof(p_value) = 'number' and public.try_numeric(v) between 0 and 10000 then return null; end if;
    return 'Los montos de la caja van de 0 a 10 000 dólares.';
  elsif p_key = 'cash_alert_count' then
    if jsonb_typeof(p_value) = 'number' and public.try_int(v) between 1 and 50 then return null; end if;
    return 'La alerta de caja se dispara desde 1 hasta 50 casos.';
  elsif p_key = 'cash_alert_days' then
    if jsonb_typeof(p_value) = 'number' and public.try_int(v) between 1 and 90 then return null; end if;
    return 'La ventana de la alerta de caja va de 1 a 90 días.';
  elsif p_key = 'delivery_fee_beyond' then
    if v in ('whatsapp', 'reject') then return null; end if;
    return 'Fuera del último tramo: «whatsapp» (se acuerda por WhatsApp) o «reject» (no se entrega).';
  elsif p_key = 'ai_notify_email' then
    -- Vacío = sin aviso. Un solo correo del equipo (D37: nada de listas).
    if p_value is null or jsonb_typeof(p_value) = 'null'
       or (jsonb_typeof(p_value) = 'string' and (v = '' or (char_length(v) <= 254 and v ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'))) then
      return null;
    end if;
    return 'El correo de avisos de la IA debe ser una dirección válida, o vacío para no avisar.';
  elsif p_key = 'order_sounds' then
    -- 6.8: {tones: {<evento>: <tono>}, voice: true|false}. Los eventos son los
    -- del seguimiento (SOUND_EVENTS de lib/order-sounds-pure.ts, que una
    -- prueba compara con esta lista); el tono es un id corto de la lista de
    -- fábrica, y uno que la web no conoce suena con el de fábrica.
    if jsonb_typeof(p_value) = 'object'
       and (p_value - array['tones', 'voice']) = '{}'::jsonb
       and (not p_value ? 'voice' or jsonb_typeof(p_value->'voice') = 'boolean')
       and (not p_value ? 'tones' or (
             jsonb_typeof(p_value->'tones') = 'object'
             and not exists (
               select 1 from jsonb_each(p_value->'tones') e
                where e.key not in ('preparing', 'on_the_way', 'ready_for_pickup', 'delivered', 'cancelled', 'paid')
                   or jsonb_typeof(e.value) <> 'string'
                   or (e.value #>> '{}') !~ '^[a-z_]{2,20}$'))) then
      return null;
    end if;
    return 'Los avisos del pedido llevan un tono de la lista por estado y la voz encendida o apagada.';
  elsif p_key = 'push_notifications' then
    -- 6.9: {enabled: true|false}. Se prende solo con las claves VAPID y el
    -- correo de privacidad del negocio (el contacto que VAPID da a los
    -- servicios de push). Solo la llama set_app_setting (security definer).
    if jsonb_typeof(p_value) = 'object' and (p_value - 'enabled') = '{}'::jsonb
       and jsonb_typeof(p_value->'enabled') = 'boolean' then
      if (p_value->>'enabled')::boolean
         and not (public.push_ready_for(public.current_tenant_id())->>'keys')::boolean then
        return 'Primero prepara los avisos (sus claves) en Configuración → Avisos.';
      end if;
      if (p_value->>'enabled')::boolean
         and not (public.push_ready_for(public.current_tenant_id())->>'contact')::boolean then
        return 'Falta el correo de privacidad del negocio (Configuración → Negocio): es el contacto que los avisos dan a Google, Apple y Mozilla.';
      end if;
      return null;
    end if;
    return 'Los avisos con el teléfono bloqueado llevan {enabled: true o false}.';
  elsif p_key = 'translation_engine' then
    -- B7.1 (Q-B7.1): quién traduce la carta: el navegador del panel (de
    -- fábrica, gratis) o la IA en el servidor, con su tope del mes.
    if jsonb_typeof(p_value) = 'string' and v in ('browser_free', 'ai') then return null; end if;
    return 'La traducción la hace el navegador (browser_free) o la IA en el servidor (ai).';
  elsif p_key = 'ai_translation_monthly_cap_usd' then
    -- B7.1: el tope propio de la traducción, dentro de los topes de la IA.
    if jsonb_typeof(p_value) = 'number'
       and public.try_numeric(v) between 0 and public.ai_translation_cap_max() then
      return null;
    end if;
    return 'El tope mensual de la traducción con IA va de 0 a 0,50 dólares.';
  elsif p_key = 'ai_image_weekly_budget_usd' then
    -- B8.5: las imágenes con IA tienen su tope semanal, aparte de los de Claude.
    if jsonb_typeof(p_value) = 'number'
       and public.try_numeric(v) between 0 and public.ai_image_weekly_cap_max() then
      return null;
    end if;
    return 'El tope semanal de las imágenes con IA va de 0 a 0,50 dólares.';
  elsif p_key = 'ai_video_monthly_budget_usd' then
    -- B8.5: el video con IA, su tope mensual (por la API, solo con el piloto hecho).
    if jsonb_typeof(p_value) = 'number'
       and public.try_numeric(v) between 0 and public.ai_video_monthly_cap_max() then
      return null;
    end if;
    return 'El tope mensual del video con IA va de 0 a 4 dólares.';
  elsif p_key = 'ai_video_mode' then
    -- Q-B8.1 a: el video, primero copiando el prompt; por la API, después del piloto.
    if jsonb_typeof(p_value) = 'string' and v in ('copiar_prompt', 'api') then return null; end if;
    return 'El video se hace copiando el prompt (copiar_prompt) o por la API de Google (api).';
  elsif p_key = 'ai_image_size' then
    if jsonb_typeof(p_value) = 'string' and v in ('1K', '2K') then return null; end if;
    return 'El tamaño de las imágenes con IA es 1K o 2K.';
  end if;
  return 'Clave de configuración desconocida.';
end $$;

revoke all on function public.validate_app_setting(text, jsonb) from public, anon, authenticated;
