-- =====================================================================
-- H22 · IA-C: el lote semanal (docs/16 fase C, docs/21 H22)
-- Expand: dos RPC de escritura para el lote semanal, que corre con la sesión
-- del admin (nunca con service_role, igual que la semilla de R37):
--   ai_log_run(p)   registra cada llamada al proveedor con sus tokens y su
--                   costo, apenas ocurre (si algo falla después, el gasto ya
--                   quedó anotado y cuenta para el tope semanal);
--   ai_save_week(p) guarda el resumen, las propuestas y las compras
--                   sugeridas de una semana en una transacción. Es
--                   idempotente: rehacer la semana reemplaza solo las
--                   propuestas sin decidir y las compras sin marcar.
-- Las cantidades de compra las calcula SQL (H21); la IA no decide números.
-- Idempotente y no destructiva.
-- =====================================================================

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
  if not public.is_admin() then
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
grant execute on function public.ai_log_run(jsonb) to authenticated;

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
  v_effort    text;
  v_item      uuid;
  v_menu      uuid;
  v_qty       numeric;
  v_n         integer := 0;
  v_p         integer := 0;
begin
  if not public.is_admin() then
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
    v_effort := v_proposal->>'effort';
    v_menu := public.try_uuid(v_proposal->>'menu_item_id');
    if v_menu is not null and not exists (select 1 from public.menu_items where id = v_menu) then
      v_menu := null;
    end if;
    begin
      insert into public.marketing_proposals (
        brief_id, title, format, hook, script_outline, best_time, effort, menu_item_id,
        why, evidence, rubric_score
      ) values (
        v_brief,
        v_proposal->>'title',
        nullif(v_proposal->>'format', ''),
        nullif(v_proposal->>'hook', ''),
        nullif(v_proposal->>'script_outline', ''),
        nullif(v_proposal->>'best_time', ''),
        case when v_effort in ('bajo', 'medio', 'alto') then v_effort end,
        v_menu,
        nullif(v_proposal->>'why', ''),
        case when jsonb_typeof(v_proposal->'evidence') = 'array' then v_proposal->'evidence' else '[]'::jsonb end,
        public.try_int(v_proposal->>'rubric_score')
      );
      v_n := v_n + 1;
    exception when check_violation or not_null_violation then
      raise exception 'Propuesta no válida: %', left(coalesce(v_proposal->>'title', '(sin título)'), 80)
        using errcode = 'P0001';
    end;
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
grant execute on function public.ai_save_week(jsonb) to authenticated;

-- Guion de una propuesta aprobada (paso 6 de docs/16). Solo para propuestas
-- en estado «aprobada»; rehacerlo reemplaza el guion anterior.
create or replace function public.ai_save_script(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_proposal uuid;
  v_duration integer;
begin
  if not public.is_admin() then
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
grant execute on function public.ai_save_script(jsonb) to authenticated;
