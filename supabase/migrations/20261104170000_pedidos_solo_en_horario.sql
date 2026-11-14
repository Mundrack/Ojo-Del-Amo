-- =====================================================================
-- D123 · Los pedidos de la web, solo dentro del horario (4-nov-2026)
--
-- El dueño (4-nov): «que ya no se puedan hacer pedidos pasando las horas que
-- están en el sistema». Hasta aquí create_order no miraba el horario de
-- Configuración → Negocio (business_hours). Desde esta migración:
--
--   1. branch_hours_state(sucursal, instante): si el local está abierto en
--      ese instante, en hora de Quito, con el horario del negocio de la
--      sucursal, y si no, cuándo abre. Un día cuyo cierre es igual o anterior
--      a su apertura cierra al día siguiente (18:00 a 02:00; 00:00 a 00:00 es
--      el día entero), como ya lo leía finance_sales_heatmap; la franja es del
--      día en que abre. Sin ninguna fila de horario: «no_hours», no se frena
--      nada. Con «Cerrar en los feriados» encendido (app_settings
--      closed_on_holidays, nace apagado), la franja que abre en un feriado
--      nacional o del cantón de la sucursal (is_holiday con holiday_scope, el
--      calendario de G07 y G11) no cuenta.
--   2. order_hours_check(sucursal, instante, ¿reserva?): null si se puede, o
--      {ok:false, error, message, next_open_at} con un mensaje para el
--      cliente: closed_now («Estamos cerrados. Abrimos hoy a las 18:00.») o
--      reservation_closed (la hora reservada cae fuera del horario).
--   3. order_hours_status(p): la lectura pública para la web y el panel
--      ({branch_id, at}; sin «at», ahora).
--   4. validate_app_setting v23: la clave closed_on_holidays (true o false).
--   5. create_order v31: el público (no el dueño ni el personal con
--      orders.create) pide solo dentro del horario de la sucursal que lo
--      atiende; una reserva directa se juzga por la hora reservada. Va
--      después de las demás validaciones y antes de la captura y del stock.
--      Las cuentas de una reserva y lo que se agrega a una orden no lo
--      repiten.
--   6. create_reservation v5: la reserva del público, por la hora reservada,
--      antes de la captura y de escribir nada.
--
-- El personal no se frena (registra la venta del cierre, el pedido que tomó
-- por teléfono o un evento fuera del horario); el panel avisa. Idempotente
-- (create or replace) y no destructiva: no cambia datos.
-- =====================================================================

-- ---------------------------------------------------------------------
-- §1) El estado del horario de una sucursal en un instante
-- ---------------------------------------------------------------------
create or replace function public.branch_hours_state(p_branch uuid, p_at timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  c_zone      constant text := 'America/Guayaquil';
  -- Hasta dónde se busca la próxima apertura: dos semanas cubren un feriado
  -- largo o una semana con días cerrados; más allá, next_open_at va null.
  c_horizon   constant int := 14;
  -- Tope de franjas encadenadas al buscar el cierre (24 h los siete días
  -- encadena una por día del horizonte).
  c_max_links constant int := 20;
  v_at        timestamptz := coalesce(p_at, now());
  v_tenant    uuid;
  v_local     timestamp;
  v_day       date;
  v_scope     text;
  v_holidays  boolean;
  v_starts    timestamp[];
  v_ends      timestamp[];
  v_until     timestamp;
  v_more      timestamp;
  v_next      timestamp;
  v_today     public.business_hours%rowtype;
  v_holiday   boolean;
  v_day_info  jsonb;
begin
  select b.tenant_id into v_tenant from public.branches b where b.id = p_branch;
  v_tenant := coalesce(v_tenant, public.current_tenant_id());
  -- Sin horario cargado no se frena nada: un negocio nuevo no queda apagado
  -- (Configuración → Negocio avisa que falta).
  if not exists (select 1 from public.business_hours h where h.tenant_id = v_tenant) then
    return jsonb_build_object('state', 'no_hours');
  end if;

  v_local := v_at at time zone c_zone;
  v_day := v_local::date;
  v_holidays := coalesce((select a.value = 'true'::jsonb from public.app_settings a
                           where a.key = 'closed_on_holidays'), false);
  v_scope := public.holiday_scope(p_branch);

  -- Las franjas desde ayer (un cierre pasada la medianoche) hasta el
  -- horizonte. Un día sin fila o marcado cerrado no tiene franja.
  select array_agg(w.starts order by w.starts), array_agg(w.ends order by w.starts)
    into v_starts, v_ends
  from (
    select d.day + h.opens_at as starts,
           d.day + h.closes_at
             + case when h.closes_at <= h.opens_at then interval '1 day' else interval '0' end as ends
      from (select v_day + g as day from generate_series(-1, c_horizon) g) d
      join public.business_hours h
        on h.tenant_id = v_tenant and h.weekday = extract(dow from d.day)::int
     where not h.closed and h.opens_at is not null and h.closes_at is not null
       and not (v_holidays and public.is_holiday(d.day, v_scope))
  ) w;

  -- El día del instante: su horario, para el mensaje de una reserva.
  select * into v_today from public.business_hours h
   where h.tenant_id = v_tenant and h.weekday = extract(dow from v_day)::int;
  v_holiday := v_holidays and public.is_holiday(v_day, v_scope);
  v_day_info := jsonb_build_object(
    'opens', left(v_today.opens_at::text, 5),
    'closes', left(v_today.closes_at::text, 5),
    'closed', coalesce(v_today.closed, true) or v_today.opens_at is null or v_today.closes_at is null,
    'holiday', v_holiday);

  -- ¿Abierto? El cierre sigue las franjas que se encadenan (24 h seguidas).
  v_until := v_local;
  for i in 1 .. c_max_links loop
    select max(w.e) into v_more
      from unnest(v_starts, v_ends) as w(s, e)
     where w.s <= v_until and v_until < w.e;
    exit when v_more is null;
    v_until := v_more;
  end loop;
  if v_until > v_local then
    return jsonb_build_object('state', 'open', 'closes_at', v_until at time zone c_zone,
                              'day', v_day_info);
  end if;

  select min(w.s) into v_next from unnest(v_starts, v_ends) as w(s, e) where w.s > v_local;
  return jsonb_build_object(
    'state', 'closed',
    'reason', case when v_holiday and not (v_day_info->>'closed')::boolean then 'holiday' else 'hours' end,
    'next_open_at', v_next at time zone c_zone,
    'day', v_day_info);
end $fn$;
revoke all on function public.branch_hours_state(uuid, timestamptz) from public, anon, authenticated;
comment on function public.branch_hours_state(uuid, timestamptz) is
  'D123 (4-nov): el horario de la sucursal en un instante, en hora de Quito: {state: open, closes_at, day} | {state: closed, reason (hours u holiday), next_open_at (null si no abre en 14 días), day} | {state: no_hours} (sin filas en business_hours no se frena nada). day = {opens, closes, closed, holiday} del día del instante. Un cierre igual o anterior a la apertura es del día siguiente (00:00 a 00:00, el día entero); la franja es del día en que abre. Con closed_on_holidays, la franja que abre en un feriado (is_holiday con holiday_scope de la sucursal) no cuenta. Interna: la leen order_hours_check y order_hours_status.';

-- ---------------------------------------------------------------------
-- §2) El rechazo, con el mensaje para el cliente
-- ---------------------------------------------------------------------
create or replace function public.order_hours_check(p_branch uuid, p_at timestamptz, p_reservation boolean)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  c_zone   constant text := 'America/Guayaquil';
  c_days   constant text[] := array['domingo', 'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado'];
  c_months constant text[] := array['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio',
                                    'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
  v_state  jsonb := public.branch_hours_state(p_branch, p_at);
  v_day    jsonb := v_state->'day';
  v_next   timestamptz;
  v_local  timestamp;
  v_today  date := (now() at time zone c_zone)::date;
  v_when   text;
begin
  if v_state->>'state' is distinct from 'closed' then
    return null;
  end if;
  -- branch_hours_state la escribió: es una fecha o null.
  v_next := (v_state->>'next_open_at')::timestamptz;
  if v_next is not null then
    v_local := v_next at time zone c_zone;
    v_when := case
      when not p_reservation and v_local::date = v_today then 'hoy a las ' || to_char(v_local, 'HH24:MI')
      when not p_reservation and v_local::date = v_today + 1 then 'mañana a las ' || to_char(v_local, 'HH24:MI')
      else format('el %s %s de %s a las %s', c_days[extract(dow from v_local)::int + 1],
                  extract(day from v_local)::int, c_months[extract(month from v_local)::int],
                  to_char(v_local, 'HH24:MI'))
    end;
  end if;

  if p_reservation then
    return jsonb_build_object('ok', false, 'error', 'reservation_closed', 'next_open_at', v_next,
      'message', case
        when (v_day->>'holiday')::boolean and not (v_day->>'closed')::boolean
          then 'Ese día es feriado y no abrimos. Elige otro día para tu reserva'
               || coalesce(': abrimos ' || v_when, '') || '.'
        when not (v_day->>'closed')::boolean
          then format('A esa hora estamos cerrados: ese día atendemos de %s a %s. Elige otra hora para tu reserva.',
                      v_day->>'opens', v_day->>'closes')
        else 'Ese día no abrimos. Elige otro día para tu reserva'
             || coalesce(': abrimos ' || v_when, '') || '.'
      end);
  end if;
  return jsonb_build_object('ok', false, 'error', 'closed_now', 'next_open_at', v_next,
    'message', case
      when v_when is null
        then 'Estamos cerrados y por ahora no recibimos pedidos por la web. Escríbenos por WhatsApp.'
      when v_state->>'reason' = 'holiday'
        then format('Hoy es feriado y estamos cerrados. Abrimos %s.', v_when)
      else format('Estamos cerrados. Abrimos %s.', v_when)
    end);
end $fn$;
revoke all on function public.order_hours_check(uuid, timestamptz, boolean) from public, anon, authenticated;
comment on function public.order_hours_check(uuid, timestamptz, boolean) is
  'D123 (4-nov): null si la sucursal atiende en ese instante (o no tiene horario); si no, {ok:false, error, message, next_open_at}: closed_now para un pedido de ahora («Estamos cerrados. Abrimos hoy a las 18:00.», o el feriado) y reservation_closed para una reserva (la hora reservada; el mensaje dice el horario de ese día o cuándo abre). Lee branch_hours_state. Interna: la llaman create_order y create_reservation solo para el público.';

-- ---------------------------------------------------------------------
-- §3) La lectura pública: la web y el panel
-- ---------------------------------------------------------------------
create or replace function public.order_hours_status(p jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v_staff  boolean := public.is_admin() or public.has_permission('orders.create');
  v_branch uuid := public.default_branch_id();
  v_at     timestamptz := now();
begin
  if p is not null and jsonb_typeof(p) not in ('object', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los datos del horario no tienen el formato esperado.');
  end if;
  -- La sucursal: el público, una abierta con pedidos de la web; el personal,
  -- cualquiera abierta del negocio. Sin ella, la principal.
  if coalesce(p->>'branch_id', '') <> '' then
    select b.id into v_branch from public.branches b
     where b.id = public.try_uuid(p->>'branch_id')
       and b.tenant_id = public.current_tenant_id() and b.status = 'active'
       and (v_staff or b.web_orders);
    if v_branch is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Esa sucursal no existe o no está abierta.');
    end if;
  end if;
  -- El instante (la hora de una reserva): la ventana de las reservas.
  if coalesce(p->>'at', '') <> '' then
    v_at := public.try_timestamptz(p->>'at');
    if v_at is null or not isfinite(v_at)
       or v_at < now() - interval '5 minutes' or v_at > now() + interval '90 days' then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La hora va desde ahora hasta dentro de 90 días.');
    end if;
  end if;
  return jsonb_build_object('ok', true, 'branch_id', v_branch, 'at', v_at)
         || public.branch_hours_state(v_branch, v_at);
end $fn$;
revoke all on function public.order_hours_status(jsonb) from public;
grant execute on function public.order_hours_status(jsonb) to anon, authenticated;
comment on function public.order_hours_status(jsonb) is
  'D123 (4-nov): el horario de una sucursal para la web y el panel: p = {branch_id?, at?} (sin branch_id, la principal; el público solo una abierta con web_orders, el personal cualquiera abierta; at, de ahora a 90 días). Devuelve {ok, branch_id, at} con lo de branch_hours_state (state open | closed | no_hours, closes_at, next_open_at, reason, day) o {ok:false, error: invalid_input, message}. Solo lectura: la regla la aplican create_order y create_reservation.';

-- ---------------------------------------------------------------------
-- §4) validate_app_setting v23: «Cerrar en los feriados» (D123). La v22 es
--     20261030130000_primera_cuenta_con_reauth_y_plazo_minimo_de_facturacion.sql:158.
-- ---------------------------------------------------------------------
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
  elsif p_key = 'closed_on_holidays' then
    -- D123: la web no recibe pedidos ni reservas para un feriado nacional o
    -- del cantón de la sucursal. Nace apagado: un restaurante suele abrir.
    if p_value is not null and jsonb_typeof(p_value) = 'boolean' then return null; end if;
    return 'Cerrar en los feriados va encendido o apagado.';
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

-- ---------------------------------------------------------------------
-- §5) create_order v31 (D123). La v30 es
--     20261104120000_stock_por_sucursal_saldos_y_consumos.sql:380; el único
--     cambio es el bloque 3b-bis (el horario de la sucursal).
-- ---------------------------------------------------------------------
create or replace function public.create_order(p_order jsonb, p_items jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_uid          uuid := auth.uid();
  v_is_admin     boolean;
  v_order_id     uuid := gen_random_uuid();
  v_client_ref   uuid;
  v_existing     record;
  v_order_type   text;
  v_payment      text;
  v_billing_type text;
  v_status       text := 'nueva';
  v_pay_status   text := 'pendiente';
  v_name         text;
  v_phone        text;
  v_phone_raw    text;
  v_address      text;
  v_email        text;
  v_ip           text;
  v_consent      text;
  v_policy       text;
  v_allergy      text;
  v_health       boolean;
  v_reservation  timestamptz;
  v_lines        jsonb := '[]'::jsonb;
  v_total        numeric(12,2) := 0;
  -- F-136: el servicio del pedido (solo en mesa y en las reservas).
  v_service      numeric(12,2) := 0;
  v_in_count     int := 0;
  v_out_count    int := 0;
  v_ids          uuid[];
  v_needs        numeric[];
  v_consumed     jsonb := '{}'::jsonb;
  v_defer        boolean := false;
  v_qty          numeric;
  v_ing          text;
  v_affected     text;
  v_move         jsonb;
  v_mod_err      text;
  v_bad          text;
  i              int;
  -- H15a · ubicación de entrega (opcional, detrás de module_mapa)
  v_location     jsonb;
  v_loc_info     jsonb;
  v_loc_lat      numeric;
  v_loc_lng      numeric;
  v_loc_source   text;
  v_loc_acc      numeric;
  -- 6.1 (22-oct) · a domicilio, el local más cercano (delivery_origin)
  v_origin       jsonb;
  -- H16 · cliente frecuente del local (opcional, detrás de module_clientes)
  v_loyalty      uuid;
  -- DR22 · tarifa de envío por distancia, o la que fija el admin
  v_fee          numeric(10,2) := 0;
  v_fee_source   text;
  v_fee_quote    jsonb;
  v_fee_raw      numeric;
  -- G02 · sucursal y canal, siempre del servidor
  v_branch       uuid;
  v_channel      text;
  -- G03 · el dueño puede todo; el personal, lo que digan sus permisos
  v_is_owner     boolean;
  -- 1.7 · formas de pago que el dueño enciende para la web
  v_pay_opts     jsonb;
  -- 3b · tarjeta en línea (PayPhone): solo la web, domicilio y para llevar
  v_online       boolean := false;
  -- 6.1 · pedido guiado: porciones unidas al plato, alergias por línea,
  -- especiales para reservas y mesas por sucursal
  v_items          jsonb := '[]'::jsonb;
  v_line_allergens boolean := false;
  v_tables         int;
  v_specials_min   int;
  -- 6.1 B · la cuenta de una reserva (el pedido nace en ella) y agregar
  -- platos a la cuenta que ya tiene pedido.
  v_res_account    uuid := public.try_uuid(nullif(current_setting('ojo.reservation_account', true), ''));
  v_preorder       boolean := coalesce(current_setting('ojo.reservation_preorder', true), '') = 'on';
  v_append_id      uuid := public.try_uuid(nullif(current_setting('ojo.append_order', true), ''));
  v_append         public.orders%rowtype;
  -- 6.4 (B6.1) · la transferencia del público sin captura: hasta cuándo
  -- puede subirla antes de que el pedido se anule solo.
  v_receipt_deadline timestamptz;
  -- F-85 · el rechazo de receipt_claim (null si el archivo sirve).
  v_claim          jsonb;
  -- F-247 · por qué la orden sin cobrar no admite más platos (null si sí).
  v_blocker        text;
  -- F-257 · el total que mostró «Cobrar» en «Nueva orden» y el que suma la base.
  v_expected       numeric;
  v_sum            numeric(12,2);
  -- D123 · el rechazo por el horario (null si se puede).
  v_hours          jsonb;
begin
  v_is_owner := public.is_admin();
  -- Desde G03, el personal con orders.create registra pedidos como el panel
  -- (sin límites de intentos ni consentimiento); su sucursal se valida abajo.
  v_is_admin := v_is_owner or public.has_permission('orders.create');

  -- ================= -2) Reserva por cuentas (6.1 B) ===================
  if v_append_id is not null then
    select * into v_append from public.orders where id = v_append_id for update;
    -- F-247 (28-oct): también la orden sin cobrar que no es de una reserva
    -- (el ticket de una mesa o para llevar; solo la manda append_order_items).
    -- Solo el personal, y las reglas viven solo en order_items_blocker: se
    -- vuelven a mirar aquí, con la fila ya bloqueada. La cuenta de una
    -- reserva sigue como antes, con su mensaje.
    if found and v_append.reservation_account_id is null then
      if not v_is_admin then
        return jsonb_build_object('ok', false, 'error', 'forbidden',
          'message', 'Solo el personal agrega platos.');
      end if;
      v_blocker := public.order_items_blocker(v_append);
      if v_blocker is not null then
        return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_blocker);
      end if;
    elsif not found or v_append.status = 'cancelada' or v_append.payment_status <> 'pendiente' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'A esta cuenta ya no se le pueden agregar platos: está cobrada o cancelada.');
    end if;
    v_res_account := v_append.reservation_account_id;
    -- Revisión de B (#11): desde aquí el pedido es el de la cuenta, también
    -- para los movimientos de inventario de lo que se agrega.
    v_order_id := v_append_id;
  end if;
  if v_res_account is not null and not exists (
       select 1 from public.reservation_accounts a
         join public.reservations r on r.id = a.reservation_id
        where a.id = v_res_account and r.status = 'abierta') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa reserva ya no está abierta.');
  end if;

  -- ================= -1) Idempotencia (DR42) ===========================
  -- Si el navegador reintenta con la misma clave, se devuelve el pedido
  -- que ya existe sin volver a descontar stock.
  v_client_ref := public.try_uuid(p_order->>'client_ref');
  if v_client_ref is not null then
    select id, total, receipt_deadline_at into v_existing from public.orders where client_ref = v_client_ref;
    if found then
      return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
        'items', (select count(*) from public.order_items where order_id = v_existing.id),
        'duplicate', true)
        || case when v_existing.receipt_deadline_at is not null
                then jsonb_build_object('receipt_deadline_at', v_existing.receipt_deadline_at) else '{}'::jsonb end;
    end if;
  end if;

  -- ================= 0) Límite de intentos (antes de cualquier trabajo) ==
  v_phone_raw := nullif(trim(coalesce(p_order->>'customer_phone', '')), '');
  v_phone := nullif(regexp_replace(coalesce(v_phone_raw, ''), '[^0-9]', '', 'g'), '');
  if not v_is_admin and v_res_account is null then
    v_ip := public.client_ip();
    if public.rate_limit_hit('order_ip_min', v_ip, 10, 60)
       or public.rate_limit_hit('order_ip_hour', v_ip, 40, 3600)
       or (v_phone is not null and public.rate_limit_hit('order_phone_hour', v_phone, 10, 3600))
       -- Red de seguridad global: aunque alguien invente cabeceras, el
       -- total de pedidos públicos por 10 minutos tiene tope.
       or public.rate_limit_hit('order_global', 'all', 120, 600) then
      return jsonb_build_object('ok', false, 'error', 'rate_limited',
        'message', 'Has hecho demasiados intentos seguidos. Espera un minuto y vuelve a intentar.');
    end if;
  end if;

  -- ================= 1) Validación de forma (sin casts) ================
  if p_order is null or jsonb_typeof(p_order) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los datos del pedido no tienen el formato esperado.');
  end if;

  v_order_type := p_order->>'order_type';
  if v_order_type is null or v_order_type not in ('restaurante','domicilio','reserva','para_llevar') then
    return jsonb_build_object('ok', false, 'error', 'invalid_order_type',
      'message', 'El tipo de pedido no es válido.');
  end if;

  v_payment := coalesce(p_order->>'payment_method', 'pendiente');
  if v_payment not in ('efectivo','tarjeta','transferencia','pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_payment_method',
      'message', 'El método de pago no es válido.');
  end if;
  -- 3b: la tarjeta en línea (PayPhone) se marca aparte, y solo con «tarjeta».
  v_online := coalesce(p_order->>'online_payment', 'false') = 'true';
  if v_online and v_payment <> 'tarjeta' then
    return jsonb_build_object('ok', false, 'error', 'invalid_payment_method',
      'message', 'El pago en línea es con tarjeta.');
  end if;
  -- 6.1 B: la cuenta de una reserva se paga en el local; la forma se elige
  -- al cobrarla (el anticipo va aparte, en «Pagos de la reserva»).
  if v_res_account is not null then
    v_payment := 'pendiente';
    v_online := false;
  end if;

  v_billing_type := coalesce(p_order->>'billing_type', 'consumidor_final');
  if v_billing_type not in ('consumidor_final','factura') then
    return jsonb_build_object('ok', false, 'error', 'invalid_billing_type',
      'message', 'El tipo de comprobante no es válido.');
  end if;

  v_name := nullif(trim(coalesce(p_order->>'customer_name', '')), '');
  if v_name is null then
    return jsonb_build_object('ok', false, 'error', 'missing_name',
      'message', 'Necesitamos un nombre para el pedido.');
  end if;

  -- ================= 1a) Consentimiento informado (LOPDP) ==============
  v_consent := nullif(trim(coalesce(p_order->>'consent_version', '')), '');
  if v_consent is not null and v_consent !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
    v_consent := null;
  end if;
  if not v_is_admin and v_consent is null then
    return jsonb_build_object('ok', false, 'error', 'missing_consent',
      'message', 'Para hacer el pedido necesitamos que aceptes la política de privacidad y los términos.');
  end if;
  -- La versión vigente vive en la base (seguridad-bd-6): una aceptación
  -- anterior no vale. D81 (F-339): una posterior tampoco, porque nunca se
  -- publicó; orders.consent_version guarda solo la versión vigente.
  select value #>> '{}' into v_policy from public.app_settings where key = 'privacy_version';
  if not v_is_admin and v_policy ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and v_consent <> v_policy then
    return jsonb_build_object('ok', false, 'error', 'consent_outdated',
      'message', case when v_consent < v_policy
                      then 'La política de privacidad cambió. Vuelve a aceptarla para continuar.'
                      else 'La versión de los términos que aceptaste no es la vigente. Recarga la página y vuelve a aceptarlos.' end);
  end if;

  v_allergy := nullif(trim(coalesce(p_order->>'allergy_notes', '')), '');
  v_health  := lower(coalesce(p_order->>'health_consent', 'false')) in ('true', 't', '1');
  if v_allergy is not null and not v_health then
    return jsonb_build_object('ok', false, 'error', 'missing_consent',
      'message', 'Para guardar tus alergias necesitamos tu autorización expresa: es un dato de salud.');
  end if;
  -- 6.5: las alergias marcadas en cada plato también son dato de salud.
  v_line_allergens := jsonb_typeof(p_items) = 'array' and exists (
    select 1 from jsonb_array_elements(p_items) it
     where jsonb_typeof(it) = 'object' and jsonb_typeof(it->'allergens') = 'array'
       and jsonb_array_length(it->'allergens') > 0);
  if v_line_allergens and not v_health then
    return jsonb_build_object('ok', false, 'error', 'missing_consent',
      'message', 'Para guardar las alergias de tus platos necesitamos tu autorización expresa: es un dato de salud.');
  end if;

  if char_length(v_name) > 120
     or char_length(coalesce(v_phone_raw, '')) > 30
     or char_length(coalesce(p_order->>'notes', '')) > 500
     or char_length(coalesce(v_allergy, '')) > 300
     or char_length(coalesce(p_order->>'address', '')) > 300
     or char_length(coalesce(p_order->>'delivery_reference', '')) > 300
     or char_length(coalesce(p_order->>'billing_name', '')) > 120
     or char_length(coalesce(p_order->>'billing_email', '')) > 254
     or char_length(coalesce(p_order->>'billing_address', '')) > 300
     or char_length(coalesce(p_order->>'payment_receipt_url', '')) > 500 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Alguno de los datos es demasiado largo.');
  end if;

  -- ================= 1b) Teléfono y dirección (regla B12) ===============
  -- El teléfono es la llave de los límites y el único contacto en domicilio
  -- y reserva: si viene, tiene de 7 a 15 dígitos; para esos dos tipos el
  -- público lo necesita sí o sí.
  if v_phone_raw is not null and (v_phone is null or char_length(v_phone) not between 7 and 15) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El teléfono debe tener entre 7 y 15 dígitos.');
  end if;
  v_address := nullif(trim(coalesce(p_order->>'address', '')), '');
  if v_order_type = 'domicilio' and v_address is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Necesitamos la dirección de entrega.');
  end if;

  -- ================= 1b-0) Sucursal y canal (G02) ======================
  -- Los pone el servidor. La web va a la sucursal predeterminada; el personal
  -- puede indicar otra sucursal abierta. El canal sale de quién registra el
  -- pedido: «web» si es el cliente; si es el personal, según el tipo.
  v_branch := public.default_branch_id();
  -- 6.1: el público también elige el local, entre las sucursales abiertas que
  -- reciben pedidos de la web (`web_orders`); el personal, cualquiera abierta.
  -- D117 (parte 20): al agregar platos, la sucursal es la de la orden (su
  -- stock y su servicio), diga lo que diga p_order.
  if v_append_id is not null or coalesce(p_order->>'branch_id', '') <> '' then
    select id into v_branch from public.branches
     where id = case when v_append_id is not null then v_append.branch_id
                     else public.try_uuid(p_order->>'branch_id') end
       and tenant_id = public.current_tenant_id() and status = 'active'
       and (v_is_admin or web_orders);
    if v_branch is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Esa sucursal no existe o no está abierta.');
    end if;
  end if;
  -- G03: el personal solo registra en las sucursales de su alcance.
  if v_is_admin and not v_is_owner and not public.has_permission('orders.create', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar pedidos en esa sucursal.');
  end if;
  v_channel := case
    when not v_is_admin then 'web'
    when v_order_type = 'para_llevar' then 'takeaway'
    when v_order_type = 'domicilio' then 'delivery'
    else 'dine_in'
  end;

  -- ================= 1b-bis) Ubicación de entrega (H15a) ================
  -- Opcional: solo en domicilio y con el mapa encendido (module_mapa, H14).
  -- Con el módulo apagado o sin `location`, se ignora: un navegador viejo
  -- o un pedido sin pin funcionan igual. La dirección en texto sigue siendo
  -- obligatoria. Se valida aquí, antes de reservar stock o escribir nada.
  if v_order_type = 'domicilio'
     and jsonb_typeof(p_order->'location') = 'object'
     and public.is_module_enabled('module_mapa') then
    v_location   := p_order->'location';
    v_loc_lat    := round(public.try_numeric(v_location->>'lat'), 4);
    v_loc_lng    := round(public.try_numeric(v_location->>'lng'), 4);
    v_loc_source := coalesce(nullif(v_location->>'source', ''), 'pin');
    v_loc_acc    := round(public.try_numeric(v_location->>'accuracy_m'));
    if v_loc_source not in ('gps', 'pin', 'search')
       or (v_location->>'accuracy_m' is not null
           and (v_loc_acc is null or v_loc_acc not between 0 and 10000)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_location',
        'message', 'No pudimos leer la ubicación del mapa. Vuelve a marcarla.');
    end if;
    v_loc_info := public.delivery_location_info(v_loc_lat, v_loc_lng);
    if not coalesce((v_loc_info->>'ok')::boolean, false) then
      return v_loc_info;
    end if;
    -- 6.1 (22-oct): el público recibe su domicilio del local abierto con
    -- pedidos de la web más cercano a su punto (lo elige la base; el local
    -- que mande se ignora); el personal, del suyo. La tarifa y la distancia
    -- se miden desde ese local.
    v_origin := public.delivery_origin(v_loc_lat, v_loc_lng, case when v_is_admin then v_branch end);
    if not v_is_admin and v_origin->>'branch_id' is not null then
      v_branch := (v_origin->>'branch_id')::uuid;
    end if;
  end if;

  -- F-135 (B9.3): con el mapa encendido y tramos de tarifa, el público manda
  -- su ubicación a domicilio (la web siempre la pide): sin ella no habría
  -- tarifa ni se miraría la zona de entrega. El personal sigue sin pin
  -- (pedido por teléfono, tarifa a mano).
  if v_order_type = 'domicilio' and not v_is_admin and v_loc_info is null
     and public.is_module_enabled('module_mapa')
     and public.delivery_fee_quote(null)->>'status' <> 'off' then
    return jsonb_build_object('ok', false, 'error', 'invalid_location',
      'message', 'Marca en el mapa dónde entregamos tu pedido.');
  end if;

  -- ================= 1b-bis-2) Tarifa de envío (DR22) ==================
  -- Con ubicación, la tarifa sale de los tramos de Configuración → Envíos
  -- según la distancia en línea recta al local que entrega (6.1: el más
  -- cercano, delivery_origin). Fuera del último
  -- tramo manda `delivery_fee_beyond`: se acuerda por WhatsApp (sin tarifa)
  -- o se rechaza. Sin ubicación, sin pin del local o sin tramos no hay
  -- tarifa y se acuerda por WhatsApp, como antes.
  if v_loc_info is not null then
    v_fee_quote := public.delivery_fee_quote((v_origin->>'distance_km')::numeric);
    if v_fee_quote->>'status' = 'quoted' then
      v_fee := (v_fee_quote->>'fee')::numeric;
      v_fee_source := 'tarifa';
    elsif v_fee_quote->>'status' = 'beyond' and v_fee_quote->>'mode' = 'reject'
          and not v_is_admin then
      return jsonb_build_object('ok', false, 'error', 'out_of_delivery_range',
        'message', 'Esa dirección está fuera de nuestra zona de entrega. Puedes retirar tu pedido en el local.');
    end if;
  end if;
  -- El admin puede fijar la tarifa a mano (pedido por teléfono, un acuerdo).
  if v_is_admin and v_order_type = 'domicilio'
     and jsonb_typeof(p_order->'delivery_fee') in ('number', 'string') then
    -- Se valida en un numeric sin límite antes de pasarlo al de dos decimales.
    v_fee_raw := round(public.try_numeric(p_order->>'delivery_fee'), 2);
    if v_fee_raw is null or v_fee_raw < 0 or v_fee_raw > 100 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La tarifa de envío va de 0 a 100 dólares.');
    end if;
    v_fee := v_fee_raw;
    v_fee_source := 'manual';
  end if;

  -- ================= 1b-ter) Cliente frecuente del local (H16) ===========
  -- Solo el admin vincula, solo con module_clientes encendido y solo si el
  -- miembro tiene vigente el consentimiento cliente_frecuente. Si no, se
  -- ignora: sin consentimiento no se vincula nada.
  if v_is_admin and public.is_module_enabled('module_clientes') then
    v_loyalty := public.try_uuid(p_order->>'loyalty_member_id');
    if v_loyalty is not null and not exists (
      select 1
      from public.customer_consents c
      join public.loyalty_members m on m.id = c.member_id
      where c.member_id = v_loyalty and c.purpose = 'cliente_frecuente'
        and c.withdrawn_at is null and m.withdrawn_at is null
    ) then
      v_loyalty := null;
    end if;
  end if;

  if v_billing_type = 'factura'
     and not public.is_valid_billing_id(p_order->>'billing_id') then
    return jsonb_build_object('ok', false, 'error', 'invalid_billing_id',
      'message', 'Para factura necesitamos una cédula (10 dígitos) o RUC (13 dígitos) válidos. Revisa los dígitos.');
  end if;

  -- El correo solo se pide (y se guarda) para la factura: minimización.
  v_email := case when v_billing_type = 'factura'
                  then nullif(trim(coalesce(p_order->>'billing_email', '')), '') end;
  if v_email is not null and v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El correo de facturación no es válido.');
  end if;

  if nullif(p_order->>'payment_receipt_url', '') is not null
     and not public.is_receipt_url(p_order->>'payment_receipt_url') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El comprobante no tiene una dirección válida.');
  end if;

  if v_order_type = 'reserva' then
    v_reservation := public.try_timestamptz(p_order->>'reservation_at');
    if v_append_id is null and (v_res_account is null or v_preorder)
       and (v_reservation is null or not isfinite(v_reservation)
       or v_reservation < now() - interval '5 minutes'
       or v_reservation > now() + interval '90 days') then
      return jsonb_build_object('ok', false, 'error', 'invalid_reservation',
        'message', 'La reserva necesita una fecha y hora futuras, dentro de los próximos 90 días.');
    end if;
    if public.try_int(p_order->>'people_count') is null
       or public.try_int(p_order->>'people_count') not between 1 and 50 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Indica para cuántas personas es la reserva (1 a 50).');
    end if;
  end if;

  -- El teléfono es el único contacto en domicilio y reserva: el público lo
  -- necesita sí o sí. Va después de validar la fecha de la reserva para que
  -- una reserva sin fecha siga respondiendo invalid_reservation.
  if not v_is_admin and v_order_type in ('domicilio', 'reserva') and v_phone is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Necesitamos un teléfono para contactarte por tu pedido.');
  end if;

  -- 6.1: cada sucursal tiene su número de mesas (antes, del 1 al 9 en todas).
  select table_count into v_tables from public.branches where id = v_branch;
  v_tables := coalesce(v_tables, 9);
  if v_order_type = 'restaurante'
     and nullif(p_order->>'table_number', '') is not null
     and (public.try_int(p_order->>'table_number') is null
          or public.try_int(p_order->>'table_number') not between 1 and v_tables) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('La mesa debe ser un número del 1 al %s.', v_tables));
  end if;

  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    if v_is_admin and v_order_type = 'reserva' then
      p_items := '[]'::jsonb;
    else
      return jsonb_build_object('ok', false, 'error', 'empty_cart',
        'message', 'El carrito está vacío.');
    end if;
  end if;

  if jsonb_array_length(p_items) > 50 then
    return jsonb_build_object('ok', false, 'error', 'too_many_items',
      'message', 'Máximo 50 productos distintos por pedido.');
  end if;

  select string_agg(coalesce(it->>'menu_item_id', '(vacío)'), ', ')
    into v_bad
  from jsonb_array_elements(p_items) it
  where jsonb_typeof(it) <> 'object'
     or public.try_uuid(it->>'menu_item_id') is null;
  if v_bad is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Alguno de los productos ya no está disponible. Actualiza la carta.');
  end if;

  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where public.try_int(coalesce(it->>'quantity', '1')) is null
       or public.try_int(coalesce(it->>'quantity', '1')) not between 1 and 99
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_quantity',
      'message', 'La cantidad de cada producto debe estar entre 1 y 99.');
  end if;

  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where char_length(coalesce(it->>'notes', '')) > 300
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las notas de cada producto no pueden pasar de 300 caracteres.');
  end if;

  -- ================= 1b-quinquies) Pedido guiado (6.1 y 6.5) ===========
  -- Las alergias de cada plato: solo claves de las 12, mirando el texto antes
  -- de castear (regla de docs/00).
  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where (jsonb_typeof(it->'allergens') is not null
           and jsonb_typeof(it->'allergens') not in ('array', 'null'))
       or (jsonb_typeof(it->'allergens') = 'array' and (
             jsonb_array_length(it->'allergens') > 12
          or exists (select 1 from jsonb_array_elements(it->'allergens') a
                      where jsonb_typeof(a) <> 'string'
                         or not exists (
                              select 1 from pg_enum e
                                join pg_type t on t.oid = e.enumtypid
                               where t.typname = 'allergen'
                                 and t.typnamespace = 'public'::regnamespace
                                 and e.enumlabel = a #>> '{}'))))
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Alguna alergia marcada no es válida.');
  end if;

  -- «Agrégale»: de 1 a 10 productos por plato, cada uno de 1 a 10 por unidad.
  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where (jsonb_typeof(it->'addons') is not null
           and jsonb_typeof(it->'addons') not in ('array', 'null'))
       or (jsonb_typeof(it->'addons') = 'array' and (
             jsonb_array_length(it->'addons') > 10
          or exists (select 1 from jsonb_array_elements(it->'addons') a
                      where jsonb_typeof(a) <> 'object'
                         or public.try_uuid(a->>'menu_item_id') is null
                         or public.try_int(coalesce(a->>'quantity', '1')) is null
                         or public.try_int(coalesce(a->>'quantity', '1')) not between 1 and 10)))
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Algo que agregaste a un plato ya no está disponible. Actualiza la carta.');
  end if;
  -- Cada porción: activa, de una categoría de «Agrégale», con precio y sin variantes.
  if exists (
    select 1
      from jsonb_array_elements(p_items) it
      cross join jsonb_array_elements(
        case when jsonb_typeof(it->'addons') = 'array' then it->'addons' else '[]'::jsonb end) a
      left join public.menu_items m on m.id = (a->>'menu_item_id')::uuid
      left join public.menu_categories c on c.key = m.category
     where m.id is null or not m.is_active or not coalesce(c.is_addon, false)
        or coalesce(m.price, 0) <= 0 or jsonb_array_length(coalesce(m.variants, '[]'::jsonb)) > 0
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Algo que agregaste a un plato ya no está disponible. Actualiza la carta.');
  end if;

  -- Las líneas que se cobran: cada plato seguido de sus porciones. Cada porción
  -- lleva el índice de su plato (`parent_idx`) y su cantidad por la del plato.
  select coalesce(jsonb_agg(x.line order by x.idx), '[]'::jsonb) into v_items
  from (
    select i.idx * 1000 as idx, (i.it - 'addons') || jsonb_build_object('idx', i.idx * 1000) as line
      from jsonb_array_elements(p_items) with ordinality as i(it, idx)
    union all
    select i.idx * 1000 + a.sub as idx,
           jsonb_build_object(
             'menu_item_id', a.ad->>'menu_item_id',
             'quantity', coalesce(public.try_int(i.it->>'quantity'), 1)
                         * coalesce(public.try_int(a.ad->>'quantity'), 1),
             'combo', false, 'modifiers', '[]'::jsonb,
             'idx', i.idx * 1000 + a.sub, 'parent_idx', i.idx * 1000) as line
      from jsonb_array_elements(p_items) with ordinality as i(it, idx)
      cross join jsonb_array_elements(
        case when jsonb_typeof(i.it->'addons') = 'array' then i.it->'addons' else '[]'::jsonb end
      ) with ordinality as a(ad, sub)
  ) x;
  if jsonb_array_length(v_items) > 50 then
    return jsonb_build_object('ok', false, 'error', 'too_many_items',
      'message', 'Máximo 50 productos por pedido, contando lo que agregaste a cada plato.');
  end if;
  if exists (select 1 from jsonb_array_elements(v_items) it
              where (it->>'quantity')::int not between 1 and 99) then
    return jsonb_build_object('ok', false, 'error', 'invalid_quantity',
      'message', 'Lo que agregaste a un plato, por la cantidad de platos, no puede pasar de 99.');
  end if;

  -- Un especial para reservas solo se vende en una reserva grande (desde
  -- `reservation_specials_min_people`, 20 por defecto), salvo que el plato
  -- diga «también en la carta normal» (`also_regular`). Decisión del dueño, 21-oct.
  select public.try_int(value #>> '{}') into v_specials_min
    from public.app_settings where key = 'reservation_specials_min_people';
  v_specials_min := coalesce(v_specials_min, 20);
  select string_agg(distinct m.name, ', ') into v_bad
    from jsonb_array_elements(v_items) it
    join public.menu_items m on m.id = (it->>'menu_item_id')::uuid
    join public.menu_categories c on c.key = m.category
   where c.reservation_only and not m.also_regular
     and not (v_order_type = 'reserva'
              and coalesce(public.try_int(p_order->>'people_count'), 0) >= v_specials_min);
  if v_bad is not null then
    return jsonb_build_object('ok', false, 'error', 'item_not_available',
      'message', format('%s es solo para reservas de %s personas o más.', v_bad, v_specials_min));
  end if;

  -- H28: los cambios de ingredientes de cada línea (quitar, agregar, extra)
  -- solo con el módulo encendido y validados contra los componentes del plato.
  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where (case when jsonb_typeof(it->'modifiers') = 'array' then jsonb_array_length(it->'modifiers') else 0 end) > 0
  ) then
    if not public.is_module_enabled('module_personalizacion') then
      return jsonb_build_object('ok', false, 'error', 'invalid_modifier',
        'message', 'La personalización de platos no está disponible por ahora.');
    end if;
    select string_agg(x.e, ' ') into v_mod_err
      from (select public.order_item_modifiers_error((it->>'menu_item_id')::uuid, it->'modifiers') as e
              from jsonb_array_elements(p_items) it
             where (case when jsonb_typeof(it->'modifiers') = 'array' then jsonb_array_length(it->'modifiers') else 0 end) > 0) x
     where x.e is not null;
    if v_mod_err is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_modifier', 'message', v_mod_err);
    end if;
  end if;

  -- ================= 1b-quater) Formas de pago del público (1.7) ========
  -- La web ofrece solo lo que el local puede cobrar: la tarjeta con el
  -- datáfono del local (en la mesa o al retirar), el efectivo en la mesa y,
  -- si el dueño los enciende, el efectivo al retirar o contra entrega; el
  -- domicilio y la reserva se pagan por transferencia. El dueño y el
  -- personal registran cualquier forma (pedidos por teléfono, cobro en
  -- caja). Va después de validar el carrito y antes de reservar stock o
  -- escribir nada. Sin casts: se compara el texto que arma
  -- get_payment_options().
  -- 3b: la tarjeta en línea la paga el cliente en PayPhone; el panel no la usa.
  if v_online and v_is_admin then
    return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
      'message', 'La tarjeta en línea es solo para los pedidos de la web.');
  end if;
  if not v_is_admin and v_res_account is null then
    v_pay_opts := public.get_payment_options();
    -- D82 (F-349): la transferencia del público va a la cuenta guardada en
    -- Configuración → Pagos; sin ella, la web no la ofrece y aquí se rechaza.
    if v_payment = 'transferencia' and (v_pay_opts->>'transfer') is distinct from 'true' then
      return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
        'message', case when v_order_type = 'reserva'
                        then 'Por ahora no recibimos reservas por la web: falta la cuenta para el anticipo. Escríbenos por WhatsApp.'
                        else 'Por ahora no recibimos transferencias por la web: elige otra forma de pago o escríbenos por WhatsApp.' end);
    end if;
    if not (
      (v_order_type = 'restaurante'
        and (v_payment in ('efectivo', 'transferencia')
             or (v_payment = 'tarjeta' and not v_online and v_pay_opts->>'card_on_site' = 'true')))
      or (v_order_type = 'para_llevar'
        and (v_payment = 'transferencia'
             or (v_payment = 'tarjeta' and not v_online and v_pay_opts->>'card_on_site' = 'true')
             or (v_payment = 'tarjeta' and v_online and v_pay_opts->>'card_online' = 'true')
             or (v_payment = 'efectivo' and v_pay_opts->>'cash_on_pickup' = 'true')))
      or (v_order_type = 'domicilio'
        and (v_payment = 'transferencia'
             or (v_payment = 'efectivo' and v_pay_opts->>'cash_on_delivery' = 'true')
             or (v_payment = 'tarjeta' and v_online and v_pay_opts->>'card_online' = 'true')))
      -- La reserva paga el total por transferencia hasta que llegue el
      -- anticipo del 50 % (fila 4.3 del plan de la fase 2).
      or (v_order_type = 'reserva' and v_payment = 'transferencia')
    ) then
      return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
        'message', case
          when v_payment = 'pendiente' then 'Elige cómo vas a pagar tu pedido.'
          when v_order_type = 'reserva' then 'Las reservas se pagan por transferencia.'
          else 'Esa forma de pago no está disponible para este tipo de pedido. Elige otra.'
        end);
    end if;
    -- 6.4 (B6.1): la transferencia puede llegar sin su comprobante. El
    -- pedido se crea y el cliente sube la captura después (en el
    -- seguimiento, con attach_order_receipt): sin ella la cocina no lo
    -- empieza (order_status_guard) y, al vencer el plazo de Configuración
    -- (2 horas; 24 si es una reserva), cancel_expired_unpaid lo anula y
    -- devuelve el stock. Con comprobante, como antes: queda «pendiente»
    -- hasta que el personal lo verifica (docs/03).
    if v_payment = 'transferencia' and nullif(p_order->>'payment_receipt_url', '') is null then
      v_receipt_deadline := now() + make_interval(hours => public.receipt_deadline_hours(
        case when v_order_type = 'reserva' then 'reservation' else 'order' end));
    end if;
  end if;

  -- ================= 1c) Tope de pedidos sin pagar por teléfono =========
  if not v_is_admin and v_phone is not null and v_res_account is null then
    if (select count(*) from public.orders
         where regexp_replace(coalesce(customer_phone, ''), '[^0-9]', '', 'g') = v_phone
           and payment_status = 'pendiente'
           and status in ('nueva', 'preparando', 'motorizado')
           and created_at > now() - interval '24 hours') >= 5 then
      return jsonb_build_object('ok', false, 'error', 'too_many_unpaid',
        'message', 'Ya tienes varios pedidos pendientes de pago con este teléfono. Escríbenos y te ayudamos.');
    end if;
  end if;

  -- ================= 2) Estado: lo fija el servidor ====================
  -- F-247: al agregar a una orden (ojo.append_order) no se toma nada de
  -- p_order: el estado y el cobro siguen siendo los de la orden.
  if v_is_admin and v_res_account is null and v_append_id is null then
    if p_order->>'status' in ('nueva','preparando','motorizado','retirada','entregado') then
      v_status := p_order->>'status';
    end if;
    -- F-129 (B9.3): «reembolsada» solo sale de una devolución en dos pasos
    -- (request_refund y decide_refund, R3): al registrar, pendiente o pagada.
    if p_order->>'payment_status' in ('pendiente','pagada') then
      v_pay_status := p_order->>'payment_status';
    end if;
    -- F-129: registrarlo cobrado pide cómo se pagó; si no, ningún turno de
    -- caja ni la factura sabrían de ese dinero.
    if v_pay_status = 'pagada' and v_payment not in ('efectivo', 'tarjeta', 'transferencia') then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Para registrar un pedido cobrado, elige cómo se pagó: efectivo, tarjeta o transferencia.');
    end if;
    -- G03: registrar un cobro pide payments.confirm en la sucursal.
    if v_pay_status <> 'pendiente' and not v_is_owner
       and not public.has_permission('payments.confirm', v_branch) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'No tienes permiso para registrar cobros en esta sucursal.');
    end if;
    -- G05: con turnos de caja, el cobro en efectivo del personal entra en su
    -- turno abierto de esa sucursal (el trigger orders_cash_session lo enlaza).
    if v_pay_status = 'pagada' and v_payment = 'efectivo' and not v_is_owner
       and public.is_module_enabled('module_caja')
       and not exists (select 1 from public.cash_sessions
                        where opened_by = auth.uid() and status = 'open' and branch_id = v_branch) then
      return jsonb_build_object('ok', false, 'error', 'cash_session_required',
        'message', 'Abre tu turno de caja en esta sucursal antes de cobrar en efectivo.');
    end if;
  end if;

  -- ================= 3) Precios desde la base ==========================
  with raw as (
    select
      (it->>'menu_item_id')::uuid                             as menu_item_id,
      coalesce(nullif(it->>'variant_key', ''), nullif(it->>'variant_label', '')) as variant_key,
      coalesce(public.try_int(it->>'quantity'), 1)            as quantity,
      (lower(coalesce(it->>'combo', 'false')) in ('true', 't', '1')) as combo,
      nullif(trim(coalesce(it->>'notes', '')), '')            as notes,
      case when jsonb_typeof(it->'modifiers') = 'array' then it->'modifiers' else '[]'::jsonb end as modifiers,
      public.try_int(it->>'idx')                              as idx,
      public.try_int(it->>'parent_idx')                       as parent_idx,
      case when jsonb_typeof(it->'allergens') = 'array' then it->'allergens' else '[]'::jsonb end as allergens
    from jsonb_array_elements(v_items) it
  ),
  resolved as (
    select
      jsonb_build_object(
        'id',            gen_random_uuid(),
        'menu_item_id',  r.menu_item_id,
        'name',          m.name || case when r.combo then ' (Combo)' else '' end,
        'variant_label', v.label,
        'variant_key',   v.key,
        'quantity',      r.quantity,
        'unit_price',    u.unit_price,
        'subtotal',      round(u.unit_price * r.quantity, 2),
        'combo',         r.combo,
        'notes',         r.notes,
        'modifiers',     mo.list,
        'modifiers_label', mo.label,
        'idx',           r.idx,
        'parent_idx',    r.parent_idx,
        'allergens',     r.allergens
      ) as line,
      round(u.unit_price * r.quantity, 2) as subtotal
    from raw r
    join public.menu_items m on m.id = r.menu_item_id and m.is_active
    left join lateral (
      select e->>'key' as key, e->>'label' as label, (e->>'price')::numeric as price
      from jsonb_array_elements(coalesce(m.variants, '[]'::jsonb)) e
      where r.variant_key is not null
        and (e->>'key' = r.variant_key or e->>'label' = r.variant_key)
      limit 1
    ) v on true
    -- H28: los cambios de ingredientes ya validados, con su precio y su insumo.
    cross join lateral (
      select coalesce(jsonb_agg(jsonb_build_object(
               'component_id', c.id, 'name', c.name, 'action', md->>'action',
               'price_delta', case when md->>'action' in ('add', 'extra') then c.extra_price else 0 end,
               'inventory_item_id', c.inventory_item_id,
               'quantity_delta', case when c.inventory_item_id is null then 0
                                      when md->>'action' = 'remove' then -c.quantity_needed
                                      else c.quantity_needed end)
               order by c.sort_order, md->>'action'), '[]'::jsonb) as list,
             coalesce(sum(case when md->>'action' in ('add', 'extra') then c.extra_price else 0 end), 0) as extra,
             left(string_agg(case md->>'action'
                               when 'remove' then 'sin ' || c.name
                               when 'extra' then 'extra ' || c.name
                               else '+ ' || c.name end, ' · ' order by c.sort_order, md->>'action'), 300) as label
        from jsonb_array_elements(r.modifiers) md
        join public.menu_item_components c
          on c.id = public.try_uuid(md->>'component_id') and c.menu_item_id = r.menu_item_id
    ) mo
    cross join lateral (
      select round(
        coalesce(v.price, m.price, 0)
        + case when r.combo then coalesce(m.combo_extra_price, 0) else 0 end
        + mo.extra
      , 2) as unit_price
    ) u
    where u.unit_price > 0
  )
  select coalesce(jsonb_agg(line), '[]'::jsonb), coalesce(sum(subtotal), 0)
    into v_lines, v_total
  from resolved;

  v_in_count  := jsonb_array_length(v_items);
  v_out_count := jsonb_array_length(v_lines);
  if v_out_count <> v_in_count then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Alguno de los productos ya no está disponible. Actualiza la carta.');
  end if;

  if v_total <= 0 and not (v_is_admin and v_order_type = 'reserva') then
    return jsonb_build_object('ok', false, 'error', 'invalid_total',
      'message', 'No pudimos calcular el total del pedido.');
  end if;
  -- F-136: el servicio, sobre la base sin IVA de las líneas (la cuenta que
  -- recibe platos lleva el de su tipo).
  if v_append_id is not null then
    -- F-261 (D74): al agregar, el servicio es el de TODAS las líneas de la
    -- orden, con un solo redondeo, como si se hubieran pedido de una vez.
    -- v_service queda como la diferencia con el que ya tenía: la escritura
    -- de la sección 5 la suma y la orden queda con el servicio de todo.
    v_service := public.order_lines_service(v_branch, coalesce(v_append.order_type::text, v_order_type),
                   (select coalesce(jsonb_agg(jsonb_build_object('menu_item_id', oi.menu_item_id,
                                                                 'quantity', oi.quantity,
                                                                 'subtotal', oi.subtotal)), '[]'::jsonb)
                      from public.order_items oi where oi.order_id = v_append_id) || v_lines)
                 - v_append.service_charge;
  else
    v_service := public.order_lines_service(v_branch, v_order_type, v_lines);
  end if;
  -- F-257 (D74): «Nueva orden» → «Cobrar» manda expected_total, el total que
  -- mostró el cuadro (con el servicio que calculó quote_service_charge). Si
  -- la base suma otra cosa, no se crea cobrado un pedido por un monto que
  -- nadie vio. Solo el pedido que el panel registra cobrado; la web, la API
  -- y lo que no llega cobrado, como antes. Antes de reservar stock o escribir.
  if v_is_admin and v_append_id is null and v_res_account is null and v_pay_status = 'pagada'
     and coalesce(jsonb_typeof(p_order->'expected_total'), 'null') <> 'null' then
    v_expected := public.try_numeric(p_order->>'expected_total');
    if v_expected is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'El total del cobro no tiene el formato esperado.');
    end if;
    v_sum := v_total + v_fee + v_service;
    if round(v_expected, 2) <> v_sum then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'El total cambió mientras cobrabas: ahora suma '
          || case when v_sum = trunc(v_sum) then trunc(v_sum)::text
                  else replace(to_char(v_sum, 'FM999999990.00'), '.', ',') end
          || ' USD. Revísalo y vuelve a cobrar.');
    end if;
  end if;

  -- ================= 3b) Comprobante por encima del tope (3.3) ==========
  -- A consumidor final se factura hasta el tope de la configuración vigente
  -- (sri_final_consumer_cap, 50 USD por defecto; docs/22 §2.4). El público
  -- elige el comprobante al pedir y, con Facturación encendida, por encima
  -- del tope da su cédula o RUC: con PayPhone (3b) nadie confirma el cobro a
  -- mano. El panel, solo cuando el pedido llega cobrado (cobra en caja); si
  -- no, lo pide confirm_payment al cobrar. Se mide el importe que sumaría la
  -- factura (sri_invoice_amount sobre las líneas ya calculadas y la tarifa de
  -- envío: el IVA por línea y el recargo de servicio), el mismo de
  -- confirm_payment y prepare_invoice (revisión de P2, P2-06). Desde F-18
  -- no hay excepción para la semilla de demostración. Antes de reservar
  -- stock o escribir nada.
  if v_billing_type = 'consumidor_final' and v_res_account is null
     and (not v_is_admin or v_pay_status = 'pagada')
     and public.is_module_enabled('module_facturacion') then
    if public.sri_buyer_required(v_branch, public.sri_invoice_amount(v_branch, v_lines, v_fee) + v_service) then
      return public.billing_required_response(v_branch, not v_is_admin);
    end if;
  end if;

  -- ================= 3b-bis) El horario de la sucursal (D123) ===========
  -- El público pide solo dentro del horario de Configuración → Negocio, en
  -- hora de Quito, en la sucursal que lo atiende (a domicilio, la que eligió
  -- delivery_origin). Una reserva se juzga por la hora reservada, no por la
  -- hora en que se hace. El dueño y el personal no se frenan (la venta del
  -- cierre, el pedido que tomaron por teléfono; el panel avisa), ni las
  -- cuentas de una reserva (create_reservation ya juzgó su hora) ni lo que se
  -- agrega a una orden. Sin horario cargado no se frena nada
  -- (branch_hours_state). Después de las demás validaciones y antes de la
  -- captura y del stock: un pedido fuera del horario no toma la captura ni
  -- toca el inventario.
  if not v_is_admin and v_res_account is null and v_append_id is null then
    v_hours := public.order_hours_check(v_branch,
      case when v_order_type = 'reserva' then v_reservation else now() end,
      v_order_type = 'reserva');
    if v_hours is not null then
      return v_hours;
    end if;
  end if;

  -- ================= 3c) La captura que llega al crear (F-85) ===========
  -- La regla de attach_order_receipt: el archivo existe en payment-receipts,
  -- es de la última hora (receipt_claim, que turna por archivo a quien lo
  -- liga) y no está en otro pedido ni pago (receipt_in_use). Va después de
  -- las demás validaciones y antes de reservar stock o escribir nada.
  if nullif(p_order->>'payment_receipt_url', '') is not null then
    v_claim := public.receipt_claim(p_order->>'payment_receipt_url');
    if v_claim is not null then
      return v_claim;
    end if;
    -- Un reintento con la misma clave (DR42) que llegó a la vez esperó el
    -- candado: su pedido ya existe y lo devuelve el manejador de la carrera
    -- de abajo (unique_violation), como sin captura.
    if v_client_ref is not null
       and exists (select 1 from public.orders where client_ref = v_client_ref) then
      raise unique_violation using message = 'create_order: la misma clave ya creó su pedido (F-85)';
    end if;
    if public.receipt_in_use(p_order->>'payment_receipt_url') then
      return jsonb_build_object('ok', false, 'error', 'in_use',
        'message', 'Esa captura ya está en otro pedido: sube la de este pedido.');
    end if;
  end if;

  -- ================= 4) Reserva de stock (solo platos con receta) ======
  with raw as (
    select (it->>'menu_item_id')::uuid as menu_item_id,
           coalesce(public.try_int(it->>'quantity'), 1) as quantity,
           case when jsonb_typeof(it->'modifiers') = 'array' then it->'modifiers' else '[]'::jsonb end as modifiers,
           coalesce(nullif(it->>'variant_key', ''), nullif(it->>'variant_label', '')) as variant_ref,
           (lower(coalesce(it->>'combo', 'false')) in ('true', 't', '1')) as combo
    from jsonb_array_elements(v_items) it
  ),
  needs as (
    -- F-133: la receta de su variante (si no tiene, la del plato) y, en
    -- combo, lo que agrega el combo.
    select rc.inventory_item_id as iid, rc.quantity_needed * r.quantity as needed
      from raw r
      cross join lateral public.recipe_lines_for(
        r.menu_item_id, public.menu_variant_key(r.menu_item_id, r.variant_ref, null), r.combo) rc
    union all
    -- H28: lo que agrega o quita cada cambio de ingrediente, por componente.
    select c.inventory_item_id,
           case when md->>'action' = 'remove' then -c.quantity_needed else c.quantity_needed end * r.quantity
      from raw r
      cross join jsonb_array_elements(r.modifiers) md
      join public.menu_item_components c
        on c.id = public.try_uuid(md->>'component_id') and c.menu_item_id = r.menu_item_id
     where c.inventory_item_id is not null and c.quantity_needed > 0
  )
  select array_agg(iid order by iid), array_agg(needed order by iid)
    into v_ids, v_needs
  from (
    select iid, round(sum(needed), 3) as needed
      from needs
     group by iid
    having sum(needed) > 0
  ) n;

  -- 4.4: una reserva no aparta sus ingredientes al reservarse (puede ser
  -- para dentro de semanas): se descuentan cuando la cocina la empieza, el
  -- día de la reserva (order_status_guard v3).
  v_defer := v_order_type = 'reserva' and coalesce(array_length(v_ids, 1), 0) > 0
             and (v_append_id is null or (v_append.stock_deferred and v_append.stock_consumed is null));
  if not v_defer and v_ids is not null and array_length(v_ids, 1) > 0 then
    perform 1 from public.inventory_items where id = any(v_ids) order by id for update;

    for i in 1 .. array_length(v_ids, 1) loop
      -- D117: el stock de la sucursal del pedido (la receta es la misma en todas).
      select public.inventory_branch_quantity(id, v_branch), name into v_qty, v_ing
        from public.inventory_items where id = v_ids[i];

      if v_qty is null then
        return jsonb_build_object('ok', false, 'error', 'invalid_items',
          'message', 'Un ingrediente de tu pedido ya no existe en el inventario.');
      end if;

      if v_qty < v_needs[i] then
        select string_agg(distinct m.name, ', ')
          into v_affected
        from jsonb_array_elements(v_items) it
        join public.recipes rc on rc.menu_item_id = (it->>'menu_item_id')::uuid
        join public.menu_items m on m.id = rc.menu_item_id
        where rc.inventory_item_id = v_ids[i];

        return jsonb_build_object(
          'ok', false, 'error', 'out_of_stock',
          'item', v_affected, 'ingredient', v_ing,
          'available', v_qty, 'needed', v_needs[i],
          'message', 'Hace un momento alguien pidió lo que tú querías. Se nos acabó '
                     || coalesce(v_affected, v_ing)
                     || '. Lo sentimos mucho, por favor elige otra cosa.'
        );
      end if;
    end loop;

    -- H34: cada descuento es un movimiento de venta al costo promedio vigente.
    for i in 1 .. array_length(v_ids, 1) loop
      v_move := public.inventory_apply(v_ids[i], 'venta', -v_needs[i], null, v_order_id, null, null, now(), v_branch);
      if coalesce(v_move->>'ok', 'false') <> 'true' then
        return v_move;
      end if;
    end loop;

    select coalesce(jsonb_object_agg(t.id::text, t.n), '{}'::jsonb)
      into v_consumed
    from unnest(v_ids, v_needs) as t(id, n);
  end if;

  -- ================= 5) Escritura =====================================
  if v_append_id is not null then
    v_order_id := v_append_id;
    update public.orders
       set subtotal = subtotal + v_total,
           service_charge = service_charge + v_service,
           total = total + v_total + v_service,
           stock_consumed = case when v_consumed = '{}'::jsonb then stock_consumed
                                 else (select coalesce(jsonb_object_agg(k, round(
                                         coalesce((stock_consumed->>k)::numeric, 0)
                                         + coalesce((v_consumed->>k)::numeric, 0), 3)), '{}'::jsonb)
                                         from (select jsonb_object_keys(coalesce(stock_consumed, '{}'::jsonb)) as k
                                               union select jsonb_object_keys(v_consumed)) ks) end,
           status = case when status = 'entregado' then 'preparando'::public.order_status else status end,
           -- F-248: una línea con alergias deja la fecha del permiso de salud
           -- (si la orden no la tenía): al retirarla, la conservación y
           -- «Borrar mi cuenta» borran también estas alergias.
           health_consent_at = coalesce(health_consent_at, case when v_line_allergens then now() end)
     where id = v_append_id;
    insert into public.order_events (order_id, event, actor, note, total)
    values (v_append_id, 'ajuste', v_uid,
            left(format('Agregado en el local: %s plato(s) por %s', v_out_count, v_total), 300), v_total);
  else
  insert into public.orders (
    id, client_ref, customer_name, customer_phone, customer_id, created_by,
    order_type, status, payment_status, payment_method, paid_at, paid_by,
    subtotal, total, delivery_fee, delivery_fee_source, branch_id, channel, notes,
    reservation_at, people_count, table_number,
    address, delivery_reference,
    billing_type, billing_name, billing_id, billing_email, billing_address,
    payment_receipt_url, stock_consumed, stock_deferred,
    consent_version, consent_at, allergy_notes, health_consent_at, loyalty_member_id,
    online_payment, reservation_account_id, receipt_deadline_at, service_charge
  ) values (
    v_order_id,
    v_client_ref,
    v_name,
    v_phone,
    -- H11a: un pedido que registra el admin no es suyo; queda sin cliente
    -- y con el admin como creador (canal «local»).
    case when v_is_admin then null else v_uid end,
    case when v_is_admin then v_uid end,
    v_order_type::public.order_type,
    v_status::public.order_status,
    v_pay_status::public.payment_status,
    v_payment::public.payment_method,
    case when v_pay_status = 'pagada' then now() end,
    case when v_pay_status = 'pagada' then v_uid end,
    v_total,
    v_total + v_fee + v_service,
    v_fee,
    v_fee_source,
    v_branch,
    v_channel,
    nullif(trim(coalesce(p_order->>'notes', '')), ''),
    case when v_order_type = 'reserva' then v_reservation end,
    case when v_order_type = 'reserva' then public.try_int(p_order->>'people_count') end,
    case when v_order_type = 'restaurante' then nullif(public.try_int(p_order->>'table_number'), 0)::smallint end,
    case when v_order_type = 'domicilio' then v_address end,
    case when v_order_type = 'domicilio' then nullif(trim(coalesce(p_order->>'delivery_reference', '')), '') end,
    v_billing_type::public.billing_type,
    nullif(trim(coalesce(p_order->>'billing_name', '')), ''),
    case when v_billing_type = 'factura' then p_order->>'billing_id' end,
    v_email,
    case when v_billing_type = 'factura' then nullif(trim(coalesce(p_order->>'billing_address', '')), '') end,
    nullif(p_order->>'payment_receipt_url', ''),
    case when v_consumed = '{}'::jsonb then null else v_consumed end,
    v_defer,
    v_consent,
    case when v_consent is not null then now() end,
    v_allergy,
    case when v_allergy is not null or v_line_allergens then now() end,
    v_loyalty,
    v_online,
    v_res_account,
    v_receipt_deadline,
    v_service
  );
  end if;

  insert into public.order_items (
    id, order_id, menu_item_id, name, variant_label, variant_key, quantity, unit_price, subtotal, combo, notes, modifiers_label,
    parent_item_id, allergens, preordered
  )
  select
    (l->>'id')::uuid,
    v_order_id,
    (l->>'menu_item_id')::uuid,
    l->>'name',
    l->>'variant_label',
    l->>'variant_key',
    (l->>'quantity')::int,
    (l->>'unit_price')::numeric,
    (l->>'subtotal')::numeric,
    (l->>'combo')::boolean,
    l->>'notes',
    l->>'modifiers_label',
    (select (p->>'id')::uuid from jsonb_array_elements(v_lines) p
      where l->>'parent_idx' is not null and p->>'idx' = l->>'parent_idx'),
    array(select jsonb_array_elements_text(coalesce(l->'allergens', '[]'::jsonb)))::public.allergen[],
    v_preorder and v_append_id is null
  from jsonb_array_elements(v_lines) l
  order by (l->>'idx')::int;

  -- H28: los cambios de cada línea, con el nombre y el precio congelados.
  insert into public.order_item_modifiers (order_item_id, component_id, name, action, price_delta, inventory_item_id, quantity_delta)
  select (l->>'id')::uuid, public.try_uuid(md->>'component_id'), md->>'name', md->>'action',
         (md->>'price_delta')::numeric, public.try_uuid(md->>'inventory_item_id'), (md->>'quantity_delta')::numeric
    from jsonb_array_elements(v_lines) l
    cross join jsonb_array_elements(coalesce(l->'modifiers', '[]'::jsonb)) md;

  -- H15a: la ubicación validada arriba (coordenadas ya redondeadas a ~11 m).
  if v_loc_info is not null then
    insert into public.order_delivery (order_id, lat, lng, source, accuracy_m, zone_id, cell_id, distance_km)
    values (v_order_id, v_loc_lat, v_loc_lng, v_loc_source, v_loc_acc::int,
            (v_loc_info->>'zone_id')::uuid, v_loc_info->>'cell_id',
            (v_origin->>'distance_km')::numeric);
  end if;

  if v_append_id is not null then
    return jsonb_build_object('ok', true, 'order_id', v_order_id,
      'total', (select total from public.orders where id = v_order_id),
      'added', v_total, 'items', v_out_count, 'appended', true);
  end if;
  -- 6.4: con la transferencia sin captura, hasta cuándo puede subirla.
  return jsonb_build_object('ok', true, 'order_id', v_order_id, 'total', v_total + v_fee + v_service,
    'delivery_fee', v_fee, 'service_charge', v_service, 'items', v_out_count)
    || case when v_receipt_deadline is not null
            then jsonb_build_object('receipt_deadline_at', v_receipt_deadline) else '{}'::jsonb end;

exception
  when unique_violation then
    -- Dos reintentos a la vez con la misma clave: el segundo devuelve el
    -- pedido que ganó la carrera (el stock ya se descontó una sola vez).
    if v_client_ref is not null then
      select id, total, receipt_deadline_at into v_existing from public.orders where client_ref = v_client_ref;
      if found then
        return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
          'items', (select count(*) from public.order_items where order_id = v_existing.id),
          'duplicate', true)
          || case when v_existing.receipt_deadline_at is not null
                  then jsonb_build_object('receipt_deadline_at', v_existing.receipt_deadline_at) else '{}'::jsonb end;
      end if;
    end if;
    raise warning 'create_order falló: % / %', sqlstate, sqlerrm;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No pudimos procesar el pedido. Intenta de nuevo en un momento.');
  when others then
    raise warning 'create_order falló: % / %', sqlstate, sqlerrm;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No pudimos procesar el pedido. Intenta de nuevo en un momento.');
end;
$fn$;
revoke all on function public.create_order(jsonb, jsonb) from public;
grant execute on function public.create_order(jsonb, jsonb) to anon, authenticated;
comment on function public.create_order(jsonb, jsonb) is
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento vigente, guarda alergias solo con autorización, valida cédula/RUC, teléfono y dirección, limita intentos por IP, teléfono y en total, es idempotente por client_ref, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo. Desde H11a, un pedido creado por el admin queda sin customer_id y con created_by = admin. Desde H15a acepta una ubicación de entrega opcional (module_mapa). Desde H16 el admin puede vincular un cliente frecuente con consentimiento vigente (module_clientes). Desde DR22 suma al total la tarifa de envío por distancia (o la que fija el admin) y la guarda en delivery_fee con su origen. Desde G02 pone la sucursal y el canal del pedido. Desde G03 el personal con orders.create registra pedidos en su alcance, y cobrar pide payments.confirm. Desde G05, con module_caja, cobrar en efectivo pide el turno abierto. Desde H34 cada descuento de stock es un movimiento de inventario con su costo. Desde H28 acepta por línea modifiers = [{component_id, action}] (quitar, agregar, extra) con module_personalizacion: el precio y el stock se recalculan por componente y lo que mande el cliente se ignora. Desde 1.7 el público solo paga con lo que la web ofrece para su tipo de pedido (payment_not_allowed): efectivo en la mesa, tarjeta en el local para la mesa y para llevar (card_on_site), efectivo al retirar o contra entrega solo si el dueño lo enciende (cash_on_pickup, cash_on_delivery), la reserva solo por transferencia y toda transferencia con su comprobante (receipt_required); el dueño y el personal registran cualquier forma. Desde 3.3, a consumidor final no pasa del tope de la configuración vigente (sri_final_consumer_cap, 50 USD por defecto) cuando Facturación está encendida: el público siempre y el panel cuando el pedido llega cobrado reciben billing_required. Desde la revisión de P2 se mide el importe que sumaría la factura (sri_invoice_amount: el IVA por línea y el recargo de servicio, como prepare_invoice). Desde 3b, la tarjeta en línea (PayPhone): solo la web, en domicilio y para llevar, con card_online encendido (online_payment = true); el cobro lo confirma PayPhone. Desde 6.1 (pedido guiado): el público elige el local entre las sucursales abiertas con web_orders; la mesa no pasa del table_count de la sucursal; cada línea puede traer addons = [{menu_item_id, quantity}] de una categoría is_addon, que van como líneas hijas (parent_item_id, cantidad por la del plato, precio de la carta) y cuentan para el tope de 50; allergens = claves del enum allergen, con health_consent como allergy_notes; y un plato de una categoría reservation_only solo se vende en una reserva desde reservation_specials_min_people personas, salvo also_regular (item_not_available). Desde 6.1 B (reservas por cuentas): con el ajuste local ojo.reservation_account (solo lo ponen create_reservation y add_order_items) el pedido nace como la cuenta de una reserva: sin cobrar y en «nueva», sin contar intentos ni el tope de impagos por teléfono (se cuentan en la reserva), sin comprobante (va en los pagos de la reserva) y con el tope de consumidor final al cobrar; con ojo.reservation_preorder sus líneas quedan como pedidas al reservar. Con ojo.append_order agrega las líneas al pedido de una cuenta sin cobrar (los mismos precios, stock y reglas; sin la ventana de la reserva; si ya estaba servido vuelve a la cocina). Desde 6.1 (22-oct): a domicilio con ubicación, el público recibe del local abierto con web_orders más cercano a su punto (delivery_origin; el local que mande se ignora) y la tarifa y la distancia se miden desde ese local; el personal, desde el suyo. Desde 6.4 (B6.1): la transferencia del público puede llegar sin captura; el pedido nace con receipt_deadline_at (2 horas, 24 si es una reserva; Configuración → Datos) y lo devuelve, la captura llega con attach_order_receipt y sin ella la cocina no lo empieza (order_status_guard). Desde B9.3 (F-129) el personal registra un pedido pendiente o pagado (nunca reembolsado: eso sale de decide_refund) y el pagado pide su forma de pago; y (F-135) con el mapa encendido y tramos de tarifa, el público manda su ubicación a domicilio (invalid_location). Desde F-85 (B9.1): con captura (payment_receipt_url), de quien sea, la regla de attach_order_receipt (receipt_claim y receipt_in_use): el archivo existe en payment-receipts, es de la última hora y no está en otro pedido ni pago (receipt_not_found, in_use), con el candado por archivo; después de las demás validaciones y antes de reservar stock. Desde F-18 no hay excepción para la semilla. Desde F-247 (28-oct), con ojo.append_order también agrega a una orden sin cobrar que no es de una reserva (el ticket de una mesa o para llevar; solo lo pone append_order_items): solo el personal y si order_items_blocker no la frena, sin tomar de p_order el estado ni el cobro; si ya estaba servida vuelve a la cocina. Desde F-248, al agregar una línea con alergias a una orden sin permiso de salud, la orden guarda su fecha (health_consent_at), para que esas alergias se borren con él. Desde F-257 (29-oct, D74): cuando el panel registra un pedido cobrado con expected_total (el total que mostró «Cobrar», con el servicio que calculó quote_service_charge), no lo crea si la base suma otra cosa (invalid_state con el total; un expected_total que no es un número, invalid_input); sin él, la web y la API, como antes. Desde F-261 (D74), en modo agregar el servicio se recalcula sobre todas las líneas de la orden (un solo redondeo, como en una sola tanda). Desde D81 (29-oct, F-339) el público acepta solo la versión vigente de la política (app_settings.privacy_version): una anterior o una que no se publicó responde consent_outdated, y orders.consent_version guarda solo la vigente. Desde D82 (29-oct, F-349) la transferencia del público solo con la cuenta guardada (get_payment_options.transfer): sin ella, payment_not_allowed; el dueño, el personal y las cuentas de una reserva no pasan por esa regla (create_reservation la mira para el anticipo). Desde D117 (4-nov) la venta descuenta la receta del stock de la sucursal del pedido (inventory_stock; la receta es la misma en todas) y, al agregar platos, la sucursal es siempre la de la orden. Desde D123 (4-nov) el público pide solo dentro del horario de la sucursal que lo atiende (order_hours_check con business_hours, en hora de Quito): fuera de él, closed_now; una reserva directa, por la hora reservada (reservation_closed); sin horario cargado, sin freno. El dueño, el personal con orders.create, las cuentas de una reserva y lo que se agrega a una orden no pasan por esa regla. Va después de las demás validaciones y antes de la captura y del stock.';

-- ---------------------------------------------------------------------
-- §6) create_reservation v5 (D123). La v4 es
--     20261029345000_web_terminos_vigentes_y_transferencia_con_cuenta.sql:1207;
--     el único cambio es el horario de la sucursal antes de la captura.
-- ---------------------------------------------------------------------
create or replace function public.create_reservation(p_reservation jsonb, p_accounts jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_accounts constant int := 8;
  -- El tope de un pago de la reserva (reservation_payments_amount_range).
  c_max_payment  constant numeric := 100000;
  v_uid       uuid := auth.uid();
  v_is_owner  boolean := public.is_admin();
  v_is_admin  boolean;
  v_ref       uuid;
  v_found     uuid;
  v_branch    uuid;
  v_at        timestamptz;
  v_people    int;
  v_name      text;
  v_phone     text;
  v_plan      text;
  v_method    text;
  v_receipt   text;
  v_paid_now  boolean;
  v_session   uuid;
  v_res       uuid := gen_random_uuid();
  v_names     text[];
  v_count     int;
  v_dishes    int;
  v_acc       record;
  v_account   uuid;
  v_order     jsonb;
  v_r         jsonb;
  v_total     numeric(12,2) := 0;
  v_due       numeric(12,2) := 0;
  v_ip        text;
  v_billing   jsonb;
  v_first     boolean := true;
  -- 6.4 (B6.1, Q-B6.9): el anticipo del público sin captura, hasta cuándo.
  v_deadline  timestamptz;
  -- F-85: el rechazo de receipt_claim (null si el archivo sirve).
  v_claim     jsonb;
  -- D123: el rechazo por el horario (null si se puede).
  v_hours     jsonb;
begin
  v_is_admin := v_is_owner or public.has_permission('orders.create');
  if p_reservation is null or jsonb_typeof(p_reservation) <> 'object'
     or p_accounts is null or jsonb_typeof(p_accounts) <> 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos de la reserva.');
  end if;

  -- El mismo intento no crea dos reservas (DR42).
  v_ref := public.try_uuid(p_reservation->>'client_ref');
  if v_ref is not null then
    select id into v_found from public.reservations
     where tenant_id = public.current_tenant_id() and client_ref = v_ref;
    if found then
      return public.reservation_summary(v_found) || jsonb_build_object('duplicate', true);
    end if;
  end if;

  -- Los intentos del público se cuentan una vez por reserva.
  v_phone := nullif(btrim(coalesce(p_reservation->>'customer_phone', '')), '');
  if not v_is_admin then
    v_ip := public.client_ip();
    if public.rate_limit_hit('order_ip_min', v_ip, 10, 60)
       or public.rate_limit_hit('order_ip_hour', v_ip, 40, 3600)
       or (v_phone is not null and public.rate_limit_hit('order_phone_hour',
             regexp_replace(v_phone, '[^0-9]', '', 'g'), 10, 3600))
       or public.rate_limit_hit('order_global', 'all', 120, 600) then
      return jsonb_build_object('ok', false, 'error', 'rate_limited',
        'message', 'Has hecho demasiados intentos seguidos. Espera un minuto y vuelve a intentar.');
    end if;
  end if;

  -- Las cuentas: de 1 a 8, con nombre y sin repetir.
  v_count := jsonb_array_length(p_accounts);
  if v_count not between 1 and c_max_accounts then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Una reserva lleva de 1 a 8 cuentas.');
  end if;
  select array_agg(lower(btrim(coalesce(a->>'name', '')))),
         coalesce(sum(case when jsonb_typeof(a->'items') = 'array' then jsonb_array_length(a->'items') else 0 end), 0)
    into v_names, v_dishes
    from jsonb_array_elements(p_accounts) a;
  if exists (select 1 from unnest(v_names) n where char_length(n) not between 1 and 40)
     or exists (select 1 from jsonb_array_elements(p_accounts) a
                 where a->'items' is not null and jsonb_typeof(a->'items') <> 'array') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Cada cuenta lleva un nombre de 1 a 40 caracteres.');
  end if;
  if (select count(distinct n) from unnest(v_names) n) <> v_count then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Dos cuentas tienen el mismo nombre: cámbiale el nombre a una.');
  end if;
  -- El público reserva con los platos del grupo (para tenerlos listos).
  if not v_is_admin and v_dishes = 0 then
    return jsonb_build_object('ok', false, 'error', 'empty_cart',
      'message', 'Elige al menos un plato para tu reserva.');
  end if;

  -- La reserva: el día y la hora, las personas y el titular.
  v_at := public.try_timestamptz(p_reservation->>'reservation_at');
  v_people := public.try_int(p_reservation->>'people_count');
  v_name := btrim(coalesce(p_reservation->>'customer_name', ''));
  if v_at is null or not isfinite(v_at)
     or v_at < now() - interval '5 minutes' or v_at > now() + interval '90 days' then
    return jsonb_build_object('ok', false, 'error', 'invalid_reservation',
      'message', 'La reserva necesita una fecha y hora futuras, dentro de los próximos 90 días.');
  end if;
  if v_people is null or v_people not between 1 and 50 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Indica para cuántas personas es la reserva (1 a 50).');
  end if;
  if char_length(v_name) not between 1 and 120 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe a nombre de quién es la reserva.');
  end if;
  if (v_phone is not null and (char_length(v_phone) > 30
       or char_length(regexp_replace(v_phone, '[^0-9]', '', 'g')) not between 7 and 15))
     or (not v_is_admin and v_phone is null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Necesitamos un teléfono válido para la reserva.');
  end if;

  -- El local: el público, uno con pedidos de la web; el personal, uno de su alcance.
  v_branch := public.default_branch_id();
  if coalesce(p_reservation->>'branch_id', '') <> '' then
    select id into v_branch from public.branches
     where id = public.try_uuid(p_reservation->>'branch_id')
       and tenant_id = public.current_tenant_id() and status = 'active'
       and (v_is_admin or web_orders);
    if v_branch is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Esa sucursal no existe o no está abierta.');
    end if;
  end if;
  if v_is_admin and not v_is_owner and not public.has_permission('orders.create', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar reservas en esa sucursal.');
  end if;

  -- El anticipo. El público: todo o la mitad, por transferencia con su
  -- comprobante. El personal: también «todavía no paga», y si pagó ahora,
  -- cómo (el efectivo entra en su turno abierto, G05).
  v_plan := coalesce(nullif(p_reservation->>'advance_plan', ''), 'total');
  v_method := nullif(p_reservation->>'payment_method', '');
  v_receipt := nullif(p_reservation->>'payment_receipt_url', '');
  v_paid_now := v_is_admin and coalesce(p_reservation->>'paid_now', '') = 'true';
  if v_plan not in ('total', 'mitad', 'ninguno') or (not v_is_admin and v_plan = 'ninguno') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige cuánto se paga ahora: todo o la mitad.');
  end if;
  if v_receipt is not null and not public.is_receipt_url(v_receipt) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El comprobante no tiene una dirección válida.');
  end if;
  if not v_is_admin then
    if v_method is distinct from 'transferencia' then
      return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
        'message', 'Las reservas se pagan por transferencia.');
    end if;
    -- D82 (F-349): el anticipo va a la cuenta guardada en Configuración →
    -- Pagos; sin ella no hay reservas por la web. Va aquí porque las cuentas
    -- las crea create_order con ojo.reservation_account, que no mira las
    -- formas de pago.
    if (public.get_payment_options()->>'transfer') is distinct from 'true' then
      return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
        'message', 'Por ahora no recibimos reservas por la web: falta la cuenta para el anticipo. Escríbenos por WhatsApp.');
    end if;
    -- 6.4 (Q-B6.9): la captura del anticipo también puede llegar después
    -- (attach_order_receipt desde el seguimiento de cualquiera de sus
    -- cuentas). Sin ella, la cocina no empieza sus cuentas y, al vencer el
    -- plazo de reservas de Configuración (24 horas), cancel_expired_unpaid
    -- la anula.
    if v_receipt is null then
      -- Como el tope de pedidos sin pagar de create_order: un teléfono no
      -- deja más de 3 reservas esperando su captura.
      if (select count(*) from public.reservations r
           where r.tenant_id = public.current_tenant_id() and r.status = 'abierta' and r.channel = 'web'
             and regexp_replace(coalesce(r.holder_phone, ''), '[^0-9]', '', 'g')
                 = regexp_replace(v_phone, '[^0-9]', '', 'g')
             and r.created_at > now() - interval '24 hours'
             and not exists (select 1 from public.reservation_payments p
                              where p.reservation_id = r.id and p.status in ('por_verificar', 'verificado'))) >= 3 then
        return jsonb_build_object('ok', false, 'error', 'too_many_unpaid',
          'message', 'Ya tienes reservas esperando la captura del anticipo con este teléfono: súbela desde su seguimiento o escríbenos.');
      end if;
      v_deadline := now() + make_interval(hours => public.receipt_deadline_hours('reservation'));
    end if;
  elsif v_paid_now then
    if v_plan = 'ninguno' or v_method is null or v_method not in ('efectivo', 'tarjeta', 'transferencia') then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Elige cuánto pagó (todo o la mitad) y cómo.');
    end if;
    if not v_is_owner and not public.has_permission('payments.confirm', v_branch) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'No tienes permiso para registrar cobros en esta sucursal.');
    end if;
    if v_method = 'efectivo' and public.is_module_enabled('module_caja') then
      select id into v_session from public.cash_sessions
       where opened_by = v_uid and status = 'open' and branch_id = v_branch
       order by opened_at desc limit 1;
      if v_session is null and not v_is_owner then
        return jsonb_build_object('ok', false, 'error', 'cash_session_required',
          'message', 'Abre tu turno de caja en esta sucursal antes de cobrar en efectivo.');
      end if;
    end if;
  end if;

  -- D123: el público reserva solo para una hora dentro del horario de la
  -- sucursal (se juzga la hora reservada, no la de ahora); el personal
  -- registra cualquier hora y el panel avisa. Antes de la captura y de
  -- escribir nada. Las cuentas que crea create_order abajo no lo repiten.
  if not v_is_admin then
    v_hours := public.order_hours_check(v_branch, v_at, true);
    if v_hours is not null then
      return v_hours;
    end if;
  end if;

  -- F-85: la captura que llega al reservar, de quien sea, sigue la regla de
  -- attach_order_receipt: el archivo existe en payment-receipts, es de la
  -- última hora (receipt_claim, que turna por archivo a quien lo liga) y no
  -- está en otro pedido ni pago (receipt_in_use). Antes de escribir nada.
  if v_receipt is not null then
    v_claim := public.receipt_claim(v_receipt);
    if v_claim is not null then
      return v_claim;
    end if;
    -- Un reintento con la misma clave (DR42) que llegó a la vez esperó el
    -- candado: devuelve la reserva que ganó la carrera.
    select id into v_found from public.reservations
     where v_ref is not null and tenant_id = public.current_tenant_id() and client_ref = v_ref;
    if found then
      return public.reservation_summary(v_found) || jsonb_build_object('duplicate', true);
    end if;
    if public.receipt_in_use(v_receipt) then
      return jsonb_build_object('ok', false, 'error', 'in_use',
        'message', 'Esa captura ya está en otro pedido: sube la de esta reserva.');
    end if;
  end if;

  -- La factura de una sola cuenta puede ir ya con sus datos (con varias,
  -- cada una los da al pagar en el local).
  v_billing := case when v_count = 1 then jsonb_strip_nulls(jsonb_build_object(
                 'billing_type', p_reservation->'billing_type', 'billing_id', p_reservation->'billing_id',
                 'billing_name', p_reservation->'billing_name', 'billing_email', p_reservation->'billing_email',
                 'billing_address', p_reservation->'billing_address'))
               else '{}'::jsonb end;

  begin
    insert into public.reservations (id, branch_id, reserved_at, people_count, holder_name, holder_phone,
                                     customer_id, advance_plan, channel, client_ref, notes, seen_at, seen_by,
                                     created_by, receipt_deadline_at)
    values (v_res, v_branch, v_at, v_people, v_name, v_phone,
            case when v_is_admin then null else v_uid end, v_plan,
            case when v_is_admin then 'panel' else 'web' end, v_ref,
            nullif(left(btrim(coalesce(p_reservation->>'notes', '')), 500), ''),
            case when v_is_admin then now() end, case when v_is_admin then v_uid end,
            v_uid, v_deadline);
    for v_acc in
      select a.value as a, a.ordinality::int as pos from jsonb_array_elements(p_accounts) with ordinality a
    loop
      insert into public.reservation_accounts (reservation_id, position, name)
      values (v_res, v_acc.pos, btrim(v_acc.a->>'name'))
      returning id into v_account;
      continue when coalesce(jsonb_array_length(v_acc.a->'items'), 0) = 0;
      v_order := jsonb_build_object(
        'client_ref', case when v_ref is not null then md5(v_ref::text || ':' || v_acc.pos)::uuid end,
        'customer_name', case when v_count = 1 then v_name else btrim(v_acc.a->>'name') end,
        'customer_phone', v_phone,
        'order_type', 'reserva',
        'payment_method', coalesce(v_method, 'transferencia'),
        'reservation_at', p_reservation->>'reservation_at',
        'people_count', v_people,
        'branch_id', v_branch,
        'billing_type', 'consumidor_final',
        'consent_version', p_reservation->>'consent_version',
        'health_consent', p_reservation->'health_consent',
        'allergy_notes', p_reservation->>'allergy_notes',
        'notes', case when v_first then p_reservation->>'notes' end) || v_billing;
      perform set_config('ojo.reservation_account', v_account::text, true);
      perform set_config('ojo.reservation_preorder', 'on', true);
      v_r := public.create_order(v_order, v_acc.a->'items');
      perform set_config('ojo.reservation_account', '', true);
      perform set_config('ojo.reservation_preorder', '', true);
      if coalesce(v_r->>'ok', 'false') <> 'true' then
        raise exception using errcode = 'P0003', message = (v_r || jsonb_build_object('account', btrim(v_acc.a->>'name')))::text;
      end if;
      v_total := v_total + (v_r->>'total')::numeric;
      v_first := false;
    end loop;

    v_due := case v_plan when 'total' then v_total when 'mitad' then round(v_total / 2, 2) else 0 end;
    if v_due > c_max_payment then
      raise exception using errcode = 'P0003', message = jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'El anticipo pasa del máximo que se registra en un pago: arma la reserva con el local.')::text;
    end if;
    -- 6.4: sin captura no hay pago por verificar; llega con attach_order_receipt.
    if ((not v_is_admin and v_receipt is not null)
        or (v_is_admin and not v_paid_now and v_receipt is not null and v_method = 'transferencia'))
       and v_due > 0 then
      insert into public.reservation_payments (reservation_id, amount, method, receipt_url, status, created_by)
      values (v_res, v_due, 'transferencia', v_receipt, 'por_verificar', v_uid);
    elsif v_paid_now and v_due > 0 then
      insert into public.reservation_payments (reservation_id, amount, method, receipt_url, status, cash_session_id,
                                               created_by, verified_by, verified_at)
      values (v_res, v_due, v_method::public.payment_method, v_receipt, 'verificado',
              case when v_method = 'efectivo' then v_session end, v_uid, v_uid, now());
      perform public.reservation_apply_advance(v_res);
    end if;
    perform public.log_audit('reservation.created', 'reservation', v_res::text,
      jsonb_build_object('accounts', v_count, 'people', v_people, 'total', v_total,
                         'plan', v_plan, 'advance', v_due, 'channel', case when v_is_admin then 'panel' else 'web' end));
  exception when sqlstate 'P0003' then
    perform set_config('ojo.reservation_account', '', true);
    perform set_config('ojo.reservation_preorder', '', true);
    return sqlerrm::jsonb;
  end;
  return public.reservation_summary(v_res)
    || case when v_deadline is not null
            then jsonb_build_object('receipt_deadline_at', v_deadline) else '{}'::jsonb end;
end $$;

revoke all on function public.create_reservation(jsonb, jsonb) from public;
grant execute on function public.create_reservation(jsonb, jsonb) to anon, authenticated;
comment on function public.create_reservation(jsonb, jsonb) is
  '6.1 B: crea una reserva con sus cuentas (1 a 8, con nombre) y el pedido de cada cuenta con platos, en una transacción, llamando a create_order con la cuenta en un ajuste local (ojo.reservation_account): los precios, el stock diferido, las alergias y los especiales siguen sus reglas. El público paga todo o la mitad por transferencia con su comprobante (queda por verificar); el personal registra lo pagado (todo, la mitad o nada) y cómo. Idempotente por client_ref. Devuelve {ok, reservation_id, orders, total, advance_due} o {ok:false, error, message}. Desde 6.4 (B6.1, Q-B6.9): el público puede reservar sin la captura del anticipo; la reserva nace con receipt_deadline_at (24 horas; Configuración → Datos), la captura llega con attach_order_receipt y un teléfono no deja más de 3 reservas esperando (too_many_unpaid). Desde F-85 (B9.1): la captura que llega al reservar, de quien sea, sigue la regla de attach_order_receipt (receipt_claim y receipt_in_use): el archivo existe en payment-receipts, es de la última hora y no está en otro pedido ni pago (receipt_not_found, in_use), con el candado por archivo; antes de escribir nada. Desde D82 (29-oct, F-349): sin la cuenta guardada (get_payment_options.transfer) el público recibe payment_not_allowed antes de escribir nada, porque el anticipo va a esa cuenta; el personal reserva como siempre. Desde D81 la versión de la política la exige create_order: solo la vigente. Desde D123 (4-nov) la reserva del público es solo para una hora dentro del horario de su sucursal (order_hours_check; reservation_closed antes de la captura y de escribir nada); el personal reserva a cualquier hora.';
