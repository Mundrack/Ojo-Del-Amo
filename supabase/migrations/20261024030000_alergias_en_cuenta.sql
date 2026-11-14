-- =====================================================================
-- 6.5 · Las alergias en la cuenta, «listas pero apagadas» (B6.3 del plan de
-- cierre, 2026-10-24; Q-B6.2 «sí»).
--
-- Quien tiene cuenta puede guardar sus alergias (con su autorización: es un
-- dato de salud) para que el pedido guiado las precargue en cada plato.
-- Nace apagado (app_settings.allergens_in_account_enabled = false): lo
-- enciende la política nueva (9.2).
--
-- 1. profile_allergens: una fila por cuenta (no en profiles: el dueño lee
--    todos los perfiles y esto es un dato de salud). RLS: cada quien lee
--    solo la suya; nadie escribe por la API (solo las RPC).
-- 2. allergens_in_account_enabled() y validate_app_setting v19 (la clave).
-- 3. get_my_allergens(), save_my_allergens(p jsonb) (con la autorización) y
--    forget_my_allergens() (revocar: borra en el acto, también apagado).
-- 4. export_my_data v7 las incluye; al eliminar la cuenta se borran (la fila
--    cuelga de auth.users con on delete cascade).
-- 5. run_scheduled_retention v8 las borra a los 24 meses sin pedidos ni
--    cambios (retention_runs.allergen_profiles_deleted).
-- Idempotente: tabla y columna con if not exists, policy recreada y
-- funciones con create or replace.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) La tabla
-- ---------------------------------------------------------------------
create table if not exists public.profile_allergens (
  user_id      uuid primary key references auth.users (id) on delete cascade,
  allergens    public.allergen[] not null,
  consented_at timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  constraint profile_allergens_count check (cardinality(allergens) between 1 and 12)
);
comment on table public.profile_allergens is
  '6.5 (B6.3): las alergias que el cliente guardó en su cuenta (dato de salud), con cuándo lo autorizó. Solo la propia fila por RLS; se escribe con save_my_allergens y forget_my_allergens. Se borra al revocar, al eliminar la cuenta (cascade) y a los 24 meses sin pedidos (run_scheduled_retention).';
alter table public.profile_allergens enable row level security;
drop policy if exists profile_allergens_select_own on public.profile_allergens;
create policy profile_allergens_select_own on public.profile_allergens
  for select to authenticated
  using (user_id = (select auth.uid()));
revoke all on public.profile_allergens from anon;
revoke insert, update, delete, truncate on public.profile_allergens from authenticated;

-- ---------------------------------------------------------------------
-- 2) El interruptor
-- ---------------------------------------------------------------------
create or replace function public.allergens_in_account_enabled()
returns boolean
language sql stable security definer
set search_path = public
as $$
  select coalesce(
    (select (value #>> '{}')::boolean from public.app_settings
      where key = 'allergens_in_account_enabled' and jsonb_typeof(value) = 'boolean'),
    false)
$$;
revoke all on function public.allergens_in_account_enabled() from public, anon, authenticated;
comment on function public.allergens_in_account_enabled() is
  '6.5 (B6.3): si se recuerdan las alergias en la cuenta (app_settings.allergens_in_account_enabled; false si no está). Interna.';

-- validate_app_setting v19: la clave del interruptor.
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
    if public.try_int(v) between 1 and 20 then return null; end if;
    return 'El plazo de facturación va de 1 a 20 años.';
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
  end if;
  return 'Clave de configuración desconocida.';
end $$;

revoke all on function public.validate_app_setting(text, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) Las RPC de la cuenta
-- ---------------------------------------------------------------------
create or replace function public.get_my_allergens()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_row public.profile_allergens%rowtype;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not public.allergens_in_account_enabled() then
    -- Apagado no se ve ni se guarda, pero quien guardó antes puede borrarlas
    -- (forget_my_allergens siempre funciona): has_saved se lo dice a Mi cuenta.
    return jsonb_build_object('ok', false, 'error', 'feature_off',
      'message', 'Guardar las alergias en la cuenta todavía no está disponible.',
      'has_saved', exists (select 1 from public.profile_allergens where user_id = auth.uid()));
  end if;
  select * into v_row from public.profile_allergens where user_id = auth.uid();
  return jsonb_build_object('ok', true,
    'allergens', coalesce(to_jsonb(v_row.allergens), '[]'::jsonb),
    'consented_at', v_row.consented_at);
end $$;
revoke all on function public.get_my_allergens() from public, anon;
grant execute on function public.get_my_allergens() to authenticated;
comment on function public.get_my_allergens() is
  '6.5 (B6.3): las alergias guardadas en la propia cuenta {ok, allergens, consented_at}; feature_off con el interruptor apagado (con has_saved, para poder borrarlas).';

create or replace function public.save_my_allergens(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_uid  uuid := auth.uid();
  v_list public.allergen[];
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not public.allergens_in_account_enabled() then
    return jsonb_build_object('ok', false, 'error', 'feature_off',
      'message', 'Guardar las alergias en la cuenta todavía no está disponible.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' or jsonb_typeof(p->'allergens') is distinct from 'array'
     or jsonb_array_length(p->'allergens') > 12 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige las alergias de la lista.');
  end if;
  -- Antes de convertir: solo textos de la lista de alérgenos.
  if exists (select 1 from jsonb_array_elements(p->'allergens') e
              where jsonb_typeof(e) <> 'string'
                 or (e #>> '{}') not in (select unnest(enum_range(null::public.allergen))::text)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige las alergias de la lista.');
  end if;
  select coalesce(array_agg(distinct (e #>> '{}')::public.allergen), '{}')
    into v_list
    from jsonb_array_elements(p->'allergens') e;
  -- Sin alergias es lo mismo que olvidarlas.
  if cardinality(v_list) = 0 then
    delete from public.profile_allergens where user_id = v_uid;
    return jsonb_build_object('ok', true, 'allergens', '[]'::jsonb);
  end if;
  -- Es un dato de salud: hace falta la autorización expresa cada vez.
  if p->>'consent' is distinct from 'true' then
    return jsonb_build_object('ok', false, 'error', 'consent_required',
      'message', 'Para guardar tus alergias hace falta tu autorización: es un dato de salud.');
  end if;
  insert into public.profile_allergens (user_id, allergens, consented_at, updated_at)
  values (v_uid, v_list, now(), now())
  on conflict (user_id) do update
     set allergens = excluded.allergens, consented_at = now(), updated_at = now();
  -- La bitácora sabe que cambió, nunca cuáles.
  perform public.log_audit('account.allergens_saved', 'profile', v_uid::text,
    jsonb_build_object('count', cardinality(v_list)));
  return jsonb_build_object('ok', true, 'allergens', to_jsonb(v_list));
end $$;
revoke all on function public.save_my_allergens(jsonb) from public, anon;
grant execute on function public.save_my_allergens(jsonb) to authenticated;
comment on function public.save_my_allergens(jsonb) is
  '6.5 (B6.3): guarda las alergias de la propia cuenta {allergens: [...], consent: true}; sin alergias, las olvida. feature_off con el interruptor apagado, consent_required sin la autorización, invalid_input fuera de la lista.';

create or replace function public.forget_my_allergens()
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_n   int;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  -- Revocar siempre funciona, también con el interruptor apagado.
  delete from public.profile_allergens where user_id = v_uid;
  get diagnostics v_n = row_count;
  if v_n > 0 then
    perform public.log_audit('account.allergens_forgotten', 'profile', v_uid::text, '{}'::jsonb);
  end if;
  return jsonb_build_object('ok', true, 'forgotten', v_n > 0);
end $$;
revoke all on function public.forget_my_allergens() from public, anon;
grant execute on function public.forget_my_allergens() to authenticated;
comment on function public.forget_my_allergens() is
  '6.5 (B6.3): revoca: borra en el acto las alergias guardadas en la propia cuenta (también con el interruptor apagado).';

-- ---------------------------------------------------------------------
-- 4) Lo que exporta la cuenta
-- ---------------------------------------------------------------------
create or replace function public.export_my_data()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when auth.uid() is null then null else jsonb_build_object(
    'exported_at', now(),
    'account', (
      select jsonb_build_object('email', u.email, 'created_at', u.created_at,
                                'last_sign_in_at', u.last_sign_in_at)
      from auth.users u where u.id = auth.uid()
    ),
    'profile', (select to_jsonb(p) - 'role' from public.profiles p where p.id = auth.uid()),
    'orders', coalesce((
      select jsonb_agg(to_jsonb(o) - 'stock_consumed' - 'stock_restored_at' || jsonb_build_object(
        'items', (select coalesce(jsonb_agg(to_jsonb(i)), '[]'::jsonb) from public.order_items i where i.order_id = o.id),
        -- H15a: la entrega (zona, celda y, si no caducaron, las coordenadas).
        -- H17: sin el motorizado ni su costo (datos de un tercero y del negocio).
        'delivery', (select to_jsonb(d) - 'tenant_id' - 'driver_id' - 'driver_cost' - 'driver_paid_at'
                     from public.order_delivery d where d.order_id = o.id)
      ) order by o.created_at desc)
      from public.orders o where o.customer_id = auth.uid()
    ), '[]'::jsonb),
    'events', coalesce((
      select jsonb_agg(to_jsonb(e) order by e.at)
      from public.order_events e
      join public.orders o on o.id = e.order_id
      where o.customer_id = auth.uid()
    ), '[]'::jsonb),
    -- 6.5 (B6.3): las alergias que guardó en su cuenta y cuándo lo autorizó.
    'allergens', (select jsonb_build_object('allergens', a.allergens, 'consented_at', a.consented_at,
                                            'updated_at', a.updated_at)
                    from public.profile_allergens a where a.user_id = auth.uid()),
    -- H16: los consentimientos opcionales de la cuenta, con su historia.
    'consents', coalesce((
      select jsonb_agg(to_jsonb(c) - 'tenant_id' order by c.granted_at)
      from public.customer_consents c where c.profile_id = auth.uid()
    ), '[]'::jsonb),
    -- H25: sus facturas electrónicas, con el comprador y las líneas (el RIDE
    -- firmado llega en H27).
    'invoices', coalesce((
      select jsonb_agg(jsonb_build_object(
               'number', i.establishment_code || '-' || i.emission_point_code || '-' || lpad(i.sequential::text, 9, '0'),
               'access_key', i.access_key, 'issue_date', i.issue_date, 'status', i.status,
               'environment', i.environment, 'buyer_id_type', i.buyer_id_type, 'buyer_id', i.buyer_id,
               'buyer_name', i.buyer_name, 'buyer_email', i.buyer_email, 'total', i.total,
               'lines', (select coalesce(jsonb_agg(to_jsonb(l) - 'invoice_id' order by l.line_no), '[]'::jsonb)
                           from public.electronic_invoice_lines l where l.invoice_id = i.id))
             order by i.issue_date desc)
      from public.electronic_invoices i where i.customer_id = auth.uid()
    ), '[]'::jsonb)
  ) end;
$$;

revoke all on function public.export_my_data() from public, anon;
grant execute on function public.export_my_data() to authenticated;

-- ---------------------------------------------------------------------
-- 5) La conservación
-- ---------------------------------------------------------------------
alter table public.retention_runs add column if not exists allergen_profiles_deleted integer;
comment on column public.retention_runs.allergen_profiles_deleted is
  '6.5 (B6.3): alergias guardadas en cuentas que se borraron por el plazo (24 meses sin pedidos).';

create or replace function public.run_scheduled_retention(
  p_source        text default 'cron',
  p_contact_days  int  default null,
  p_billing_years int  default null
)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  v_res_receipts int := 0;
  v_uid        uuid := auth.uid();
  v_run_id     bigint;
  v_ids        uuid[];
  v_billing    int := 0;
  v_receipts   int := 0;
  v_cancelled  int := 0;
  v_other_days int;
  v_id         uuid;
  v_hr         jsonb;
  -- 6.9: una suscripción de un pedido abierto hace más de esto ya no avisa nada.
  c_push_days  constant int := 30;
  -- 6.5 (B6.3): las alergias guardadas en la cuenta, 24 meses sin pedidos
  -- (como los clientes frecuentes; plazo propuesto, lo confirma el abogado).
  c_allergen_months constant int := 24;
  v_allergens  int := 0;
begin
  if p_source not in ('cron', 'manual') then
    p_source := 'manual';
  end if;
  -- Sin argumentos, los plazos son los de Configuración → Datos (H07).
  p_contact_days  := coalesce(p_contact_days,
    (select public.try_int(value #>> '{}') from public.app_settings where key = 'contact_retention_days'), 90);
  p_billing_years := coalesce(p_billing_years,
    (select public.try_int(value #>> '{}') from public.app_settings where key = 'billing_retention_years'), 7);
  if p_contact_days < 30 or p_billing_years < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El plazo mínimo es de 30 días para contacto y 1 año para facturación.');
  end if;

  insert into public.retention_runs (source, contact_days, billing_years)
  values (p_source, p_contact_days, p_billing_years)
  returning id into v_run_id;

  begin
    -- 0) Pedidos abandonados: nadie los cerró. Se cancelan (el trigger devuelve
    --    el stock y deja el evento) y así entran en la retención de abajo.
    --    Las reservas cuentan desde su fecha, no desde que se pidieron.
    --    4.2: los nuevos sin pagar los cancela cancel_expired_unpaid (la misma
    --    regla que la tarea de cada 15 minutos, con su motivo); aquí quedan
    --    los que se quedaron en la cocina.
    v_cancelled := public.cancel_expired_unpaid();
    v_other_days := coalesce((select public.try_int(value #>> '{}') from public.app_settings where key = 'abandoned_other_days'), 7);
    for v_id in
      select id from public.orders
       where anonymized_at is null
         and status in ('preparando', 'motorizado', 'retirada')
         -- Revisión de P4: solo los que no se cobraron. Uno cobrado y olvidado
         -- en la cocina se cerraba como cancelado y cobrado, sin devolución, y
         -- desde P4 ya no había cómo arreglarlo: lo resuelve una persona.
         and payment_status = 'pendiente'
         -- 6.1 B: una cuenta con parte pagada por el anticipo la resuelve una persona.
         and public.order_advance_applied(id) = 0
         and greatest(created_at, coalesce(reservation_at, created_at)) < now() - make_interval(days => greatest(v_other_days, 1))
    loop
      begin
        update public.orders set status = 'cancelada' where id = v_id;
        v_cancelled := v_cancelled + 1;
      exception when others then
        raise warning 'run_scheduled_retention no pudo cancelar %: % / %', v_id, sqlstate, sqlerrm;
        insert into public.automation_notices (jobname, ref_id, message)
        values ('retention-monthly', v_id, left(format('No se pudo cancelar el pedido %s: %s', upper(left(v_id::text, 8)), sqlerrm), 300));
      end;
    end loop;

    -- a) Pedidos cerrados con datos de contacto vencidos.
    select coalesce(array_agg(id), '{}'::uuid[]) into v_ids
      from public.orders
     where anonymized_at is null
       and status in ('entregado', 'cancelada')
       and created_at < now() - make_interval(days => p_contact_days);

    -- b) Sus comprobantes, a la cola de borrado del bucket.
    insert into public.receipt_cleanup_queue (path, reason)
    select public.receipt_path(payment_receipt_url), 'retention'
      from public.orders
     where id = any(v_ids)
       and public.receipt_path(payment_receipt_url) is not null
    on conflict (path) do nothing;
    get diagnostics v_receipts = row_count;

    -- c) Contacto operativo.
    update public.orders
       set customer_phone = null, address = null, delivery_reference = null,
           notes = null, allergy_notes = null, health_consent_at = null,
           payment_receipt_url = null,
           customer_name = case when billing_type = 'factura' then customer_name else 'Cliente' end,
           billing_name  = case when billing_type = 'factura' then billing_name end,
           billing_email = case when billing_type = 'factura' then billing_email end,
           anonymized_at = now()
     where id = any(v_ids);

    update public.order_items set notes = null
     where order_id = any(v_ids) and notes is not null;

    insert into public.order_events (order_id, event, actor, note)
    select unnest(v_ids), 'anonimizado', v_uid,
           format('Conservación (%s): datos de contacto retirados a los %s días', p_source, p_contact_days);

    -- c-bis) 6.1 B (revisión, #13): las reservas cerradas o canceladas con
    --    el contacto vencido (desde su fecha): el titular, su teléfono, las
    --    notas, los nombres de las cuentas y las notas de los pagos; los
    --    comprobantes de sus pagos, a la cola de borrado del bucket.
    insert into public.receipt_cleanup_queue (path, reason)
    select public.receipt_path(rp.receipt_url), 'retention'
      from public.reservation_payments rp
      join public.reservations r on r.id = rp.reservation_id
     where r.anonymized_at is null and r.status in ('cerrada', 'cancelada')
       and r.reserved_at < now() - make_interval(days => p_contact_days)
       and public.receipt_path(rp.receipt_url) is not null
    on conflict (path) do nothing;
    get diagnostics v_res_receipts = row_count;
    v_receipts := v_receipts + v_res_receipts;
    update public.reservation_payments rp
       set note = null, receipt_url = null
      from public.reservations r
     where r.id = rp.reservation_id and r.anonymized_at is null and r.status in ('cerrada', 'cancelada')
       and r.reserved_at < now() - make_interval(days => p_contact_days)
       and (rp.note is not null or rp.receipt_url is not null);
    update public.reservation_accounts a
       set name = 'Cuenta ' || a.position
      from public.reservations r
     where r.id = a.reservation_id and r.anonymized_at is null and r.status in ('cerrada', 'cancelada')
       and r.reserved_at < now() - make_interval(days => p_contact_days);
    update public.reservations
       set holder_name = 'Cliente', holder_phone = null, notes = null, anonymized_at = now()
     where anonymized_at is null and status in ('cerrada', 'cancelada')
       and reserved_at < now() - make_interval(days => p_contact_days);

    -- d) Facturación, pasados los años de obligación tributaria.
    update public.orders
       set customer_name = 'Cliente', billing_name = null, billing_id = null,
           billing_email = null, billing_address = null
     where billing_type = 'factura'
       and created_at < now() - make_interval(years => p_billing_years)
       and (customer_name <> 'Cliente' or billing_name is not null or billing_id is not null
            or billing_email is not null or billing_address is not null);
    get diagnostics v_billing = row_count;

    -- e) 8.2: lo vencido de RRHH (R6: se anonimiza, no se borra). Si falla
    --    (un parámetro legal que falta), avisa y lo de arriba sigue.
    begin
      v_hr := public.hr_anonymize_expired();
    exception when others then
      raise warning 'hr_anonymize_expired falló: % / %', sqlstate, sqlerrm;
      insert into public.automation_notices (jobname, message)
      values ('retention-monthly', left('La conservación de RRHH falló: ' || sqlerrm, 300));
      v_hr := jsonb_build_object('error', left(sqlerrm, 300));
    end;

    -- f) 6.9: las suscripciones a los avisos que quedaron vivas (un pedido
    --    cerrado sin su último aviso, o abierto hace más de un mes) terminan;
    --    queda la fila sin el endpoint ni las claves.
    update public.push_subscriptions s
       set ended_at = now(), end_reason = 'conservacion', endpoint = null, p256dh = null, auth = null
      from public.orders o
     where o.id = s.order_id and s.ended_at is null
       and (o.status in ('entregado', 'cancelada') or o.created_at < now() - make_interval(days => c_push_days));

    -- g) 6.5 (B6.3): las alergias guardadas en una cuenta que no pidió ni las
    --    cambió en el plazo (dato de salud): se borran.
    delete from public.profile_allergens a
     where a.updated_at < now() - make_interval(months => c_allergen_months)
       and not exists (select 1 from public.orders o
                        where o.customer_id = a.user_id
                          and o.created_at >= now() - make_interval(months => c_allergen_months));
    get diagnostics v_allergens = row_count;
  exception when others then
    raise warning 'run_scheduled_retention falló: % / %', sqlstate, sqlerrm;
    insert into public.automation_notices (jobname, message)
    values ('retention-monthly', left('La conservación falló: ' || sqlerrm, 300));
    update public.retention_runs
       set finished_at = now(), ok = false, error = left(sqlstate || ' ' || sqlerrm, 500)
     where id = v_run_id;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No se pudo ejecutar la política de conservación.', 'run_id', v_run_id);
  end;

  update public.retention_runs
     set finished_at = now(), ok = true,
         abandoned_cancelled = v_cancelled,
         contact_anonymized = coalesce(array_length(v_ids, 1), 0),
         billing_anonymized = v_billing,
         receipts_queued = v_receipts,
         hr_anonymized = v_hr,
         allergen_profiles_deleted = v_allergens
   where id = v_run_id;

  return jsonb_build_object('ok', true,
    'run_id', v_run_id,
    'abandoned_cancelled', v_cancelled,
    'contact_anonymized', coalesce(array_length(v_ids, 1), 0),
    'billing_anonymized', v_billing, 'receipts_queued', v_receipts, 'hr_anonymized', v_hr,
    'allergen_profiles_deleted', v_allergens);
end;
$fn$;

revoke all on function public.run_scheduled_retention(text, int, int) from public, anon, authenticated;
comment on function public.run_scheduled_retention(text, int, int) is
  'Política de conservación sin sesión (H08): la llama el job retention-monthly de pg_cron y, con admin, anonymize_old_orders. Deja una fila en retention_runs. Desde 8.2 también anonimiza lo vencido de RRHH (hr_anonymize_expired) en su propio bloque; desde 6.9 termina las suscripciones a los avisos que quedaron vivas; desde 6.5 (B6.3) borra las alergias guardadas en cuentas sin pedidos ni cambios en 24 meses.';
