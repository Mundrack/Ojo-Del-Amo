-- =====================================================================
-- La cola de traducción, después de la revisión adversaria de la base
-- (B7, 24-oct; F-113 a F-119 de docs/41). Sin publicar, como B7.1.
--
-- 1) F-113 · El tope de la traducción no se salta con el nombre del paso:
--    ai_reserve v4 y ai_log_run v6 exigen un paso en minúsculas
--    (^[a-z][a-z0-9_]{0,39}$: «Translate» o «translate-x» contaban como otro
--    paso) y la corrida que cierra una reserva conserva su paso.
-- 2) F-114 · Lo escrito en otro idioma solo pasa a español desde los seis
--    de la carta (en, fr, it, de, pt, zh): con otro (ja, ru…) el original se
--    perdía; ahora el trabajo falla con su motivo y el texto queda como
--    está. El español de la IA tiene que tener un largo razonable, no basta
--    que cambie una mayúscula, y la bitácora guarda el original.
-- 3) F-115 · Categorías: al renombrar, sus nombres en otros idiomas (del
--    nombre viejo) se quitan antes (menu_categories_translation_reset), y
--    translation_apply_category v2 solo llena lo que falta: no pisa ni borra
--    lo escrito a mano.
-- 4) F-116 · translation_apply v2: recorre los trabajos en el orden de su
--    plato (dos tandas a la vez ya no se traban), falla de una lo que viene
--    en un idioma que la carta no maneja y no toca translation_pending si el
--    motor ya no es «ai» (apagarla a mitad de una tanda dejaba el plato sin
--    pendientes para el panel).
-- 5) F-117 · combo_description con el mismo tope que description (600): un
--    texto más largo nunca se encolaba ni quedaba a la vista.
-- 6) F-118 · Archivar un plato deja de lado también los trabajos de sus
--    ingredientes, y la toma salta los de un plato archivado.
-- 7) F-119 · translation_compact v2 deja pasar lo que no es un objeto: así
--    el CHECK lo rechaza en vez de vaciar las traducciones.
--
-- Idempotente y no destructiva (create or replace, if not exists, el CHECK
-- se valida solo si ningún plato lo incumple).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) F-113 · El nombre del paso
-- ---------------------------------------------------------------------
-- ai_reserve v4: como la v3 (B7.1), con el paso en minúsculas.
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
  v_tcap   numeric;
  v_tspent numeric;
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
  -- F-113: el paso en minúsculas; si no, «Translate» no pasaría por el tope de la traducción.
  if v_week is null or v_step is null or v_step !~ '^[a-z][a-z0-9_]{0,39}$'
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
  -- B7.1: la traducción (el paso «translate» y su reintento) tiene su tope
  -- del mes, más chico; se dice primero.
  if v_step = 'translate' or v_step like 'translate\_%' then
    v_tcap := public.ai_translation_cap();
    v_tspent := public.ai_translation_spent_this_month();
    if v_tspent + v_usd + v_follow > v_tcap then
      return jsonb_build_object('ok', false, 'error', 'tope', 'cap', 'traduccion',
        'message', format('Se pasaría el tope mensual de la traducción: llevado %s + hasta %s > %s USD.',
                          round(v_tspent, 3), round(v_usd + v_follow, 3), round(v_tcap, 2)),
        'week_spent', v_spent, 'month_spent', v_mspent);
    end if;
  end if;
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

-- ai_log_run v6: como la v5 (20261016190000), con el paso en minúsculas y el
-- de la reserva.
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
  if v_week is null or v_step is null or v_step !~ '^[a-z][a-z0-9_]{0,39}$'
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
    -- F-113: la corrida conserva el paso de su reserva (si no, lo reservado
    -- como «translate» se podía anotar como otro paso y salir del tope).
    if exists (select 1 from public.ai_runs
                where id = v_hold and status = 'reserva'
                  and tenant_id = public.current_tenant_id()
                  and step <> v_step) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La corrida tiene que conservar el paso de su reserva.');
    end if;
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
-- 7) F-119 · translation_compact v2: sin idiomas vacíos; lo que no es un
-- objeto pasa tal cual (antes se volvía {} y vaciaba las traducciones).
-- ---------------------------------------------------------------------
create or replace function public.translation_compact(p jsonb)
returns jsonb
language sql immutable
set search_path = public
as $$
  select case when jsonb_typeof(p) = 'object' then
           (select coalesce(jsonb_object_agg(key, value), '{}'::jsonb)
              from jsonb_each(p)
             where jsonb_typeof(value) <> 'object' or value <> '{}'::jsonb)
         -- F-119: lo que no es un objeto pasa igual y el CHECK lo rechaza.
         else p end;
$$;
revoke all on function public.translation_compact(jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) F-114 y 3) F-115 · Aplicar: platos, ingredientes y categorías (v2)
-- ---------------------------------------------------------------------
create or replace function public.translation_apply_dish(p_job public.translation_jobs, p_lang text,
                                                         p_spanish text, p_texts jsonb)
returns text
language plpgsql
set search_path = public
as $$
declare
  c_max_chars constant int := 600;
  -- Una traducción más de 3 veces más larga que el español no es una
  -- traducción (B7.5); los textos cortos tienen un piso de 40.
  c_max_ratio constant int := 3;
  c_min_room  constant int := 40;
  -- F-114: el español que trae la IA, entre un tercio y el triple del
  -- original (más 20 caracteres para los textos cortos).
  c_norm_ratio constant int := 3;
  c_norm_slack constant int := 20;
  v_original text;
  v_item    public.menu_items%rowtype;
  v_field   text := p_job.field;
  v_source  text;
  v_es      text := public.translation_clean(p_spanish);
  v_limit   int;
  v_norm    boolean := false;
  v_tr      jsonb;
  v_auto    jsonb;
  v_fp      text;
  v_txt     text;
  v_room    int;
  v_written text[] := '{}';
  l         text;
begin
  select * into v_item from public.menu_items where id = public.try_uuid(p_job.entity_id);
  if not found then
    return 'skipped';
  end if;
  v_source := public.translation_clean(public.translation_item_sources(to_jsonb(v_item)) ->> v_field);
  -- TR-12 por contenido: si el español cambió desde que se encoló, esta
  -- traducción ya no sirve (el cambio dejó otro trabajo en la cola).
  if v_source = '' or v_source <> p_job.source_text then
    return 'skipped';
  end if;
  v_tr := coalesce(v_item.translations, '{}'::jsonb);
  v_auto := coalesce(v_item.translations_auto, '{}'::jsonb);
  -- B7.3 (Q-B7.2): lo escrito en otro idioma pasa a español en su columna
  -- (cocina, comanda y factura van en español) y el original queda como
  -- traducción del dueño en su idioma. Solo si el español cabe en la columna.
  v_limit := case when v_field = 'availability_note' then 160
                  when v_field = 'variant_title' then 30
                  when v_field = 'name' then 120
                  when v_field like 'opt\_%' then 40
                  else c_max_chars end;
  -- F-114: solo desde los seis idiomas de la carta (translation_apply ya
  -- falla lo demás), con un español de largo razonable que no sea el mismo.
  if p_lang <> 'es' and p_lang = any (public.translation_targets())
     and v_es <> '' and lower(v_es) <> lower(v_source) and char_length(v_es) <= v_limit
     and char_length(v_es) between char_length(v_source) / c_norm_ratio
                               and c_norm_ratio * char_length(v_source) + c_norm_slack then
    v_norm := true;
    v_original := v_source;
    if public.translation_field_state(v_es, v_tr -> p_lang ->> v_field, v_auto -> p_lang ->> v_field) <> 'manual' then
      v_tr := jsonb_set(v_tr, array[p_lang], coalesce(v_tr -> p_lang, '{}'::jsonb) || jsonb_build_object(v_field, v_source));
      v_auto := jsonb_set(v_auto, array[p_lang], coalesce(v_auto -> p_lang, '{}'::jsonb) || jsonb_build_object(v_field, 'manual'));
    end if;
    v_source := v_es;
  end if;
  v_fp := public.translation_fingerprint(v_source);
  v_room := greatest(c_max_ratio * char_length(v_source), c_min_room);
  foreach l in array public.translation_targets() loop
    continue when v_norm and l = p_lang;
    -- Lo corregido a mano, lo anterior a 2.4 y lo ya hecho no se tocan.
    continue when public.translation_field_state(v_source, v_tr -> l ->> v_field, v_auto -> l ->> v_field)
                  not in ('missing', 'stale', 'failed');
    v_txt := public.translation_clean(p_texts ->> l);
    if v_txt <> '' and char_length(v_txt) <= least(c_max_chars, v_room) then
      v_tr := jsonb_set(v_tr, array[l], coalesce(v_tr -> l, '{}'::jsonb) || jsonb_build_object(v_field, v_txt));
      v_written := v_written || l;
    else
      -- Lo que no llegó queda en español con la huella («no se pudo»).
      v_tr := v_tr #- array[l, v_field];
    end if;
    v_auto := jsonb_set(v_auto, array[l], coalesce(v_auto -> l, '{}'::jsonb) || jsonb_build_object(v_field, v_fp));
  end loop;
  v_tr := public.translation_compact(v_tr);
  v_auto := public.translation_compact(v_auto);
  -- Si la columna no cabe (8 000), se quitan las de esta pasada, de la más
  -- larga a la más corta: quedan como «no se pudo» (como fitColumn del panel).
  while not public.is_translations(v_tr) and cardinality(v_written) > 0 loop
    select w into l from unnest(v_written) w order by char_length(v_tr -> w ->> v_field) desc limit 1;
    v_tr := public.translation_compact(v_tr #- array[l, v_field]);
    v_written := array_remove(v_written, l);
  end loop;
  if not public.is_translations(v_tr) or not public.is_translations(v_auto) then
    return 'failed:no cabe en la columna de traducciones';
  end if;
  update public.menu_items m
     set translations = v_tr,
         translations_auto = v_auto,
         description = case when v_norm and v_field = 'description' then v_source else m.description end,
         combo_description = case when v_norm and v_field = 'combo_description' then v_source else m.combo_description end,
         availability_note = case when v_norm and v_field = 'availability_note' then v_source else m.availability_note end,
         variant_title = case when v_norm and v_field = 'variant_title' then v_source else m.variant_title end,
         name = case when v_norm and v_field = 'name' then v_source else m.name end,
         variants = case when v_norm and v_field like 'opt\_%' then (
                      select jsonb_agg(case when jsonb_typeof(v) = 'object'
                                             and public.translation_option_field(v ->> 'key') = v_field
                                            then v || jsonb_build_object('label', v_source) else v end
                                       order by o)
                        from jsonb_array_elements(m.variants) with ordinality e(v, o))
                    else m.variants end
   where m.id = v_item.id;
  if v_norm then
    perform public.log_audit('menu_items.translation_normalized', 'menu_item', v_item.id::text,
      jsonb_build_object('name', v_item.name, 'field', v_field, 'from', p_lang,
                         'original', left(v_original, 600)));
  end if;
  return 'done';
end $$;
revoke all on function public.translation_apply_dish(public.translation_jobs, text, text, jsonb) from public, anon, authenticated;

create or replace function public.translation_apply_component(p_job public.translation_jobs, p_lang text,
                                                              p_spanish text, p_texts jsonb)
returns text
language plpgsql
set search_path = public
as $$
declare
  c_name_min  constant int := 2;
  c_name_max  constant int := 60;
  c_max_ratio constant int := 3;
  c_min_room  constant int := 40;
  -- F-114: el español que trae la IA, entre un tercio y el triple del
  -- original (más 20 caracteres para los textos cortos).
  c_norm_ratio constant int := 3;
  c_norm_slack constant int := 20;
  v_original text;
  v_comp   public.menu_item_components%rowtype;
  v_source text;
  v_es     text := public.translation_clean(p_spanish);
  v_norm   boolean := false;
  v_tr     jsonb;
  v_txt    text;
  l        text;
begin
  select * into v_comp from public.menu_item_components where id = public.try_uuid(p_job.entity_id);
  if not found then
    return 'skipped';
  end if;
  v_source := public.translation_clean(v_comp.name);
  if v_source <> p_job.source_text then
    return 'skipped';
  end if;
  v_tr := coalesce(v_comp.translations, '{}'::jsonb);
  if p_lang <> 'es' and p_lang = any (public.translation_targets())
     and lower(v_es) <> lower(v_source) and char_length(v_es) between c_name_min and c_name_max
     and char_length(v_es) between char_length(v_source) / c_norm_ratio
                               and c_norm_ratio * char_length(v_source) + c_norm_slack then
    v_norm := true;
    v_original := v_source;
    v_tr := jsonb_set(v_tr, array[p_lang], coalesce(v_tr -> p_lang, '{}'::jsonb) || jsonb_build_object('name', v_source));
    v_source := v_es;
  end if;
  foreach l in array public.translation_targets() loop
    continue when v_norm and l = p_lang;
    continue when not v_norm and public.translation_clean(v_tr -> l ->> 'name') <> '';
    v_txt := public.translation_clean(p_texts ->> l);
    continue when v_txt = '' or char_length(v_txt) > greatest(c_max_ratio * char_length(v_source), c_min_room);
    v_tr := jsonb_set(v_tr, array[l], coalesce(v_tr -> l, '{}'::jsonb) || jsonb_build_object('name', v_txt));
  end loop;
  v_tr := public.translation_compact(v_tr);
  if not public.is_translations(v_tr) then
    return 'failed:no cabe en la columna de traducciones';
  end if;
  update public.menu_item_components
     set translations = v_tr,
         name = case when v_norm then v_source else name end,
         updated_at = now()
   where id = v_comp.id;
  if v_norm then
    perform public.log_audit('menu_items.translation_normalized', 'menu_item_component', v_comp.id::text,
      jsonb_build_object('name', v_source, 'field', 'name', 'from', p_lang, 'original', v_original));
  end if;
  return 'done';
end $$;
revoke all on function public.translation_apply_component(public.translation_jobs, text, text, jsonb) from public, anon, authenticated;

create or replace function public.translation_apply_category(p_job public.translation_jobs, p_lang text,
                                                             p_spanish text, p_texts jsonb)
returns text
language plpgsql
set search_path = public
as $$
declare
  c_label_max constant int := 80;
  c_max_ratio constant int := 3;
  c_min_room  constant int := 40;
  -- F-114: el español que trae la IA, entre un tercio y el triple del
  -- original (más 20 caracteres para los textos cortos).
  c_norm_ratio constant int := 3;
  c_norm_slack constant int := 20;
  v_original text;
  v_cat    public.menu_categories%rowtype;
  v_source text;
  v_es     text := public.translation_clean(p_spanish);
  v_norm   boolean := false;
  v_tr     jsonb;
  v_txt    text;
  l        text;
begin
  select * into v_cat from public.menu_categories where key = p_job.entity_id;
  if not found then
    return 'skipped';
  end if;
  v_source := public.translation_clean(v_cat.label);
  if v_source <> p_job.source_text then
    return 'skipped';
  end if;
  v_tr := coalesce(v_cat.translations, '{}'::jsonb);
  if p_lang <> 'es' and p_lang = any (public.translation_targets())
     and v_es <> '' and lower(v_es) <> lower(v_source) and char_length(v_es) <= c_label_max
     and char_length(v_es) between char_length(v_source) / c_norm_ratio
                               and c_norm_ratio * char_length(v_source) + c_norm_slack then
    v_norm := true;
    v_original := v_source;
    v_tr := jsonb_set(v_tr, array[p_lang], coalesce(v_tr -> p_lang, '{}'::jsonb) || jsonb_build_object('name', v_source));
    v_source := v_es;
  end if;
  -- F-115: solo lo que falta. Al renombrar, el disparador ya quitó los
  -- nombres viejos; lo escrito a mano se queda.
  foreach l in array public.translation_targets() loop
    continue when v_norm and l = p_lang;
    continue when public.translation_clean(v_tr -> l ->> 'name') <> '';
    v_txt := public.translation_clean(p_texts ->> l);
    continue when v_txt = '' or char_length(v_txt) > greatest(c_max_ratio * char_length(v_source), c_min_room);
    v_tr := jsonb_set(v_tr, array[l], coalesce(v_tr -> l, '{}'::jsonb) || jsonb_build_object('name', v_txt));
  end loop;
  v_tr := public.translation_compact(v_tr);
  if not public.is_translations(v_tr) then
    return 'failed:no cabe en la columna de traducciones';
  end if;
  update public.menu_categories
     set translations = v_tr,
         label = case when v_norm then v_source else label end
   where key = v_cat.key;
  if v_norm then
    perform public.log_audit('menu_items.translation_normalized', 'menu_category', v_cat.key,
      jsonb_build_object('name', v_source, 'field', 'name', 'from', p_lang, 'original', v_original));
  end if;
  return 'done';
end $$;
revoke all on function public.translation_apply_category(public.translation_jobs, text, text, jsonb) from public, anon, authenticated;

-- F-115: al renombrar una categoría, sus nombres en otros idiomas eran del
-- nombre viejo y se quitan (la cola o el panel ponen los nuevos). Si la misma
-- escritura trae traducciones, son del dueño y se quedan. Definer como los
-- de la cola: el dueño renombra por la API y translation_compact es interna.
create or replace function public.menu_categories_translation_reset()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if new.label is distinct from old.label and new.translations is not distinct from old.translations
     and jsonb_typeof(new.translations) = 'object' then
    new.translations := public.translation_compact(
      (select coalesce(jsonb_object_agg(key, case when jsonb_typeof(value) = 'object'
                                                  then value - 'name' else value end), '{}'::jsonb)
         from jsonb_each(new.translations)));
  end if;
  return new;
end $$;
revoke all on function public.menu_categories_translation_reset() from public, anon, authenticated;
drop trigger if exists menu_categories_translation_reset on public.menu_categories;
create trigger menu_categories_translation_reset
  before update of label on public.menu_categories
  for each row execute function public.menu_categories_translation_reset();

-- ---------------------------------------------------------------------
-- 4) F-116 · translation_apply v2
-- ---------------------------------------------------------------------
create or replace function public.translation_apply(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_items    constant int := 200;
  c_max_attempts constant int := 3;
  c_reason_max   constant int := 300;
  c_spanish_max  constant int := 600;
  v_items   jsonb := case when jsonb_typeof(p) = 'object' then p -> 'items' end;
  v_entry   jsonb;
  v_job     public.translation_jobs%rowtype;
  v_lang    text;
  v_es      text;
  v_texts   jsonb;
  v_status  text;
  v_final   boolean;
  v_dishes  text[] := '{}';
  v_results jsonb := '[]'::jsonb;
  v_done    int := 0;
  v_skipped int := 0;
  v_failed  int := 0;
begin
  if v_items is null or jsonb_typeof(v_items) <> 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las traducciones llegan como una lista de 1 a 200 trabajos (items).');
  end if;
  if jsonb_array_length(v_items) not between 1 and c_max_items then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las traducciones llegan como una lista de 1 a 200 trabajos (items).');
  end if;
  -- Lo que se escribe aquí no vuelve a encolar ni a marcar el plato.
  perform set_config('ojo.translation_apply', 'on', true);
  -- F-116: en el orden de su plato (o ingrediente o categoría): dos tandas a
  -- la vez bloquean las mismas filas en el mismo orden y no se traban.
  for v_entry in
    select x.e
      from jsonb_array_elements(v_items) with ordinality x(e, n)
      left join public.translation_jobs j
        on j.id = public.try_uuid(case when jsonb_typeof(x.e) = 'object' then x.e ->> 'job_id' end)
     order by j.entity nulls last, j.entity_id nulls last, x.n
  loop
    v_status := null;
    v_final := false;
    v_job := null;
    if jsonb_typeof(v_entry) = 'object' then
      select * into v_job from public.translation_jobs where id = public.try_uuid(v_entry ->> 'job_id');
    end if;
    if v_job.id is null or v_job.status <> 'running' then
      v_results := v_results || jsonb_build_array(jsonb_build_object('job_id', v_entry ->> 'job_id', 'status', 'ignored'));
      continue;
    end if;
    -- El mismo orden que el guardado del panel (la fila y después la cola):
    -- así no se traban.
    if v_job.entity = 'menu_item' then
      perform 1 from public.menu_items where id = public.try_uuid(v_job.entity_id) for update;
      v_dishes := v_dishes || v_job.entity_id;
    elsif v_job.entity = 'menu_item_component' then
      perform 1 from public.menu_item_components where id = public.try_uuid(v_job.entity_id) for update;
    else
      perform 1 from public.menu_categories where key = v_job.entity_id for update;
    end if;
    select * into v_job from public.translation_jobs where id = v_job.id for update;
    if v_job.status <> 'running' then
      v_results := v_results || jsonb_build_array(jsonb_build_object('job_id', v_job.id, 'status', 'ignored'));
      continue;
    end if;
    v_lang := lower(coalesce(nullif(btrim(coalesce(v_entry ->> 'source_lang', '')), ''), 'es'));
    v_texts := case when jsonb_typeof(v_entry -> 'translations') = 'object' then v_entry -> 'translations' end;
    v_es := case when jsonb_typeof(v_entry -> 'spanish') = 'string'
                  and char_length(v_entry ->> 'spanish') <= c_spanish_max then v_entry ->> 'spanish' end;
    if v_lang !~ '^[a-z]{2,3}$' then
      v_status := 'failed:el idioma de origen no es un código de idioma';
    elsif v_lang <> 'es' and not (v_lang = any (public.translation_targets())) then
      -- F-114: no se pasa a español desde un idioma que la carta no maneja
      -- (el original se perdería) y reintentar no lo cambia.
      v_status := format('failed:el texto parece estar en un idioma que la carta no maneja (%s): escríbelo en español', v_lang);
      v_final := true;
    elsif v_texts is null or exists (select 1 from jsonb_each(v_texts) t
                                      where jsonb_typeof(t.value) not in ('string', 'null')) then
      v_status := 'failed:las traducciones no tienen la forma esperada';
    else
      begin
        v_status := case v_job.entity
          when 'menu_item' then public.translation_apply_dish(v_job, v_lang, v_es, v_texts)
          when 'menu_item_component' then public.translation_apply_component(v_job, v_lang, v_es, v_texts)
          else public.translation_apply_category(v_job, v_lang, v_es, v_texts) end;
      exception when others then
        v_status := 'failed:' || sqlerrm;
      end;
    end if;
    if v_status like 'failed:%' then
      v_failed := v_failed + 1;
      update public.translation_jobs
         set status = case when v_final or attempts >= c_max_attempts then 'failed' else 'pending' end,
             last_error = left(substr(v_status, 8), c_reason_max), updated_at = now()
       where id = v_job.id;
    else
      if v_status = 'done' then v_done := v_done + 1; else v_skipped := v_skipped + 1; end if;
      update public.translation_jobs
         set status = v_status, source_lang = case when v_status = 'done' then v_lang end,
             last_error = null, updated_at = now(),
             done_at = case when v_status = 'done' then now() end
       where id = v_job.id;
    end if;
    v_results := v_results || jsonb_build_array(jsonb_build_object('job_id', v_job.id,
      'status', case when v_status like 'failed:%' then 'failed' else v_status end));
  end loop;
  -- F-116: si apagaron la IA a mitad de la tanda, lo que quedó sin traducir
  -- lo retoma el panel por translation_pending: no se toca.
  if public.translation_engine() = 'ai' then
    update public.menu_items m
       set translation_pending = q.open
      from (select d.id, exists (select 1 from public.translation_jobs j
                                  where j.entity = 'menu_item' and j.entity_id = d.id::text
                                    and j.status in ('pending', 'running')) as open
              from (select distinct public.try_uuid(x) as id from unnest(v_dishes) x) d) q
     where m.id = q.id and m.translation_pending is distinct from q.open;
  end if;
  perform set_config('ojo.translation_apply', 'off', true);
  return jsonb_build_object('ok', true, 'done', v_done, 'skipped', v_skipped, 'failed', v_failed,
                            'results', v_results);
end $$;
revoke all on function public.translation_apply(jsonb) from public, anon, authenticated;
grant execute on function public.translation_apply(jsonb) to service_role;

-- ---------------------------------------------------------------------
-- 5) F-117 · combo_description, hasta 600 como description
-- ---------------------------------------------------------------------
do $$
begin
  if not exists (select 1 from pg_constraint
                  where conname = 'menu_items_combo_len' and conrelid = 'public.menu_items'::regclass) then
    alter table public.menu_items add constraint menu_items_combo_len
      check (combo_description is null or char_length(combo_description) <= 600) not valid;
  end if;
  -- Se valida si ningún plato lo incumple; si alguno sí, el CHECK vale para
  -- lo nuevo y el dueño acorta ese texto.
  if not exists (select 1 from public.menu_items where char_length(combo_description) > 600) then
    alter table public.menu_items validate constraint menu_items_combo_len;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 6) F-118 · Un plato archivado no se traduce, tampoco sus ingredientes
-- ---------------------------------------------------------------------
create or replace function public.menu_items_translation_queue()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_sources jsonb;
  v_tr      jsonb := coalesce(new.translations, '{}'::jsonb);
  v_auto    jsonb := coalesce(new.translations_auto, '{}'::jsonb);
  r         record;
begin
  if not public.translation_from_api() or public.translation_engine() <> 'ai' then
    return new;
  end if;
  -- Un plato archivado no gasta en traducirse; si vuelve, se encola de nuevo.
  if new.archived_at is not null then
    -- F-118: también los de sus ingredientes.
    update public.translation_jobs
       set status = 'skipped', updated_at = now()
     where status in ('pending', 'failed')
       and ((entity = 'menu_item' and entity_id = new.id::text)
            or (entity = 'menu_item_component'
                and entity_id in (select c.id::text from public.menu_item_components c
                                   where c.menu_item_id = new.id)));
    return new;
  end if;
  v_sources := public.translation_item_sources(to_jsonb(new));
  for r in select l.key as locale, f.key as field, f.value #>> '{}' as mark
             from jsonb_each(v_auto) l,
                  jsonb_each(case when jsonb_typeof(l.value) = 'object' then l.value else '{}'::jsonb end) f loop
    continue when r.mark = 'manual' or public.translation_clean(v_sources ->> r.field) <> '';
    v_tr := v_tr #- array[r.locale, r.field];
    v_auto := v_auto #- array[r.locale, r.field];
  end loop;
  new.translations := public.translation_compact(v_tr);
  new.translations_auto := public.translation_compact(v_auto);
  new.translation_pending := public.translation_queue_item(new.id::text, v_sources, new.translations, new.translations_auto);
  return new;
end $$;
revoke all on function public.menu_items_translation_queue() from public, anon, authenticated;

create or replace function public.translation_jobs_claim(p_limit int default 40)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_stuck        constant interval := interval '15 minutes';
  c_max_attempts constant int := 3;
  c_default      constant int := 40;
  c_max_batch    constant int := 200;
  v_limit        int := greatest(1, least(coalesce(p_limit, c_default), c_max_batch));
  v_out          jsonb;
begin
  update public.translation_jobs
     set status = case when attempts >= c_max_attempts then 'failed' else 'pending' end,
         last_error = coalesce(last_error, 'La traducción se cortó a medias.'),
         updated_at = now()
   where status = 'running' and updated_at < now() - c_stuck;
  update public.translation_jobs j
     set status = 'skipped', updated_at = now()
   where j.status = 'pending'
     and not case j.entity
       when 'menu_item' then exists (select 1 from public.menu_items m
                                      where m.id = public.try_uuid(j.entity_id) and m.archived_at is null)
       -- F-118: el ingrediente de un plato archivado tampoco se traduce.
       when 'menu_item_component' then exists (select 1 from public.menu_item_components c
                                                 join public.menu_items m on m.id = c.menu_item_id
                                                where c.id = public.try_uuid(j.entity_id)
                                                  and m.archived_at is null)
       else exists (select 1 from public.menu_categories k where k.key = j.entity_id) end;
  with picked as (
    select id from public.translation_jobs
     where status = 'pending'
     order by created_at, id
     limit v_limit
       for update skip locked
  ), claimed as (
    update public.translation_jobs j
       set status = 'running', attempts = least(j.attempts + 1, 10), updated_at = now()
      from picked
     where j.id = picked.id
    returning j.id, j.entity, j.entity_id, j.field, j.source_text, j.created_at
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', c.id, 'entity', c.entity, 'field', c.field, 'text', c.source_text,
           'dish', case c.entity
             when 'menu_item' then (select m.name from public.menu_items m where m.id = public.try_uuid(c.entity_id))
             when 'menu_item_component' then (select m.name from public.menu_item_components x
                                                join public.menu_items m on m.id = x.menu_item_id
                                               where x.id = public.try_uuid(c.entity_id)) end)
           order by c.created_at, c.id), '[]'::jsonb)
    into v_out
    from claimed c;
  return jsonb_build_object('ok', true, 'jobs', v_out);
end $$;
revoke all on function public.translation_jobs_claim(int) from public, anon, authenticated;
grant execute on function public.translation_jobs_claim(int) to service_role;
