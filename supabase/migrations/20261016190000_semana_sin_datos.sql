-- =====================================================================
-- F-03 · La semana sin publicaciones no «falla»: queda «sin_datos»
-- =====================================================================
-- El lunes 19-oct la tarea semanal de IA no encontró publicaciones, no llamó
-- al modelo (costo 0) y aun así dejó la semana como «fallido»: el panel y el
-- correo del dueño dijeron que no se pudo preparar. No hubo error: no había
-- nada que analizar.
-- - weekly_briefs.status suma 'sin_datos' y ai_runs.status, 'omitido' (un
--   paso que no llama a la IA porque no hace falta).
-- - ai_save_week v4 acepta 'sin_datos' y, como con 'fallido', no pisa una
--   semana lista; ai_log_run acepta 'omitido'.
-- - Lo que ya quedó así se corrige: los pasos con esa nota pasan a
--   'omitido' y su semana, si nada más se intentó, a 'sin_datos'.
-- Idempotente: se puede correr dos veces.
-- =====================================================================

alter table public.weekly_briefs drop constraint if exists weekly_briefs_status_check;
alter table public.weekly_briefs add constraint weekly_briefs_status_check
  check (status in ('pendiente', 'listo', 'fallido', 'sin_datos'));
comment on column public.weekly_briefs.status is
  'pendiente, listo, fallido (la IA no pudo) o sin_datos (F-03: no había publicaciones en la semana y no se usó la IA).';

alter table public.ai_runs drop constraint if exists ai_runs_status_check;
alter table public.ai_runs add constraint ai_runs_status_check
  check (status in ('ok', 'fallido', 'tope', 'reserva', 'omitido'));
comment on column public.ai_runs.status is
  'ok, fallido, tope (frenada antes de llamar), reserva (el peor caso apartado por ai_reserve hasta que ai_log_run anota el costo real) u omitido (F-03: no hacía falta llamar, como una semana sin publicaciones).';

-- Guardar la semana: también «sin_datos» (v4).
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
  if v_status not in ('listo', 'fallido', 'sin_datos')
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
   where not (public.weekly_briefs.status = 'listo' and excluded.status in ('fallido', 'sin_datos'))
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
grant execute on function public.ai_save_week(jsonb) to authenticated;
revoke all on function public.ai_save_week(jsonb) from public, anon;
grant execute on function public.ai_save_week(jsonb) to authenticated, service_role;

-- Anotar un paso: también «omitido».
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
     or v_status not in ('ok', 'fallido', 'tope', 'omitido')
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
grant execute on function public.ai_log_run(jsonb) to authenticated;
revoke all on function public.ai_log_run(jsonb) from public, anon;
grant execute on function public.ai_log_run(jsonb) to authenticated, service_role;

-- Lo que ya quedó «fallido» solo por no tener publicaciones (el 19-oct).
update public.ai_runs
   set status = 'omitido'
 where status = 'fallido' and step = 'resumen' and cost_usd = 0
   and note = 'No hay publicaciones registradas en la semana: se omitió la IA.';
update public.weekly_briefs b
   set status = 'sin_datos'
 where b.status = 'fallido'
   and exists (select 1 from public.ai_runs r
                where r.tenant_id = b.tenant_id and r.week_start = b.week_start and r.status = 'omitido')
   and not exists (select 1 from public.ai_runs r
                    where r.tenant_id = b.tenant_id and r.week_start = b.week_start
                      and r.status in ('ok', 'fallido', 'tope'));
