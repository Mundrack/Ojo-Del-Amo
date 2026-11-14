-- =====================================================================
-- Fase 2 · fila 1.8 del plan del dueño («IA: topes»), docs/16 §8 y §11.
--
-- El dueño fijó 1 USD por semana (hasta 1,50, ya lo cuida la base desde
-- 20261015040000) y 6 USD por mes, los dos en Configuración → Marketing.
-- Esta migración agrega lo que faltaba:
--
--   · El tope mensual: app_settings 'ai_monthly_budget_usd' (6 por defecto,
--     de 0 a ai_monthly_cap_max() = 6). Lo gastado del mes es el del mes
--     calendario de Quito (desde el día 1 a las 00:00), contado igual que la
--     semana: por la hora de cada corrida, con las reservas abiertas y la
--     parte del crítico solo sus primeros 10 minutos (ai_spent_since, la
--     regla en un solo lugar). ai_reserve frena si la llamada no cabe en el
--     semanal O en el mensual, con error 'tope' y un campo 'cap'
--     ('semanal' | 'mensual') para que el panel diga cuál; si se pasan los
--     dos, dice el mensual, que no se libera el lunes.
--   · La nota del freno: ai_runs.note (texto de hasta 300, null por
--     defecto) guarda por qué una corrida se frenó o no sirvió (el tope, el
--     tiempo, la IA); ai_log_run la acepta validada. Marketing → Contenido la
--     muestra junto al estado de la semana.
--   · La reserva atada a la sesión que la abrió (revisión final,
--     IA-TOPE-01, y su revisión): ai_runs.reserved_by guarda la sesión del
--     token (session_id: el panel del dueño y npm run ai:week son sesiones
--     distintas aunque entren con la misma cuenta) o, si el token no es de
--     una sesión, su usuario o su rol ('service_role', la Edge Function), y
--     se conserva al cerrar (ai_reservation_owner, la regla en un solo
--     lugar).
--     ai_log_run solo cierra una reserva si la cierra esa misma sesión; si
--     no, responde not_found y no la toca. Antes la sesión del dueño (o un
--     XSS en el panel) podía cerrar a costo 0 la reserva del lunes o la de
--     npm run ai:week, y el costo real de esa llamada nunca entraba en el
--     tope.
--   · ai_budget_status y ai_week_input devuelven también el tope y lo
--     gastado del mes (month_cap, month_spent).
--
-- Las funciones redefinidas copian el cuerpo vigente de
-- 20261015040000_ia_tope_en_la_base.sql (ninguna migración posterior las
-- tocó) y cambian solo lo necesario. Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) ai_runs: la nota del freno y quién abrió la reserva
-- ---------------------------------------------------------------------
alter table public.ai_runs add column if not exists note text;
alter table public.ai_runs drop constraint if exists ai_runs_note_check;
alter table public.ai_runs add constraint ai_runs_note_check
  check (note is null or char_length(note) between 1 and 300);
comment on column public.ai_runs.note is
  'Fila 1.8 (2026-10-15): por qué la corrida se frenó o no sirvió (el tope semanal o mensual, el tiempo de la función, la IA), legible para el dueño; null si salió bien. Lo muestra Marketing → Contenido.';

alter table public.ai_runs add column if not exists reserved_by text;
alter table public.ai_runs drop constraint if exists ai_runs_reserved_by_check;
alter table public.ai_runs add constraint ai_runs_reserved_by_check
  check (reserved_by is null or char_length(reserved_by) between 1 and 64);
-- Toda reserva nueva tiene dueño. Se agrega NOT VALID: una reserva abierta
-- antes de esta migración (sin dueño) no la cierra nadie y queda a su peor
-- caso, del lado seguro del tope.
alter table public.ai_runs drop constraint if exists ai_runs_reserva_owner_check;
alter table public.ai_runs add constraint ai_runs_reserva_owner_check
  check (status <> 'reserva' or reserved_by is not null) not valid;
-- Si no queda ninguna de antes (una base nueva, o producción sin reservas
-- huérfanas), queda validada del todo.
do $$
begin
  alter table public.ai_runs validate constraint ai_runs_reserva_owner_check;
exception when check_violation then
  raise notice 'ai_runs_reserva_owner_check queda sin validar: hay reservas abiertas de antes, sin dueño.';
end $$;
comment on column public.ai_runs.reserved_by is
  'Revisión final IA-TOPE-01 (2026-10-15): qué sesión abrió la reserva (ai_reservation_owner): el session_id del token (el panel del dueño y npm run ai:week son sesiones distintas), o si el token no es de una sesión, el usuario o el rol (service_role, la Edge Function ai-weekly); se conserva al cerrarla. ai_log_run solo cierra una reserva de esa misma sesión. Null en las corridas que no fueron reserva.';

-- ---------------------------------------------------------------------
-- 2) El tope mensual
-- ---------------------------------------------------------------------
-- Lo que fijó el dueño (docs/16 §11): 6 USD por mes.
create or replace function public.ai_monthly_cap_max()
returns numeric
language sql immutable
set search_path = public
as $$
  select 6::numeric;
$$;
revoke all on function public.ai_monthly_cap_max() from public, anon, authenticated;

-- El tope de Configuración → Marketing; sin valor, el de fábrica (6 USD);
-- un valor fuera de rango se recorta de 0 al máximo.
create or replace function public.ai_monthly_cap()
returns numeric
language sql stable
set search_path = public
as $$
  select least(greatest(coalesce(
           (select public.try_numeric(value #>> '{}') from public.app_settings
             where key = 'ai_monthly_budget_usd'),
           6), 0), public.ai_monthly_cap_max());
$$;
revoke all on function public.ai_monthly_cap() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) Lo gastado desde un instante: la regla de la semana y la del mes en
--    un solo lugar
-- ---------------------------------------------------------------------
-- Corridas y reservas abiertas con created_at desde p_from, anotadas a la
-- semana que sea. La parte del crítico de una reserva abierta
-- (followup_usd) cuenta solo mientras la llamada puede seguir viva: la de
-- una reserva huérfana (la función murió, no se pudo anotar o se cortó npm
-- run ai:week) no deja apartado un crítico que nunca corrió; la parte de la
-- llamada sí queda a su peor caso. Sin p_from no hay cuenta: se lanza un
-- error (el tope nunca se mira con un gasto inventado).
create or replace function public.ai_spent_since(p_from timestamptz)
returns numeric
language plpgsql stable
set search_path = public
as $$
declare
  -- Más que la vida de un worker de la Edge Function (150 s) y que una
  -- llamada de npm run ai:week (se corta a los 240 s).
  c_followup_hold constant interval := interval '10 minutes';
begin
  if p_from is null then
    raise exception 'ai_spent_since: falta desde cuándo se cuenta lo gastado';
  end if;
  return (
    select coalesce(sum(cost_usd), 0)
         + coalesce(sum(followup_usd) filter (
             where status = 'reserva' and created_at > now() - c_followup_hold), 0)
      from public.ai_runs
     where tenant_id = public.current_tenant_id()
       and created_at >= p_from);
end $$;
revoke all on function public.ai_spent_since(timestamptz) from public, anon, authenticated;

-- Lo gastado en la semana en curso de Quito (desde el lunes 00:00), por la
-- hora de cada corrida (lo mismo que en 20261015040000, ahora con
-- ai_spent_since).
create or replace function public.ai_spent_this_week()
returns numeric
language sql stable
set search_path = public
as $$
  select public.ai_spent_since(
           date_trunc('week', now() at time zone 'America/Guayaquil')
           at time zone 'America/Guayaquil');
$$;
revoke all on function public.ai_spent_this_week() from public, anon, authenticated;

-- Lo gastado en el mes calendario en curso de Quito (desde el día 1 a las
-- 00:00), por la hora de cada corrida.
create or replace function public.ai_spent_this_month()
returns numeric
language sql stable
set search_path = public
as $$
  select public.ai_spent_since(
           date_trunc('month', now() at time zone 'America/Guayaquil')
           at time zone 'America/Guayaquil');
$$;
revoke all on function public.ai_spent_this_month() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 4) De quién es una reserva: la sesión del token
-- ---------------------------------------------------------------------
-- IA-TOPE-01 y su revisión: una reserva es de la SESIÓN que la abrió, no del
-- usuario. El panel del dueño y npm run ai:week entran con la misma cuenta,
-- pero cada inicio de sesión de Supabase Auth lleva su propio session_id en
-- el token (y lo conserva al refrescarlo): así un XSS en el panel no cierra a
-- costo 0 la reserva del script mientras corre. Un token que no es de una
-- sesión (el de service_role, la Edge Function) no trae session_id: cuenta su
-- usuario o, sin usuario, su rol. El session_id se valida antes de usarlo (un
-- uuid, try_uuid): uno raro cae al usuario y nunca rompe el largo de
-- reserved_by. La usan ai_reserve al abrir y ai_log_run al cerrar.
create or replace function public.ai_reservation_owner()
returns text
language sql stable
set search_path = public
as $$
  select coalesce(public.try_uuid(auth.jwt() ->> 'session_id')::text,
                  auth.uid()::text, auth.role());
$$;
revoke all on function public.ai_reservation_owner() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 5) La reserva: el semanal y el mensual, y la sesión que la abrió
--    (lo demás, igual que en 20261015040000)
-- ---------------------------------------------------------------------
create or replace function public.ai_reserve(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_week   date;
  v_step   text;
  v_model  text;
  v_usd    numeric;
  v_follow numeric;
  v_cap    numeric;
  v_spent  numeric;
  v_mcap   numeric;
  v_mspent numeric;
  v_id     uuid;
begin
  if not public.ai_actor_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador gasta en la IA.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos de la reserva no válidos.');
  end if;
  v_week := public.try_date(p->>'week_start');
  v_step := nullif(trim(coalesce(p->>'step', '')), '');
  v_model := nullif(trim(coalesce(p->>'model', '')), '');
  -- Hacia arriba: la reserva nunca queda por debajo del peor caso.
  v_usd := public.ai_usd_ceil(p->'usd');
  -- El peor caso del crítico que sigue (la variante y la reescritura), si
  -- viene: se aparta con la llamada, en su propia columna.
  v_follow := case when p->'followup_usd' is null then 0
                   else public.ai_usd_ceil(p->'followup_usd') end;
  if v_week is null or v_step is null or char_length(v_step) > 40
     or (v_model is not null and char_length(v_model) > 80)
     or v_usd is null or v_usd <= 0 or v_follow is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos de la reserva no válidos.');
  end if;
  -- Un candado por negocio hasta el final de la transacción: las reservas se
  -- miran y se anotan de a una, así dos invocaciones no pasan juntas el tope.
  perform pg_advisory_xact_lock(hashtextextended('ai_reserve:' || public.current_tenant_id()::text, 0));
  v_cap := public.ai_weekly_cap();
  v_spent := public.ai_spent_this_week();
  v_mcap := public.ai_monthly_cap();
  v_mspent := public.ai_spent_this_month();
  -- El mensual primero: si se pasan los dos, se dice el que no se libera el
  -- lunes. 'cap' dice cuál frenó, para el panel y npm run ai:week.
  if v_mspent + v_usd + v_follow > v_mcap then
    return jsonb_build_object('ok', false, 'error', 'tope', 'cap', 'mensual',
      'message', format('Se pasaría el tope mensual: llevado %s + hasta %s > %s USD.',
                        round(v_mspent, 3), round(v_usd + v_follow, 3), round(v_mcap, 2)),
      'week_spent', v_spent, 'month_spent', v_mspent);
  end if;
  if v_spent + v_usd + v_follow > v_cap then
    return jsonb_build_object('ok', false, 'error', 'tope', 'cap', 'semanal',
      'message', format('Se pasaría el tope semanal: llevado %s + hasta %s > %s USD.',
                        round(v_spent, 3), round(v_usd + v_follow, 3), round(v_cap, 2)),
      'week_spent', v_spent, 'month_spent', v_mspent);
  end if;
  -- Quién la abre (IA-TOPE-01): la sesión del dueño o la del script, o la
  -- Edge Function por su rol (ai_reservation_owner). ai_actor_allowed ya
  -- garantiza que hay un dueño o service_role.
  insert into public.ai_runs (week_start, step, model, cost_usd, followup_usd, status, reserved_by)
  values (v_week, v_step, v_model, v_usd, v_follow, 'reserva',
          public.ai_reservation_owner())
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id,
                            'week_spent', v_spent + v_usd + v_follow,
                            'month_spent', v_mspent + v_usd + v_follow);
end $$;
revoke all on function public.ai_reserve(jsonb) from public, anon;
grant execute on function public.ai_reserve(jsonb) to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 6) ai_log_run: la nota validada y la reserva solo de la sesión que la
--    abrió (lo demás, igual que en 20261015040000)
-- ---------------------------------------------------------------------
create or replace function public.ai_log_run(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- El largo de ai_runs.note (ai_runs_note_check).
  c_note_max constant integer := 300;
  v_week   date;
  v_step   text;
  v_model  text;
  v_in     integer;
  v_out    integer;
  v_cost   numeric;
  v_status text;
  v_ms     integer;
  v_hold   uuid;
  v_note   text;
  v_id     uuid;
begin
  if not public.ai_actor_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador registra corridas de la IA.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos de la corrida no válidos.');
  end if;
  v_week := public.try_date(p->>'week_start');
  v_step := nullif(trim(coalesce(p->>'step', '')), '');
  v_model := nullif(trim(coalesce(p->>'model', '')), '');
  v_in := public.try_int(p->>'input_tokens');
  v_out := public.try_int(p->>'output_tokens');
  -- Hacia arriba: el gasto anotado nunca queda por debajo del real.
  v_cost := public.ai_usd_ceil(p->'cost_usd');
  v_status := coalesce(p->>'status', 'ok');
  v_ms := public.try_int(p->>'duration_ms');
  v_hold := public.try_uuid(p->>'reservation_id');
  if v_week is null or v_step is null or char_length(v_step) > 40
     or (v_model is not null and char_length(v_model) > 80)
     or v_in is null or v_in < 0 or v_out is null or v_out < 0
     or v_cost is null
     or v_status not in ('ok', 'fallido', 'tope')
     or (p->>'duration_ms' is not null and (v_ms is null or v_ms < 0))
     or (p->>'reservation_id' is not null and v_hold is null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos de la corrida no válidos.');
  end if;
  -- La nota del freno: un texto (o null) de hasta 300 caracteres; se mira el
  -- tipo antes de leerla y sin espacios a los lados; vacía es sin nota.
  v_note := case when jsonb_typeof(p->'note') = 'string'
                 then nullif(btrim(p->>'note'), '') end;
  if (p->'note' is not null and jsonb_typeof(p->'note') not in ('string', 'null'))
     or char_length(v_note) > c_note_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('La nota de la corrida es un texto de hasta %s caracteres.', c_note_max));
  end if;
  if v_hold is not null then
    -- La reserva de ai_reserve pasa a ser la corrida, con lo que de verdad
    -- costó; la parte del crítico se suelta (él reserva la suya al llamar).
    -- Solo la cierra la sesión que la abrió (IA-TOPE-01): otra, aunque sea
    -- del mismo dueño, recibe not_found y la reserva sigue a su peor caso.
    -- Con «=», una reserva sin dueño (anterior a esta migración) no la
    -- cierra nadie.
    update public.ai_runs
       set week_start = v_week, step = v_step, model = v_model,
           input_tokens = v_in, output_tokens = v_out, cost_usd = v_cost,
           followup_usd = 0, status = v_status, duration_ms = v_ms, note = v_note
     where id = v_hold and status = 'reserva'
       and tenant_id = public.current_tenant_id()
       and reserved_by = public.ai_reservation_owner()
    returning id into v_id;
    if v_id is null then
      return jsonb_build_object('ok', false, 'error', 'not_found',
        'message', 'Esa reserva de la IA no existe o ya se cerró.');
    end if;
  else
    insert into public.ai_runs (week_start, step, model, input_tokens, output_tokens, cost_usd, status, duration_ms, note)
    values (v_week, v_step, v_model, v_in, v_out, v_cost, v_status, v_ms, v_note)
    returning id into v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id,
                            'week_spent', public.ai_spent_this_week(),
                            'month_spent', public.ai_spent_this_month());
end $$;
revoke all on function public.ai_log_run(jsonb) from public, anon;
grant execute on function public.ai_log_run(jsonb) to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 7) ai_budget_status: también el tope y lo gastado del mes
-- ---------------------------------------------------------------------
create or replace function public.ai_budget_status()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if not public.ai_actor_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador ve el gasto de la IA.');
  end if;
  return jsonb_build_object('ok', true, 'cap', public.ai_weekly_cap(),
                            'spent', public.ai_spent_this_week(),
                            'month_cap', public.ai_monthly_cap(),
                            'month_spent', public.ai_spent_this_month());
end $$;
revoke all on function public.ai_budget_status() from public, anon;
grant execute on function public.ai_budget_status() to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 8) ai_week_input: también el tope y lo gastado del mes, para la cuenta
--    local de la Edge Function (lo demás, igual que en 20261015040000)
-- ---------------------------------------------------------------------
create or replace function public.ai_week_input(p_week_start date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_coverage_weeks constant integer := 4;
  v_from   date;
  v_to     date;
  v_tenant uuid := public.current_tenant_id();
  v_brief  record;
begin
  if p_week_start is null or extract(isodow from p_week_start) <> 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La semana empieza un lunes (AAAA-MM-DD).');
  end if;
  v_from := p_week_start - 7;
  v_to := p_week_start - 1;
  select id, status into v_brief from public.weekly_briefs
   where tenant_id = v_tenant and week_start = p_week_start;
  return jsonb_build_object(
    'ok', true,
    'week_start', p_week_start,
    'from', v_from,
    'to', v_to,
    'posts', coalesce((
      select jsonb_agg(to_jsonb(r) || jsonb_build_object('caption_public', cp.caption_public))
        from public.competitor_board_rows(v_from, v_to) r
        join public.competitor_posts cp on cp.id = r.id), '[]'::jsonb),
    'sales', coalesce((
      select jsonb_agg(jsonb_build_object(
               'menu_item_id', t.menu_item_id, 'name', t.name, 'units', t.units, 'revenue', t.revenue
             ) order by t.units desc, t.revenue desc, t.name)
        from (
          select oi.menu_item_id,
                 min(coalesce(m.name, oi.name)) as name,
                 sum(oi.quantity)::int          as units,
                 round(sum(oi.subtotal), 2)     as revenue
            from public.mkt_orders(v_from, v_to, '{}'::jsonb) mo
            join public.order_items oi on oi.order_id = mo.order_id
            left join public.menu_items m on m.id = oi.menu_item_id
           group by oi.menu_item_id
        ) t), '[]'::jsonb),
    'coverage', coalesce((
      select jsonb_agg(to_jsonb(r)) from public.inventory_coverage_rows(c_coverage_weeks) r), '[]'::jsonb),
    'profile', (select to_jsonb(mp) - 'tenant_id' - 'updated_at' - 'updated_by'
                  from public.marketing_profile mp where mp.tenant_id = v_tenant),
    'cap', public.ai_weekly_cap(),
    'spent', public.ai_spent_this_week(),
    'month_cap', public.ai_monthly_cap(),
    'month_spent', public.ai_spent_this_month(),
    'existing', case when v_brief.id is null then null
                     else jsonb_build_object('brief_id', v_brief.id, 'status', v_brief.status) end,
    'scripts_used', (select count(*) from public.proposal_scripts ps
                       join public.marketing_proposals mp on mp.id = ps.proposal_id
                      where mp.brief_id = v_brief.id),
    'variants_used', (select count(*) from public.marketing_proposals
                       where brief_id = v_brief.id and variant_of is not null),
    'quotas', public.ai_quotas(),
    'notify_email', nullif(coalesce((select value #>> '{}' from public.app_settings
                                      where key = 'ai_notify_email'), ''), ''),
    'business', coalesce((select trade_name from public.business_profile
                           where tenant_id = v_tenant), 'El negocio')
  );
end $$;
revoke all on function public.ai_week_input(date) from public, anon, authenticated;
grant execute on function public.ai_week_input(date) to service_role;

-- ---------------------------------------------------------------------
-- 9) validate_app_setting: el tope mensual de la IA va de 0 a 6 USD
--    (lo demás, igual que en 20261015040000)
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
  end if;
  return 'Clave de configuración desconocida.';
end $$;

revoke all on function public.validate_app_setting(text, jsonb) from public, anon, authenticated;

-- El tope de fábrica (6 USD), como el semanal en H21; si ya hay un valor, se respeta.
insert into public.app_settings (key, value) values ('ai_monthly_budget_usd', '6'::jsonb)
  on conflict (key) do nothing;
