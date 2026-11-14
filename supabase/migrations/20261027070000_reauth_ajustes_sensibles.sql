-- =====================================================================
-- S15 completa (B9.1 del plan de cierre; respuestas del dueño a Q-B9.3 y
-- Q-B8.4): lo que quedaba sin la reautenticación fuerte la pide ahora, con
-- el motivo y el antes y el después en la bitácora.
--
-- 1) setting_needs_strong_auth (interna): los plazos de conservación
--    (contacto, facturación y motorizados) siempre que cambian; los topes de
--    la IA (Claude por semana y por mes, la traducción, las imágenes y el
--    video) solo al subirlos: bajarlos frena el gasto y nunca espera.
-- 2) set_app_setting v3 (p_key, p_value, p_reason): con un cambio así, sin
--    motivo o sin recent_strong_auth() responde reauth_required (el panel
--    abre el cuadro); con los dos, guarda y deja
--    config.sensitive_setting_changed con el antes, el después y el motivo.
--    La validación va primero: un valor fuera de rango sigue siendo
--    invalid_input.
-- 3) save_sri_issuer v3: el tope de consumidor final y el recargo de servicio
--    se suman al catastro y la licencia (cambian lo que se factura).
-- 4) save_branch v4: mover una sucursal a otra entidad legal (cambia quién
--    factura) pide lo mismo.
--
-- Idempotente y no destructiva.
-- =====================================================================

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
    else false
  end;
$$;
revoke all on function public.setting_needs_strong_auth(text, jsonb, jsonb) from public, anon, authenticated;
comment on function public.setting_needs_strong_auth(text, jsonb, jsonb) is
  'S15 (B9.1): si cambiar ese ajuste pide la reautenticación fuerte: los plazos de conservación siempre que cambian; los topes de la IA solo al subirlos.';

-- La firma cambia (suma el motivo): la vieja de dos argumentos se borra.
-- PostgREST y el SQL que la llaman con dos siguen andando por el valor por
-- defecto del motivo.
drop function if exists public.set_app_setting(text, jsonb);
create or replace function public.set_app_setting(p_key text, p_value jsonb, p_reason text default null)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_err    text;
  v_old    jsonb;
  v_new    jsonb := coalesce(p_value, 'null'::jsonb);
  v_reason text := btrim(coalesce(p_reason, ''));
  v_strong boolean;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia la configuración.');
  end if;
  if p_key is null or p_key !~ '^[a-z_]{1,60}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Clave de configuración no válida.');
  end if;
  v_err := public.validate_app_setting(p_key, p_value);
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  -- S15 (B9.1): el valor de antes, bloqueado (dos cambios a la vez van en fila
  -- y la bitácora dice el «antes» verdadero).
  select value into v_old from public.app_settings where key = p_key for update;
  v_strong := public.setting_needs_strong_auth(p_key, v_old, v_new);
  if v_strong then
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
  insert into public.app_settings (key, value, updated_at)
  values (p_key, v_new, now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
  if v_strong then
    perform public.log_audit('config.sensitive_setting_changed', 'app_setting', p_key,
      jsonb_build_object('key', p_key, 'from', v_old, 'to', v_new, 'reason', v_reason));
  end if;
  return jsonb_build_object('ok', true);
end $fn$;
revoke all on function public.set_app_setting(text, jsonb, text) from public, anon;
grant execute on function public.set_app_setting(text, jsonb, text) to authenticated;
comment on function public.set_app_setting(text, jsonb, text) is
  'H07: guarda un ajuste de app_settings validado por validate_app_setting (solo el admin). Desde B9.1 (S15), los plazos de conservación y subir un tope de la IA piden la reautenticación fuerte y el motivo (reauth_required si falta) y dejan config.sensitive_setting_changed con el antes, el después y el motivo.';

create or replace function public.save_sri_issuer(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_entity  uuid := coalesce(public.try_uuid(p->>'legal_entity_id'),
                             (select id from public.legal_entities
                               where tenant_id = public.current_tenant_id() and is_default));
  v_env     int := coalesce(public.try_int(p->>'environment'), 1);
  v_pct     numeric := coalesce(public.try_numeric(p->>'service_charge_pct'), 0);
  v_cap     numeric := coalesce(public.try_numeric(p->>'final_consumer_cap'), 50);
  v_days    int := coalesce(public.try_int(p->>'cert_warning_days'), 30);
  v_addr    text := btrim(coalesce(p->>'head_office_address', ''));
  v_luaf    date := public.try_date(p->>'luaf_until');
  v_reason  text := btrim(coalesce(p->>'reason', ''));
  v_tourism boolean;
  v_old     public.sri_issuer_settings%rowtype;
  v_legal   boolean;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño configura la facturación.');
  end if;
  if not exists (select 1 from public.legal_entities where id = v_entity and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa entidad legal no existe.');
  end if;
  if v_env = 2 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Producción se habilita con la lista de control de H27, con el dueño y el contador.');
  end if;
  if v_env <> 1 or v_pct not between 0 and 10 or v_cap <= 0 or v_cap > 10000
     or v_days not between 1 and 120 or char_length(v_addr) not between 1 and 300
     or coalesce(p->>'card_payment_code', '19') not in ('16', '19')
     or (nullif(btrim(coalesce(p->>'provider_ruc', '')), '') !~ '^[0-9]{13}$')
     or (nullif(btrim(coalesce(p->>'special_taxpayer', '')), '') !~ '^[0-9]{1,13}$')
     or (nullif(btrim(coalesce(p->>'withholding_agent', '')), '') !~ '^[1-9][0-9]{0,7}$')
     or char_length(coalesce(p->>'trade_name', '')) > 300
     or coalesce(jsonb_typeof(p->'tourism_registry'), 'null') not in ('boolean', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa la dirección de la matriz, los porcentajes, el tope y los números de resolución.');
  end if;
  v_tourism := coalesce(case when jsonb_typeof(p->'tourism_registry') = 'boolean'
                             then (p->>'tourism_registry')::boolean end, false);
  select * into v_old from public.sri_issuer_settings where legal_entity_id = v_entity for update;
  -- 2.5 (SA-2): con catastro (y licencia vigente) la factura usa la tarifa
  -- turística; sin fila, el emisor no tenía catastro. B9.1 (S15): el recargo
  -- de servicio y el tope de consumidor final también cambian lo que se
  -- factura (sin fila, los de fábrica: 0 % y 50 USD).
  v_legal := v_tourism is distinct from coalesce(v_old.tourism_registry, false)
             or v_luaf is distinct from v_old.luaf_until
             or round(v_pct, 2) is distinct from coalesce(v_old.service_charge_pct, 0)
             or round(v_cap, 2) is distinct from coalesce(v_old.final_consumer_cap, 50);
  if v_legal then
    -- Sin motivo, el pedido no pasó por el cuadro de la reautenticación: se
    -- pide aunque la sesión ya sea fuerte (los 5 minutos después de entrar al
    -- panel con el código), así el panel abre el cuadro y no un error sin
    -- campo para el motivo.
    if v_reason = '' or not public.recent_strong_auth() then
      return public.reauth_required();
    end if;
    if char_length(v_reason) not between c_reason_min and c_reason_max then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
    end if;
  end if;
  insert into public.sri_issuer_settings as s (
    legal_entity_id, trade_name, head_office_address, special_taxpayer, withholding_agent,
    environment, tourism_registry, luaf_until, service_charge_pct, final_consumer_cap,
    card_payment_code, provider_ruc, sender_email, copy_email, cert_warning_days, updated_by)
  values (
    v_entity, nullif(btrim(coalesce(p->>'trade_name', '')), ''), v_addr,
    nullif(btrim(coalesce(p->>'special_taxpayer', '')), ''), nullif(btrim(coalesce(p->>'withholding_agent', '')), ''),
    1, v_tourism, v_luaf,
    round(v_pct, 2), round(v_cap, 2), coalesce(p->>'card_payment_code', '19'),
    nullif(btrim(coalesce(p->>'provider_ruc', '')), ''),
    nullif(btrim(coalesce(p->>'sender_email', '')), ''), nullif(btrim(coalesce(p->>'copy_email', '')), ''),
    v_days, auth.uid())
  on conflict (legal_entity_id) do update set
    trade_name = excluded.trade_name, head_office_address = excluded.head_office_address,
    special_taxpayer = excluded.special_taxpayer, withholding_agent = excluded.withholding_agent,
    tourism_registry = excluded.tourism_registry, luaf_until = excluded.luaf_until,
    service_charge_pct = excluded.service_charge_pct, final_consumer_cap = excluded.final_consumer_cap,
    card_payment_code = excluded.card_payment_code, provider_ruc = excluded.provider_ruc,
    sender_email = excluded.sender_email, copy_email = excluded.copy_email,
    cert_warning_days = excluded.cert_warning_days, updated_at = now(), updated_by = auth.uid();
  perform public.log_audit('sri.issuer_saved', 'legal_entity', v_entity::text,
    case when v_legal
         then jsonb_build_object('tourism_registry_from', coalesce(v_old.tourism_registry, false),
                                 'tourism_registry_to', v_tourism,
                                 'luaf_until_from', v_old.luaf_until, 'luaf_until_to', v_luaf,
                                 'service_charge_pct_from', coalesce(v_old.service_charge_pct, 0),
                                 'service_charge_pct_to', round(v_pct, 2),
                                 'final_consumer_cap_from', coalesce(v_old.final_consumer_cap, 50),
                                 'final_consumer_cap_to', round(v_cap, 2),
                                 'reason', v_reason)
         else '{}'::jsonb end);
  return jsonb_build_object('ok', true, 'id', v_entity);
exception when invalid_text_representation then
  return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa los datos del emisor.');
end $$;

revoke all on function public.save_sri_issuer(jsonb) from public, anon;
grant execute on function public.save_sri_issuer(jsonb) to authenticated;

create or replace function public.save_branch(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id      uuid := public.try_uuid(p->>'id');
  v_entity  uuid := public.try_uuid(p->>'legal_entity_id');
  v_unit    uuid := public.try_uuid(p->>'org_unit_id');
  v_name    text := btrim(coalesce(p->>'name', ''));
  v_address text := nullif(btrim(coalesce(p->>'address', '')), '');
  v_city    text := nullif(btrim(coalesce(p->>'city', '')), '');
  v_status  text := coalesce(nullif(p->>'status', ''), 'active');
  -- 6.1: las mesas y si recibe pedidos de la web; solo cambian si vienen.
  v_tables  int := public.try_int(p->>'table_count');
  -- B9.1 (S15): el motivo de mover la sucursal a otra entidad legal.
  v_reason  text := btrim(coalesce(p->>'reason', ''));
  v_moved   boolean;
  v_old     record;
  v_new     uuid;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia las sucursales.');
  end if;
  if char_length(v_name) not between 1 and 120
     or char_length(coalesce(v_address, '')) > 200 or char_length(coalesce(v_city, '')) > 80
     or v_status not in ('planned', 'active', 'temporarily_closed', 'closed')
     or (p->>'org_unit_id' is not null and p->>'org_unit_id' <> '' and
         (v_unit is null or not exists (select 1 from public.org_units
                                         where id = v_unit and tenant_id = public.current_tenant_id())))
     or (v_entity is not null and not exists (select 1 from public.legal_entities
                                               where id = v_entity and tenant_id = public.current_tenant_id())) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa el nombre, la dirección, el estado y la entidad legal de la sucursal.');
  end if;
  if (p ? 'table_count' and (v_tables is null or v_tables not between 1 and 200))
     or (p ? 'web_orders' and jsonb_typeof(p->'web_orders') is distinct from 'boolean') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las mesas van de 1 a 200, y «Recibe pedidos de la web» es sí o no.');
  end if;
  if exists (select 1 from public.branches
              where tenant_id = public.current_tenant_id()
                and lower(btrim(name)) = lower(v_name) and id is distinct from v_id) then
    return jsonb_build_object('ok', false, 'error', 'duplicate',
      'message', 'Ya hay una sucursal con ese nombre.');
  end if;
  if v_id is null then
    if not public.is_module_enabled('module_sucursales') then
      return jsonb_build_object('ok', false, 'error', 'module_disabled',
        'message', 'Para abrir otra sucursal enciende Sucursales en Configuración → Módulos.');
    end if;
    insert into public.branches (legal_entity_id, org_unit_id, name, address, city, status,
                                 table_count, web_orders)
    values (coalesce(v_entity, (select id from public.legal_entities
                                 where tenant_id = public.current_tenant_id() and is_default)),
            v_unit, v_name, v_address, v_city, v_status,
            coalesce(v_tables, 9), coalesce((p->>'web_orders')::boolean, false))
    returning id into v_new;
    insert into public.cash_registers (branch_id, name, kind)
    values (v_new, 'Caja principal', 'pos'), (v_new, 'Web', 'web');
    perform public.log_audit('branch.saved', 'branch', v_new::text,
      jsonb_build_object('name', v_name, 'status', v_status));
    return jsonb_build_object('ok', true, 'id', v_new);
  end if;
  select * into v_old from public.branches
   where id = v_id and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa sucursal no existe.');
  end if;
  -- La predeterminada atiende la web y los pedidos sin sucursal: no se cierra.
  if v_old.is_default and v_status <> 'active' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La sucursal principal no se puede cerrar: atiende los pedidos de la web.');
  end if;
  -- 6.1: la web sin local elegido va a la principal, así que ella siempre los recibe.
  if v_old.is_default and p ? 'web_orders' and not (p->>'web_orders')::boolean then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La sucursal principal siempre recibe los pedidos de la web.');
  end if;
  -- La factura del local y el turno de caja buscan una caja «pos» activa de
  -- la sucursal: no se abre sin una. (Las guardas de save_cash_register y
  -- delete_cash_register solo cuidan las ya abiertas; la principal nunca
  -- sale de 'active', así que esto no la toca.)
  if v_status = 'active' and v_old.status <> 'active'
     and not exists (select 1 from public.cash_registers
                      where branch_id = v_id and kind = 'pos' and active) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Activa una caja de la sucursal antes de abrirla.');
  end if;
  -- B9.1 (S15): mover la sucursal a otra entidad legal cambia quién factura
  -- lo que vende: pide la reautenticación fuerte y el motivo, como el
  -- régimen de la entidad.
  v_moved := v_entity is not null and v_entity is distinct from v_old.legal_entity_id;
  if v_moved then
    if v_reason = '' or not public.recent_strong_auth() then
      return public.reauth_required();
    end if;
    if char_length(v_reason) not between 3 and 300 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
    end if;
  end if;
  -- org_unit_id solo cambia si la clave viene en p (la ficha con Sucursales
  -- apagado no la manda); null explícito = sin nivel. Mover es de move_branch.
  update public.branches
     set name = v_name, address = v_address, city = v_city, status = v_status,
         org_unit_id = case when p ? 'org_unit_id' then v_unit else org_unit_id end,
         legal_entity_id = coalesce(v_entity, legal_entity_id),
         table_count = coalesce(v_tables, table_count),
         web_orders = case when p ? 'web_orders' then (p->>'web_orders')::boolean else web_orders end
   where id = v_id;
  perform public.log_audit(
    case when v_status is distinct from v_old.status then 'branch.status_changed' else 'branch.saved' end,
    'branch', v_id::text,
    (case when v_status is distinct from v_old.status
      then jsonb_build_object('name', v_name, 'from', v_old.status, 'to', v_status)
      else jsonb_build_object('name', v_name) end)
    || jsonb_strip_nulls(jsonb_build_object('table_count', v_tables, 'web_orders', p->'web_orders'))
    || case when v_moved
            then jsonb_build_object('legal_entity_from', v_old.legal_entity_id,
                                    'legal_entity_to', v_entity, 'reason', v_reason)
            else '{}'::jsonb end);
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

revoke all on function public.save_branch(jsonb) from public, anon;
grant execute on function public.save_branch(jsonb) to authenticated;
