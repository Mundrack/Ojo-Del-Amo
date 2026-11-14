-- =====================================================================
-- Fase 2 · arreglo de la IA: el tope semanal se cuida en la base
-- (docs/16 §8 y §11; revisión del 2026-10-15).
--
--   · ai_reserve: antes de cada llamada a la IA, la Edge Function ai-weekly
--     (y npm run ai:week) reserva su peor caso en ai_runs (estado
--     'reserva'), bajo un candado por negocio y solo si cabe en el tope con
--     lo de todas las invocaciones. Antes cada invocación leía lo gastado una
--     vez y seguía en memoria: el cron del lunes y un botón, o dos guiones
--     seguidos, podían pasar juntos el tope. ai_log_run cierra la reserva con
--     el costo real; si la función muere a mitad de una llamada, la reserva
--     queda a su peor caso (no se sabe cuánto cobró el proveedor).
--   · La variante y la reescritura apartan, en la misma reserva pero en su
--     propia columna (ai_runs.followup_usd), el peor caso del crítico que
--     las sigue. ai_log_run la suelta al cerrar; si la reserva queda huérfana
--     deja de contar a los 10 minutos: ese crítico nunca corrió.
--   · Lo gastado se cuenta por la semana real de Quito, por la hora de cada
--     corrida y no por la semana a la que se anotó: un guion de una
--     propuesta de la semana pasada también sale del dólar de esta semana
--     (ai_spent_this_week). week_start queda para el informe por semana.
--   · El tope va de 0 a 1,50 USD, lo que fijó el dueño (ai_weekly_cap_max);
--     un valor viejo fuera de rango se recorta al leerlo (ai_weekly_cap).
--   · ai_runs.duration_ms: cuánto tardó cada llamada, para medir el tiempo
--     del lote de los lunes (la función se corta a los 150 s).
--   · ai_budget_status: el tope y lo gastado, para npm run ai:week y para
--     Marketing → Contenido.
--   · Los montos llegan como números JSON con cualquier cantidad de decimales
--     (los precios de la caché dan 7 u 8) y se anotan redondeados hacia
--     arriba a 4 (ai_usd_ceil): lo anotado nunca queda por debajo de lo real.
--   · ai_save_week no pisa una semana lista con una corrida fallida: rehacerla
--     y fallar (por el tope, el tiempo o la IA) deja la anterior con su
--     resumen y sus propuestas sin decidir.
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) ai_runs: el estado 'reserva' y la duración de cada llamada
-- ---------------------------------------------------------------------
alter table public.ai_runs drop constraint if exists ai_runs_status_check;
alter table public.ai_runs add constraint ai_runs_status_check
  check (status in ('ok', 'fallido', 'tope', 'reserva'));
alter table public.ai_runs
  add column if not exists duration_ms integer check (duration_ms is null or duration_ms >= 0);
comment on column public.ai_runs.duration_ms is
  'Arreglo de la IA (2026-10-15): cuánto tardó la llamada en milisegundos (null si no hubo llamada).';
comment on column public.ai_runs.status is
  'ok, fallido, tope (frenada antes de llamar) o reserva (el peor caso apartado por ai_reserve hasta que ai_log_run anota el costo real).';
create index if not exists ai_runs_spent_idx on public.ai_runs (tenant_id, created_at);
-- La parte del crítico que sigue a la llamada, solo mientras la reserva está abierta.
alter table public.ai_runs
  add column if not exists followup_usd numeric(10,4) not null default 0;
alter table public.ai_runs drop constraint if exists ai_runs_followup_check;
alter table public.ai_runs add constraint ai_runs_followup_check
  check (followup_usd >= 0 and (followup_usd = 0 or status = 'reserva'));
comment on column public.ai_runs.followup_usd is
  'Revisión del 2026-10-15: el peor caso del crítico que sigue a la llamada (variante o reescritura), apartado con la reserva; ai_log_run lo pone en 0 al cerrarla y, si la reserva queda huérfana, deja de contar a los 10 minutos (ai_spent_this_week).';

-- ---------------------------------------------------------------------
-- 2) El tope y lo gastado, en un solo lugar
-- ---------------------------------------------------------------------
-- Lo que fijó el dueño (docs/16 §11): 1 USD por semana, hasta 1,50.
create or replace function public.ai_weekly_cap_max()
returns numeric
language sql immutable
set search_path = public
as $$
  select 1.5::numeric;
$$;
revoke all on function public.ai_weekly_cap_max() from public, anon, authenticated;

-- El tope de Configuración → Marketing; sin valor, el de fábrica (1 USD);
-- un valor viejo fuera de rango se recorta de 0 al máximo.
create or replace function public.ai_weekly_cap()
returns numeric
language sql stable
set search_path = public
as $$
  select least(greatest(coalesce(
           (select public.try_numeric(value #>> '{}') from public.app_settings
             where key = 'ai_weekly_budget_usd'),
           1), 0), public.ai_weekly_cap_max());
$$;
revoke all on function public.ai_weekly_cap() from public, anon, authenticated;

-- Lo gastado en la semana en curso de Quito (de lunes a domingo), por la
-- hora de cada corrida: corridas y reservas abiertas, anotadas a la semana
-- que sea. La parte del crítico de una reserva abierta (followup_usd) cuenta
-- solo mientras la llamada puede seguir viva: la de una reserva huérfana (la
-- función murió, no se pudo anotar o se cortó npm run ai:week) no deja
-- apartado toda la semana un crítico que nunca corrió; la parte de la
-- llamada sí queda a su peor caso.
create or replace function public.ai_spent_this_week()
returns numeric
language plpgsql stable
set search_path = public
as $$
declare
  -- Más que la vida de un worker de la Edge Function (150 s) y que una
  -- llamada de npm run ai:week (se corta a los 240 s).
  c_followup_hold constant interval := interval '10 minutes';
begin
  return (
    select coalesce(sum(cost_usd), 0)
         + coalesce(sum(followup_usd) filter (
             where status = 'reserva' and created_at > now() - c_followup_hold), 0)
      from public.ai_runs
     where tenant_id = public.current_tenant_id()
       and created_at >= (date_trunc('week', now() at time zone 'America/Guayaquil')
                          at time zone 'America/Guayaquil'));
end $$;
revoke all on function public.ai_spent_this_week() from public, anon, authenticated;

-- Un monto en USD tal como llega en el JSON: un número con cualquier
-- cantidad de decimales (el cliente manda los floats del cálculo: la lectura
-- de caché a 0,20 o la escritura a 6,25 por millón dan 7 u 8), redondeado
-- hacia arriba a 4 decimales como ai_runs.cost_usd. Null si no es un número
-- de 0 a 100. Se mira el tipo antes de convertir y el rango antes de
-- multiplicar; try_numeric no sirve aquí (corta en 6 decimales).
create or replace function public.ai_usd_ceil(p_value jsonb)
returns numeric
language plpgsql immutable
set search_path = public
as $$
declare
  c_scale   constant numeric := 10000;  -- 4 decimales, como ai_runs.cost_usd
  c_max_usd constant numeric := 100;
  v_raw     numeric;
begin
  if p_value is null or jsonb_typeof(p_value) <> 'number' then
    return null;
  end if;
  v_raw := p_value::numeric;
  if v_raw < 0 or v_raw > c_max_usd then
    return null;
  end if;
  return round(ceil(v_raw * c_scale) / c_scale, 4);
end $$;
revoke all on function public.ai_usd_ceil(jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) La reserva del peor caso antes de cada llamada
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
  if v_spent + v_usd + v_follow > v_cap then
    return jsonb_build_object('ok', false, 'error', 'tope',
      'message', format('Se pasaría el tope semanal: llevado %s + hasta %s > %s USD.',
                        round(v_spent, 3), round(v_usd + v_follow, 3), round(v_cap, 2)),
      'week_spent', v_spent);
  end if;
  insert into public.ai_runs (week_start, step, model, cost_usd, followup_usd, status)
  values (v_week, v_step, v_model, v_usd, v_follow, 'reserva')
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id, 'week_spent', v_spent + v_usd + v_follow);
end $$;
revoke all on function public.ai_reserve(jsonb) from public, anon;
grant execute on function public.ai_reserve(jsonb) to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 4) ai_log_run: cierra la reserva, guarda la duración y devuelve lo
--    gastado en la semana real
-- ---------------------------------------------------------------------
create or replace function public.ai_log_run(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_week   date;
  v_step   text;
  v_model  text;
  v_in     integer;
  v_out    integer;
  v_cost   numeric;
  v_status text;
  v_ms     integer;
  v_hold   uuid;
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
  if v_hold is not null then
    -- La reserva de ai_reserve pasa a ser la corrida, con lo que de verdad
    -- costó; la parte del crítico se suelta (él reserva la suya al llamar).
    update public.ai_runs
       set week_start = v_week, step = v_step, model = v_model,
           input_tokens = v_in, output_tokens = v_out, cost_usd = v_cost,
           followup_usd = 0, status = v_status, duration_ms = v_ms
     where id = v_hold and status = 'reserva'
       and tenant_id = public.current_tenant_id()
    returning id into v_id;
    if v_id is null then
      return jsonb_build_object('ok', false, 'error', 'not_found',
        'message', 'Esa reserva de la IA no existe o ya se cerró.');
    end if;
  else
    insert into public.ai_runs (week_start, step, model, input_tokens, output_tokens, cost_usd, status, duration_ms)
    values (v_week, v_step, v_model, v_in, v_out, v_cost, v_status, v_ms)
    returning id into v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'week_spent', public.ai_spent_this_week());
end $$;
revoke all on function public.ai_log_run(jsonb) from public, anon;
grant execute on function public.ai_log_run(jsonb) to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 4b) ai_save_week: una semana lista no se pisa con una corrida fallida
--     (lo demás, igual que en 20261013220000_h23b_ia_semanal.sql)
-- ---------------------------------------------------------------------
-- «Preparar otra vez» rehace una semana lista; si esa corrida falla (el
-- tope, la hora límite, la IA o el registro del gasto), guardarla dejaba la
-- semana «fallido», sin resumen y sin las propuestas por decidir, ya pagadas.
-- La condición va en el upsert (no en una consulta previa): dos guardados a
-- la vez no la saltan.
create or replace function public.ai_save_week(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_week      date;
  v_status    text;
  v_brief     uuid;
  v_proposal  jsonb;
  v_purchase  jsonb;
  v_item      uuid;
  v_qty       numeric;
  v_n         integer := 0;
  v_p         integer := 0;
begin
  if not public.ai_actor_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador guarda el lote semanal.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos de la semana no válidos.');
  end if;
  v_week := public.try_date(p->>'week_start');
  v_status := coalesce(p->>'status', 'listo');
  if v_week is null or extract(isodow from v_week) <> 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La semana empieza un lunes (AAAA-MM-DD).');
  end if;
  if v_status not in ('listo', 'fallido')
     or char_length(coalesce(p->>'summary_3_lines', '')) > 1200
     or jsonb_typeof(coalesce(p->'evidence', '[]'::jsonb)) <> 'array'
     or jsonb_typeof(coalesce(p->'proposals', '[]'::jsonb)) <> 'array'
     or jsonb_array_length(coalesce(p->'proposals', '[]'::jsonb)) > 5
     or jsonb_typeof(coalesce(p->'purchases', '[]'::jsonb)) <> 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El resumen, la evidencia, las propuestas (máximo 5) o las compras no tienen la forma esperada.');
  end if;

  insert into public.weekly_briefs (week_start, summary_3_lines, evidence, status)
  values (v_week, nullif(p->>'summary_3_lines', ''), coalesce(p->'evidence', '[]'::jsonb), v_status)
  on conflict (tenant_id, week_start) do update
     set summary_3_lines = excluded.summary_3_lines,
         evidence = excluded.evidence,
         status = excluded.status
   where not (public.weekly_briefs.status = 'listo' and excluded.status = 'fallido')
  returning id into v_brief;
  if v_brief is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La semana ya estaba lista: se conserva la anterior.');
  end if;

  -- Rehacer la semana no toca lo que el equipo ya decidió.
  delete from public.marketing_proposals where brief_id = v_brief and status = 'propuesta';
  for v_proposal in select * from jsonb_array_elements(coalesce(p->'proposals', '[]'::jsonb))
  loop
    perform public.ai_insert_proposal(v_brief, v_proposal, null);
    v_n := v_n + 1;
  end loop;

  for v_purchase in select * from jsonb_array_elements(coalesce(p->'purchases', '[]'::jsonb))
  loop
    v_item := public.try_uuid(v_purchase->>'inventory_item_id');
    v_qty := public.try_numeric(v_purchase->>'suggested_qty');
    continue when v_item is null or v_qty is null or v_qty < 0
      or not exists (select 1 from public.inventory_items where id = v_item);
    insert into public.purchase_recommendations (week_start, inventory_item_id, suggested_qty, coverage_days, reason)
    values (v_week, v_item, round(v_qty, 3), public.try_numeric(v_purchase->>'coverage_days'),
            left(v_purchase->>'reason', 600))
    on conflict (tenant_id, week_start, inventory_item_id) do update
       set suggested_qty = excluded.suggested_qty,
           coverage_days = excluded.coverage_days,
           reason = excluded.reason
     where public.purchase_recommendations.status = 'sugerida';
    v_p := v_p + 1;
  end loop;

  return jsonb_build_object('ok', true, 'brief_id', v_brief, 'proposals', v_n, 'purchases', v_p);
exception when sqlstate 'P0001' then
  return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', sqlerrm);
end $$;
revoke all on function public.ai_save_week(jsonb) from public, anon;
grant execute on function public.ai_save_week(jsonb) to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 5) ai_week_input: el tope recortado y lo gastado en la semana real
--    (lo demás, igual que en 20261013220000_h23b_ia_semanal.sql)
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
-- 6) ai_budget_status: el tope y lo gastado para npm run ai:week y para
--    Marketing → Contenido (con la sesión del dueño)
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
                            'spent', public.ai_spent_this_week());
end $$;
revoke all on function public.ai_budget_status() from public, anon;
grant execute on function public.ai_budget_status() to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 7) validate_app_setting: el tope semanal de la IA va de 0 a 1,50 USD
--    (lo demás, igual que en 20261013220000_h23b_ia_semanal.sql)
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
