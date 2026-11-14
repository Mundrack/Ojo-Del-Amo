-- =====================================================================
-- H23b · IA-D: la automatización del lote semanal (docs/16 §8, docs/21 H23).
--
--   · El lote corre en la Edge Function ai-weekly (regla S14: la clave de la
--     IA vive en Vault, la pone el dueño en Integraciones y nunca sale del
--     servidor). La despierta pg_cron los lunes a las 06:00 de Quito por
--     jobs_dispatch, o el dueño con su sesión desde Marketing → Contenido.
--   · ai_actor_allowed(): las RPC de escritura de H22 (ai_log_run,
--     ai_save_week, ai_save_script) aceptan al dueño o a service_role (la
--     función), con el mismo cuerpo. El alta de cada propuesta sale a
--     ai_insert_proposal para que la variante (ai_add_proposal) valide igual.
--   · ai_week_input: todo lo que el lote necesita de una semana en una sola
--     lectura (tablero, ventas, cobertura, perfil, tope, gasto, cupos), solo
--     service_role. ai_proposal_context: una propuesta y su semana, para los
--     guiones y las variantes.
--   · marketing_proposals.variant_of: de qué propuesta salió una variante.
--   · ai_notify_email (app_settings): a quién avisar por correo cuando la
--     semana queda lista (DR25, por Integraciones → Correo).
--   · jobs_dispatch conoce 'ai-weekly' y no despierta la función si la semana
--     ya está lista (idempotencia también en el despertador).
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Quién puede escribir el lote: el dueño o la Edge Function (service_role)
-- ---------------------------------------------------------------------
create or replace function public.ai_actor_allowed()
returns boolean
language sql stable security definer
set search_path = public
as $$
  select public.is_admin() or coalesce(auth.role() = 'service_role', false);
$$;
revoke all on function public.ai_actor_allowed() from public, anon, authenticated;

-- Los cupos de la semana (docs/16 §4): guiones y variantes pedidos a mano.
create or replace function public.ai_quotas()
returns jsonb
language sql immutable
set search_path = public
as $$
  select jsonb_build_object('scripts_per_week', 5, 'variants_per_week', 3);
$$;
revoke all on function public.ai_quotas() from public, anon, authenticated;

alter table public.marketing_proposals
  add column if not exists variant_of uuid references public.marketing_proposals(id) on delete set null;
comment on column public.marketing_proposals.variant_of is
  'H23b: la propuesta de la que salió esta variante (pedida a mano, con cupo semanal).';

-- ---------------------------------------------------------------------
-- 2) El alta de una propuesta (la usan ai_save_week y ai_add_proposal)
-- ---------------------------------------------------------------------
create or replace function public.ai_insert_proposal(p_brief uuid, p jsonb, p_variant_of uuid)
returns uuid
language plpgsql
set search_path = public
as $$
declare
  v_effort text := p->>'effort';
  v_menu   uuid := public.try_uuid(p->>'menu_item_id');
  v_id     uuid;
begin
  if v_menu is not null and not exists (select 1 from public.menu_items where id = v_menu) then
    v_menu := null;
  end if;
  begin
    insert into public.marketing_proposals (
      brief_id, title, format, hook, script_outline, best_time, effort, menu_item_id,
      why, evidence, rubric_score, variant_of
    ) values (
      p_brief,
      p->>'title',
      nullif(p->>'format', ''),
      nullif(p->>'hook', ''),
      nullif(p->>'script_outline', ''),
      nullif(p->>'best_time', ''),
      case when v_effort in ('bajo', 'medio', 'alto') then v_effort end,
      v_menu,
      nullif(p->>'why', ''),
      case when jsonb_typeof(p->'evidence') = 'array' then p->'evidence' else '[]'::jsonb end,
      public.try_int(p->>'rubric_score'),
      p_variant_of
    ) returning id into v_id;
  exception when check_violation or not_null_violation then
    raise exception 'Propuesta no válida: %', left(coalesce(p->>'title', '(sin título)'), 80)
      using errcode = 'P0001';
  end;
  return v_id;
end $$;
revoke all on function public.ai_insert_proposal(uuid, jsonb, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) Las RPC de H22, ahora también para la Edge Function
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
  v_cost := public.try_numeric(p->>'cost_usd');
  v_status := coalesce(p->>'status', 'ok');
  if v_week is null or v_step is null or char_length(v_step) > 40
     or (v_model is not null and char_length(v_model) > 80)
     or v_in is null or v_in < 0 or v_out is null or v_out < 0
     or v_cost is null or v_cost < 0 or v_cost > 100
     or v_status not in ('ok', 'fallido', 'tope') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos de la corrida no válidos.');
  end if;
  insert into public.ai_runs (week_start, step, model, input_tokens, output_tokens, cost_usd, status)
  values (v_week, v_step, v_model, v_in, v_out, round(v_cost, 4), v_status)
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id,
    'week_spent', (select coalesce(sum(cost_usd), 0) from public.ai_runs
                    where tenant_id = public.current_tenant_id() and week_start = v_week));
end $$;
revoke all on function public.ai_log_run(jsonb) from public, anon;
grant execute on function public.ai_log_run(jsonb) to authenticated, service_role;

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
  returning id into v_brief;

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

create or replace function public.ai_save_script(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_proposal uuid;
  v_duration integer;
begin
  if not public.ai_actor_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador guarda guiones.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos del guion no válidos.');
  end if;
  v_proposal := public.try_uuid(p->>'proposal_id');
  v_duration := public.try_int(p->>'duration_s');
  if v_proposal is null
     or jsonb_typeof(coalesce(p->'scenes', 'null'::jsonb)) <> 'array'
     or jsonb_array_length(p->'scenes') = 0
     or jsonb_typeof(coalesce(p->'hashtags', '[]'::jsonb)) <> 'array'
     or char_length(coalesce(p->>'caption', '')) > 2200
     or (v_duration is not null and v_duration not between 1 and 600) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El guion necesita escenas, un texto de máximo 2200 caracteres y una duración de 1 a 600 segundos.');
  end if;
  if not exists (select 1 from public.marketing_proposals
                  where id = v_proposal and status = 'aprobada'
                    and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Solo se escriben guiones de propuestas aprobadas.');
  end if;
  insert into public.proposal_scripts (proposal_id, scenes, caption, hashtags, duration_s)
  values (v_proposal, p->'scenes', nullif(p->>'caption', ''), coalesce(p->'hashtags', '[]'::jsonb), v_duration)
  on conflict (proposal_id) do update
     set scenes = excluded.scenes, caption = excluded.caption,
         hashtags = excluded.hashtags, duration_s = excluded.duration_s;
  return jsonb_build_object('ok', true, 'proposal_id', v_proposal);
end $$;
revoke all on function public.ai_save_script(jsonb) from public, anon;
grant execute on function public.ai_save_script(jsonb) to authenticated, service_role;

-- Una variante pedida a mano: entra como propuesta nueva de la misma semana,
-- enlazada a la original. El cupo lo mira la Edge Function antes de gastar.
create or replace function public.ai_add_proposal(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_brief uuid := public.try_uuid(p->>'brief_id');
  v_of    uuid := public.try_uuid(p->>'variant_of');
  v_id    uuid;
begin
  if not public.ai_actor_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador guarda propuestas.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' or v_brief is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos de la propuesta no válidos.');
  end if;
  if not exists (select 1 from public.weekly_briefs
                  where id = v_brief and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa semana no existe.');
  end if;
  if v_of is not null and not exists (select 1 from public.marketing_proposals
                                       where id = v_of and brief_id = v_brief) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'La propuesta original no es de esa semana.');
  end if;
  if (select count(*) from public.marketing_proposals where brief_id = v_brief and variant_of is not null)
     >= (public.ai_quotas()->>'variants_per_week')::int then
    return jsonb_build_object('ok', false, 'error', 'quota',
      'message', 'Ya se pidieron las variantes de esta semana.');
  end if;
  v_id := public.ai_insert_proposal(v_brief, p->'proposal', v_of);
  return jsonb_build_object('ok', true, 'id', v_id);
exception when sqlstate 'P0001' then
  return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', sqlerrm);
end $$;
revoke all on function public.ai_add_proposal(jsonb) from public, anon;
grant execute on function public.ai_add_proposal(jsonb) to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 4) Lo que el lote lee de una semana, en una sola llamada (solo service_role)
-- ---------------------------------------------------------------------
-- La semana se guarda bajo su lunes y analiza los siete días anteriores
-- (lunes a domingo), como npm run ai:week. Las ventas salen de mkt_orders
-- (la misma regla que Marketing → Platos) y la cobertura de
-- inventory_coverage_rows (H21), sin pasar por las RPC del panel, que
-- exigen la sesión del dueño.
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
    'cap', coalesce((select public.try_numeric(value #>> '{}') from public.app_settings
                      where key = 'ai_weekly_budget_usd'), 1),
    'spent', coalesce((select sum(cost_usd) from public.ai_runs
                        where tenant_id = v_tenant and week_start = p_week_start), 0),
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

-- Una propuesta con su semana, para escribir su guion o pedir una variante.
create or replace function public.ai_proposal_context(p_proposal_id uuid)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select case when mp.id is null then
           jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa propuesta no existe.')
         else jsonb_build_object(
           'ok', true,
           'week_start', wb.week_start,
           'brief_id', wb.id,
           'has_script', exists (select 1 from public.proposal_scripts ps where ps.proposal_id = mp.id),
           'proposal', jsonb_build_object(
             'id', mp.id, 'title', mp.title, 'format', mp.format, 'hook', mp.hook,
             'script_outline', mp.script_outline, 'best_time', mp.best_time, 'effort', mp.effort,
             'why', mp.why, 'evidence', mp.evidence, 'status', mp.status,
             'menu_item', (select m.name from public.menu_items m where m.id = mp.menu_item_id))
         ) end
    from (select p_proposal_id as id) q
    left join public.marketing_proposals mp on mp.id = q.id and mp.tenant_id = public.current_tenant_id()
    left join public.weekly_briefs wb on wb.id = mp.brief_id;
$$;
revoke all on function public.ai_proposal_context(uuid) from public, anon, authenticated;
grant execute on function public.ai_proposal_context(uuid) to service_role;

-- ---------------------------------------------------------------------
-- 5) El correo de avisos (DR25) en app_settings
-- ---------------------------------------------------------------------
insert into public.app_settings (key, value) values ('ai_notify_email', '""'::jsonb)
on conflict (key) do nothing;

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
    if jsonb_typeof(p_value) = 'number' and public.try_numeric(v) between 0 and 50 then return null; end if;
    return 'El tope semanal de la IA va de 0 a 50 dólares.';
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

-- ---------------------------------------------------------------------
-- 6) El despertador: lunes 06:00 de Quito (11:00 UTC), solo si falta la semana
-- ---------------------------------------------------------------------
create or replace function public.jobs_dispatch(p_function text)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_base  text;
  v_token text;
begin
  if p_function not in ('sri-invoices', 'receipt-cleanup', 'compliance-reminders', 'ai-weekly') then
    return;
  end if;
  -- Solo si hay algo que hacer: la cola del SRI, archivos por borrar,
  -- recordatorios por mandar o una semana de la IA que todavía no está lista.
  if p_function = 'sri-invoices' and (not public.is_module_enabled('module_facturacion')
     or cardinality(public.sri_due_invoices(1)) = 0) then
    return;
  end if;
  if p_function = 'receipt-cleanup'
     and not exists (select 1 from public.receipt_cleanup_queue where processed_at is null)
     and jsonb_array_length(public.invoices_expired(1)) = 0
     and jsonb_array_length(public.employee_documents_to_remove(1)) = 0
     and jsonb_array_length(public.compliance_receipts_to_remove(1)) = 0 then
    return;
  end if;
  if p_function = 'compliance-reminders' and not public.compliance_reminders_pending() then
    return;
  end if;
  if p_function = 'ai-weekly' and exists (
       select 1 from public.weekly_briefs
        where tenant_id = public.current_tenant_id()
          and week_start = (date_trunc('week', now() at time zone 'America/Guayaquil'))::date
          and status = 'listo') then
    return;
  end if;
  select decrypted_secret into v_base from vault.decrypted_secrets where name = 'jobs_base_url';
  select decrypted_secret into v_token from vault.decrypted_secrets where name = 'jobs_dispatch_token';
  if v_base is null or v_token is null then
    return;
  end if;
  perform net.http_post(
    url := rtrim(v_base, '/') || '/' || p_function,
    body := jsonb_build_object('action', 'process_queue'),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-dispatch-token', v_token),
    timeout_milliseconds := 30000);
end $$;
revoke all on function public.jobs_dispatch(text) from public, anon, authenticated;

do $$
begin
  if exists (select 1 from cron.job where jobname = 'ai-weekly') then
    perform cron.unschedule('ai-weekly');
  end if;
  perform cron.schedule('ai-weekly', '0 11 * * 1', $c$select public.jobs_dispatch('ai-weekly')$c$);
end $$;
