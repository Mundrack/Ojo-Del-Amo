-- =====================================================================
-- IA semanal (H23b) · pruebas como postgres (CI, docs/16 §8). Cada bloque
-- va en una transacción que se deshace.
--
-- 1) El despertador: el job ai-weekly existe (lunes 11:00 UTC) y
--    jobs_dispatch no despierta la función si la semana en curso ya está
--    lista (si no lo está, sí la encola en pg_net).
-- 2) El correo de avisos (ai_notify_email) se valida: válido o vacío.
-- 3) Con el rol service_role (el de la Edge Function) ai_week_input devuelve
--    la semana, ai_save_week guarda, ai_add_proposal enlaza la variante y
--    corta en el cupo, rehacer la semana conserva lo decidido (y desde B8.2
--    deja lo demás como reemplazado, sin borrarlo) y una corrida fallida no
--    pisa una semana lista; sin rol, nada.
-- 4) El tope en la base (arreglo del 2026-10-15): va de 0 a 1,50 y un valor
--    viejo se recorta; ai_reserve aparta el peor caso solo si cabe y bajo el
--    candado por negocio; lo gastado es el de la semana real aunque se anote
--    a una semana vieja, desde el lunes 00:00 de Quito; ai_log_run cierra la
--    reserva con el costo real, una sola vez, y guarda la duración; los
--    montos reales (7 u 8 decimales) se anotan hacia arriba a 4; la parte
--    del crítico (followup_usd) se suelta al cerrar y, en una reserva
--    huérfana, a los 10 minutos; anon no reserva. Que dos sesiones a la vez
--    no pasen juntas el tope lo prueba scripts/verificar-candado-ia.mjs
--    (hace falta una segunda conexión).
-- 5) Fila 1.8 (migración 20261015060000): el tope mensual va de 0 a 6 (un
--    número; 6,01, texto y negativo no) y se recorta al leerlo; frena aunque
--    quepa la semana, con 'cap' = 'mensual' (si se pasan los dos, el
--    mensual); lo gastado del mes y el de la semana se cuentan desde el día 1
--    y el lunes a las 00:00 de Quito (05:00 UTC), con lo de antes de la
--    semana que sí cuenta en el mes; la nota del freno (ai_runs.note) se
--    valida y se guarda también al cerrar una reserva; y una reserva solo la
--    cierra la sesión que la abrió (IA-TOPE-01 y su revisión): ni el dueño
--    la de service_role ni al revés, ni otra sesión del mismo dueño (otro
--    session_id, como npm run ai:week frente al panel); la otra recibe
--    not_found y la reserva sigue a su peor caso.
-- 6) F-03: la semana sin publicaciones queda «sin_datos» con su paso
--    «omitido», no pisa una semana lista y nada inventado entra.
-- 7) B8.5 (migración 20261026030000): los topes por proveedor. Los ajustes
--    nuevos se validan (imágenes 0 a 0,50, video 0 a 4, el modo del video y
--    el tamaño) y se recortan al leerlos; Google frena por su tope (las
--    imágenes por semana, el video por mes) y no por los de Claude, ni al
--    revés; lo gastado en imágenes no suma a ai_spent_this_week(); Google
--    solo anota pasos de medios; la corrida que cierra una reserva conserva
--    su proveedor; ai_budget_status trae los seis montos; ai_recent_stops es
--    del dueño; la clave de Google se valida por su largo y sus caracteres.
-- =====================================================================
\set ON_ERROR_STOP on

-- 1) El job y el despertador -----------------------------------------
do $$
begin
  if not exists (select 1 from cron.job
                  where jobname = 'ai-weekly' and schedule = '0 11 * * 1' and active) then
    raise exception 'FALLA §1: falta el job ai-weekly de los lunes a las 11:00 UTC';
  end if;
end $$;

begin;
do $$
declare
  v_week   date := (date_trunc('week', now() at time zone 'America/Guayaquil'))::date;
  v_before bigint;
  v_after  bigint;
begin
  if to_regclass('net.http_request_queue') is null then
    raise notice 'OMITIDO §1: sin pg_net en esta base';
    return;
  end if;
  if not exists (select 1 from vault.secrets where name = 'jobs_base_url') then
    perform vault.create_secret('http://kong:8000/functions/v1', 'jobs_base_url');
  end if;
  if not exists (select 1 from vault.secrets where name = 'jobs_dispatch_token') then
    perform vault.create_secret('token-de-prueba-h23b', 'jobs_dispatch_token');
  end if;
  -- Con la semana en curso lista no se encola nada.
  insert into public.weekly_briefs (week_start, status) values (v_week, 'listo')
  on conflict (tenant_id, week_start) do update set status = 'listo';
  select count(*) into v_before from net.http_request_queue;
  perform public.jobs_dispatch('ai-weekly');
  select count(*) into v_after from net.http_request_queue;
  if v_after <> v_before then
    raise exception 'FALLA §1: jobs_dispatch despertó ai-weekly con la semana lista';
  end if;
  -- Con la semana fallida (o sin semana) sí se despierta.
  update public.weekly_briefs set status = 'fallido' where week_start = v_week;
  perform public.jobs_dispatch('ai-weekly');
  select count(*) into v_after from net.http_request_queue;
  if v_after <> v_before + 1 then
    raise exception 'FALLA §1: jobs_dispatch no despertó ai-weekly con la semana pendiente';
  end if;
  raise notice 'OK §1: el despertador solo llama cuando falta la semana';
end $$;
rollback;

-- 2) El correo de avisos --------------------------------------------
do $$
begin
  if public.validate_app_setting('ai_notify_email', '"equipo@ejemplo.com"'::jsonb) is not null
     or public.validate_app_setting('ai_notify_email', '""'::jsonb) is not null
     or public.validate_app_setting('ai_notify_email', 'null'::jsonb) is not null
     or public.validate_app_setting('ai_notify_email', '"sin arroba"'::jsonb) is null
     or public.validate_app_setting('ai_notify_email', '"dos@ejemplo.com, tres@ejemplo.com"'::jsonb) is null
     or public.validate_app_setting('ai_notify_email', '5'::jsonb) is null then
    raise exception 'FALLA §2: la validación del correo de avisos';
  end if;
  raise notice 'OK §2: el correo de avisos se valida (válido o vacío)';
end $$;

-- 3) La Edge Function entra como service_role --------------------------
begin;
do $$
declare
  v_week  date := '2024-01-01';
  v_in    jsonb;
  v_saved jsonb;
  v_brief uuid;
  v_orig  uuid;
  v_r     jsonb;
  i       integer;
begin
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  v_in := public.ai_week_input(v_week);
  if (v_in->>'ok')::boolean is not true
     or (v_in->'quotas'->>'variants_per_week')::int <> 3
     or (v_in->'quotas'->>'scripts_per_week')::int <> 5
     or v_in->>'from' <> '2023-12-25' or v_in->>'to' <> '2023-12-31'
     or v_in->'existing' <> 'null'::jsonb
     or jsonb_typeof(v_in->'posts') <> 'array' or jsonb_typeof(v_in->'sales') <> 'array'
     or jsonb_typeof(v_in->'coverage') <> 'array' or (v_in->>'cap')::numeric < 0 then
    raise exception 'FALLA §3: ai_week_input → %', v_in - 'posts' - 'coverage' - 'sales';
  end if;
  if public.ai_week_input('2024-01-02')->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §3: la semana tiene que empezar un lunes';
  end if;

  v_saved := public.ai_save_week(jsonb_build_object(
    'week_start', v_week, 'status', 'listo', 'summary_3_lines', 'prueba §3',
    'proposals', jsonb_build_array(jsonb_build_object('title', 'Original §3', 'effort', 'bajo', 'rubric_score', 70)),
    'purchases', '[]'::jsonb));
  if (v_saved->>'ok')::boolean is not true then
    raise exception 'FALLA §3: ai_save_week como service_role → %', v_saved;
  end if;
  v_brief := (v_saved->>'brief_id')::uuid;
  select id into v_orig from public.marketing_proposals where brief_id = v_brief;
  v_r := public.ai_add_proposal(jsonb_build_object(
    'brief_id', v_brief, 'variant_of', v_orig, 'proposal', jsonb_build_object('title', '')));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §3: una variante sin título no entra → %', v_r;
  end if;

  for i in 1..4 loop
    v_r := public.ai_add_proposal(jsonb_build_object(
      'brief_id', v_brief, 'variant_of', v_orig,
      'proposal', jsonb_build_object('title', 'Variante ' || i, 'effort', 'bajo', 'rubric_score', 60)));
    if i <= 3 and (v_r->>'ok')::boolean is not true then
      raise exception 'FALLA §3: variante % → %', i, v_r;
    end if;
    if i = 4 and v_r->>'error' is distinct from 'quota' then
      raise exception 'FALLA §3: la cuarta variante debía chocar con el cupo → %', v_r;
    end if;
  end loop;
  if (select count(*) from public.marketing_proposals where brief_id = v_brief and variant_of = v_orig) <> 3 then
    raise exception 'FALLA §3: las variantes no quedaron enlazadas a la original';
  end if;
  v_in := public.ai_week_input(v_week);
  if (v_in->>'variants_used')::int <> 3 or v_in->'existing'->>'status' <> 'listo' then
    raise exception 'FALLA §3: cupos tras guardar → %', v_in - 'posts' - 'coverage' - 'sales';
  end if;
  v_r := public.ai_add_proposal(jsonb_build_object(
    'brief_id', v_brief, 'variant_of', gen_random_uuid(), 'proposal', jsonb_build_object('title', 'X')));
  if v_r->>'error' is distinct from 'not_found' then
    raise exception 'FALLA §3: una variante de otra semana no entra → %', v_r;
  end if;

  -- Rehacer la semana conserva lo decidido y reemplaza lo demás, sin
  -- borrarlo (B8.2: las tres variantes quedan como historial).
  update public.marketing_proposals set status = 'aprobada' where id = v_orig;
  v_saved := public.ai_save_week(jsonb_build_object(
    'week_start', v_week, 'status', 'listo', 'summary_3_lines', 'otra vez',
    'proposals', '[]'::jsonb, 'purchases', '[]'::jsonb));
  if (select count(*) from public.marketing_proposals where brief_id = v_brief and superseded_at is null) <> 1
     or (select count(*) from public.marketing_proposals where brief_id = v_brief and superseded_at is not null) <> 3 then
    raise exception 'FALLA §3: rehacer la semana debía dejar solo la aprobada (y las demás como reemplazadas)';
  end if;

  -- Rehacer una semana lista que falla no la pisa: queda con su resumen y
  -- con las propuestas sin decidir (revisión del 2026-10-15, EF-1).
  v_saved := public.ai_save_week(jsonb_build_object(
    'week_start', v_week, 'status', 'listo', 'summary_3_lines', 'la buena',
    'proposals', jsonb_build_array(jsonb_build_object('title', 'Por decidir §3', 'effort', 'medio', 'rubric_score', 80)),
    'purchases', '[]'::jsonb));
  v_r := public.ai_save_week(jsonb_build_object(
    'week_start', v_week, 'status', 'fallido', 'summary_3_lines', '',
    'proposals', '[]'::jsonb, 'purchases', '[]'::jsonb));
  if v_r->>'error' is distinct from 'invalid_state'
     or (select status from public.weekly_briefs where id = v_brief) <> 'listo'
     or (select summary_3_lines from public.weekly_briefs where id = v_brief) <> 'la buena'
     or (select count(*) from public.marketing_proposals
          where brief_id = v_brief and status = 'propuesta' and superseded_at is null) <> 1 then
    raise exception 'FALLA §3: una corrida fallida no debía pisar la semana lista → %', v_r;
  end if;
  -- Una semana que no estaba lista sí puede quedar fallida (y después lista).
  v_r := public.ai_save_week(jsonb_build_object('week_start', '2024-01-08', 'status', 'fallido'));
  if (v_r->>'ok')::boolean is not true
     or (public.ai_save_week(jsonb_build_object('week_start', '2024-01-08', 'status', 'fallido'))->>'ok')::boolean is not true
     or (public.ai_save_week(jsonb_build_object('week_start', '2024-01-08', 'status', 'listo'))->>'ok')::boolean is not true then
    raise exception 'FALLA §3: fallido → fallido → listo debía guardarse → %', v_r;
  end if;

  -- Sin rol (anon), nada se guarda.
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  v_r := public.ai_add_proposal(jsonb_build_object(
    'brief_id', v_brief, 'proposal', jsonb_build_object('title', 'X')));
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §3: anon no guarda propuestas → %', v_r;
  end if;
  if (public.ai_save_week(jsonb_build_object('week_start', v_week, 'status', 'listo'))->>'error')
     is distinct from 'forbidden' then
    raise exception 'FALLA §3: anon no guarda el lote';
  end if;
  raise notice 'OK §3: service_role lee y guarda; cupo de variantes; rehacer conserva lo decidido; una fallida no pisa la lista; anon no';
end $$;
rollback;

-- 4) El tope en la base ------------------------------------------------
begin;
do $$
declare
  v_this   date := (date_trunc('week', now() at time zone 'America/Guayaquil'))::date;
  v_last   date := (date_trunc('week', now() at time zone 'America/Guayaquil'))::date - 7;
  -- El lunes 00:00 de Quito como instante, igual que ai_spent_this_week.
  v_ini    timestamptz := date_trunc('week', now() at time zone 'America/Guayaquil')
                            at time zone 'America/Guayaquil';
  v_r      jsonb;
  v_hold   uuid;
  v_row    public.ai_runs%rowtype;
begin
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  -- Una semana limpia y el tope de fábrica (todo se deshace al final).
  delete from public.ai_runs where tenant_id = public.current_tenant_id();
  insert into public.app_settings (key, value) values ('ai_weekly_budget_usd', '1'::jsonb)
  on conflict (key) do update set value = excluded.value;

  -- a) De 0 a 1,50; un valor viejo de 50 se lee como 1,50.
  if public.validate_app_setting('ai_weekly_budget_usd', '1.5'::jsonb) is not null
     or public.validate_app_setting('ai_weekly_budget_usd', '0'::jsonb) is not null
     or public.validate_app_setting('ai_weekly_budget_usd', '1.51'::jsonb) is null
     or public.validate_app_setting('ai_weekly_budget_usd', '-0.01'::jsonb) is null
     or public.validate_app_setting('ai_weekly_budget_usd', '"1"'::jsonb) is null then
    raise exception 'FALLA §4a: el tope semanal debe ir de 0 a 1,50';
  end if;
  update public.app_settings set value = '50'::jsonb where key = 'ai_weekly_budget_usd';
  if public.ai_weekly_cap() <> 1.5 then
    raise exception 'FALLA §4a: un tope viejo de 50 debía leerse como 1,50 → %', public.ai_weekly_cap();
  end if;
  update public.app_settings set value = '1'::jsonb where key = 'ai_weekly_budget_usd';

  -- b) La reserva: cabe 0,60 (anotada a la semana pasada); otra de 0,60 ya no.
  v_r := public.ai_reserve(jsonb_build_object(
    'week_start', v_last, 'step', 'guion', 'model', 'claude-opus-5-5', 'usd', 0.6));
  if (v_r->>'ok')::boolean is not true then
    raise exception 'FALLA §4b: la primera reserva → %', v_r;
  end if;
  v_hold := (v_r->>'id')::uuid;
  -- La reserva toma el candado por negocio y lo tiene hasta el final de la
  -- transacción (que dos sesiones a la vez esperen lo prueba
  -- scripts/verificar-candado-ia.mjs).
  if not exists (
       select 1 from pg_locks
        where locktype = 'advisory' and pid = pg_backend_pid() and granted and objsubid = 1
          and ((classid::bigint << 32) | objid::bigint)
              = hashtextextended('ai_reserve:' || public.current_tenant_id()::text, 0)) then
    raise exception 'FALLA §4b: ai_reserve no tomó el candado por negocio';
  end if;
  v_r := public.ai_reserve(jsonb_build_object(
    'week_start', v_this, 'step', 'variante', 'model', 'claude-opus-5-5', 'usd', 0.6));
  if v_r->>'error' is distinct from 'tope' then
    raise exception 'FALLA §4b: la segunda reserva debía chocar con el tope → %', v_r;
  end if;
  if (public.ai_reserve(jsonb_build_object('week_start', v_this, 'step', 'x', 'usd', 0))->>'error')
     is distinct from 'invalid_input' then
    raise exception 'FALLA §4b: una reserva sin monto no entra';
  end if;

  -- c) Lo gastado es el de la semana real, aunque se anotó a la pasada.
  if public.ai_spent_this_week() <> 0.6
     or (public.ai_week_input(v_this)->>'spent')::numeric <> 0.6
     or (public.ai_week_input(v_this)->>'cap')::numeric <> 1
     or (public.ai_budget_status()->>'spent')::numeric <> 0.6 then
    raise exception 'FALLA §4c: lo gastado debía ser 0,60 → %', public.ai_spent_this_week();
  end if;

  -- d) ai_log_run cierra la reserva con el costo real (hacia arriba) y la duración.
  v_r := public.ai_log_run(jsonb_build_object(
    'week_start', v_last, 'step', 'guion', 'model', 'claude-opus-5-5',
    'input_tokens', 100, 'output_tokens', 50, 'cost_usd', 0.10001,
    'status', 'ok', 'duration_ms', 1234, 'reservation_id', v_hold));
  if (v_r->>'ok')::boolean is not true or (v_r->>'week_spent')::numeric <> 0.1001 then
    raise exception 'FALLA §4d: cerrar la reserva → %', v_r;
  end if;
  select * into v_row from public.ai_runs where id = v_hold;
  if v_row.status <> 'ok' or v_row.cost_usd <> 0.1001 or v_row.duration_ms <> 1234
     or v_row.input_tokens <> 100 then
    raise exception 'FALLA §4d: la reserva cerrada quedó mal → %', to_jsonb(v_row);
  end if;
  v_r := public.ai_log_run(jsonb_build_object(
    'week_start', v_last, 'step', 'guion', 'input_tokens', 0, 'output_tokens', 0,
    'cost_usd', 0, 'reservation_id', v_hold));
  if v_r->>'error' is distinct from 'not_found' then
    raise exception 'FALLA §4d: una reserva se cierra una sola vez → %', v_r;
  end if;
  if (public.ai_log_run(jsonb_build_object(
        'week_start', v_this, 'step', 'x', 'input_tokens', 0, 'output_tokens', 0,
        'cost_usd', 0, 'status', 'reserva'))->>'error') is distinct from 'invalid_input' then
    raise exception 'FALLA §4d: ai_log_run no abre reservas';
  end if;

  -- e) Con el costo real anotado, ahora sí cabe otra de 0,60.
  v_r := public.ai_reserve(jsonb_build_object(
    'week_start', v_this, 'step', 'variante', 'model', 'claude-opus-5-5', 'usd', 0.6));
  if (v_r->>'ok')::boolean is not true then
    raise exception 'FALLA §4e: con 0,10 gastado cabe otra reserva de 0,60 → %', v_r;
  end if;

  -- g) Montos reales: el peor caso en el modelo de respaldo con escritura de
  --    caché a 6,25 (0.30625625) y un costo con lectura de caché a 0,20
  --    (0.0520642) tienen 7 u 8 decimales; se aceptan y se anotan hacia
  --    arriba a 4. Un monto que no es un número JSON no entra.
  delete from public.ai_runs where tenant_id = public.current_tenant_id();
  v_r := public.ai_reserve(jsonb_build_object(
    'week_start', v_this, 'step', 'resumen_respaldo', 'model', 'claude-opus-5', 'usd', 0.30625625));
  if (v_r->>'ok')::boolean is not true or (v_r->>'week_spent')::numeric <> 0.3063
     or (select cost_usd from public.ai_runs where id = (v_r->>'id')::uuid) <> 0.3063 then
    raise exception 'FALLA §4g: una reserva de 0.30625625 debía quedar en 0.3063 → %', v_r;
  end if;
  v_hold := (v_r->>'id')::uuid;
  v_r := public.ai_log_run(jsonb_build_object(
    'week_start', v_this, 'step', 'resumen_respaldo', 'model', 'claude-opus-5',
    'input_tokens', 4621, 'output_tokens', 2500, 'cost_usd', 0.0520642,
    'status', 'ok', 'duration_ms', 41000, 'reservation_id', v_hold));
  if (v_r->>'ok')::boolean is not true or (v_r->>'week_spent')::numeric <> 0.0521
     or (select cost_usd from public.ai_runs where id = v_hold) <> 0.0521 then
    raise exception 'FALLA §4g: un cierre de 0.0520642 debía quedar en 0.0521 → %', v_r;
  end if;
  -- (Cada llamada que escribe va en su propia sentencia: una sentencia no ve
  -- lo que escribe una función que ella misma llama.)
  v_r := public.ai_reserve(jsonb_build_object(
    'week_start', v_this, 'step', 'guion', 'model', 'claude-opus-5-5', 'usd', 0.2562625));
  v_hold := (v_r->>'id')::uuid;
  if (v_r->>'ok')::boolean is not true
     or (select cost_usd from public.ai_runs where id = v_hold) <> 0.2563 then
    raise exception 'FALLA §4g: una reserva de 0.2562625 debía quedar en 0.2563 → %', v_r;
  end if;
  v_r := public.ai_log_run(jsonb_build_object(
    'week_start', v_this, 'step', 'guion', 'input_tokens', 5302, 'output_tokens', 2000,
    'cost_usd', 0.0437204, 'reservation_id', v_hold));
  if (v_r->>'ok')::boolean is not true
     or (select cost_usd from public.ai_runs where id = v_hold) <> 0.0438 then
    raise exception 'FALLA §4g: un cierre de 0.0437204 debía quedar en 0.0438 → %', v_r;
  end if;
  if (public.ai_reserve(jsonb_build_object('week_start', v_this, 'step', 'x', 'usd', '0.1'))->>'error')
       is distinct from 'invalid_input'
     or (public.ai_log_run(jsonb_build_object(
           'week_start', v_this, 'step', 'x', 'input_tokens', 0, 'output_tokens', 0,
           'cost_usd', '0.1'))->>'error') is distinct from 'invalid_input'
     or (public.ai_reserve(jsonb_build_object('week_start', v_this, 'step', 'x', 'usd', 100.00001))->>'error')
       is distinct from 'invalid_input' then
    raise exception 'FALLA §4g: un monto como texto o de más de 100 no entra';
  end if;

  -- h) La semana real empieza el lunes 00:00 de Quito (05:00 UTC): una
  --    reserva abierta de la semana pasada (una función que murió a mitad de
  --    una llamada) y una corrida del domingo 21:00 de Quito (que una semana
  --    en UTC sí contaría) quedan fuera; una del lunes 00:00 justo, dentro.
  delete from public.ai_runs where tenant_id = public.current_tenant_id();
  -- (Toda reserva tiene dueño desde la fila 1.8: reserved_by.)
  insert into public.ai_runs (week_start, step, model, cost_usd, status, created_at, reserved_by) values
    (v_last, 'reserva_vieja', 'claude-opus-5-5', 0.5, 'reserva', v_ini - interval '1 second', 'service_role'),
    (v_last, 'domingo', 'claude-opus-5-5', 0.25, 'ok', v_ini - interval '3 hours', null),
    (v_this, 'lunes', 'claude-opus-5-5', 0.125, 'ok', v_ini, null);
  if public.ai_spent_this_week() <> 0.125 then
    raise exception 'FALLA §4h: lo gastado debía empezar el lunes 00:00 de Quito → %',
      public.ai_spent_this_week();
  end if;

  -- i) La parte del crítico (followup_usd, segunda revisión del 2026-10-15):
  --    se aparta con la llamada y cuenta para el tope; ai_log_run la suelta
  --    al cerrar. En una reserva huérfana su propia parte sigue a su peor
  --    caso, pero la del crítico deja de contar a los 10 minutos: ese crítico
  --    nunca corrió. Fuera de una reserva no se guarda.
  delete from public.ai_runs where tenant_id = public.current_tenant_id();
  v_r := public.ai_reserve(jsonb_build_object(
    'week_start', v_this, 'step', 'variante', 'model', 'claude-opus-5-5',
    'usd', 0.25, 'followup_usd', 0.23000001));
  v_hold := (v_r->>'id')::uuid;
  if (v_r->>'ok')::boolean is not true or (v_r->>'week_spent')::numeric <> 0.4801
     or (select followup_usd from public.ai_runs where id = v_hold) <> 0.2301
     or public.ai_spent_this_week() <> 0.4801 then
    raise exception 'FALLA §4i: la reserva con su crítico debía apartar 0,25 + 0,2301 → %', v_r;
  end if;
  v_r := public.ai_reserve(jsonb_build_object(
    'week_start', v_this, 'step', 'guion', 'model', 'claude-opus-5-5', 'usd', 0.55));
  if v_r->>'error' is distinct from 'tope' then
    raise exception 'FALLA §4i: con la parte del crítico apartada, 0,55 más no cabe → %', v_r;
  end if;
  v_r := public.ai_log_run(jsonb_build_object(
    'week_start', v_this, 'step', 'variante', 'model', 'claude-opus-5-5',
    'input_tokens', 1000, 'output_tokens', 500, 'cost_usd', 0.014,
    'status', 'ok', 'duration_ms', 30000, 'reservation_id', v_hold));
  if (v_r->>'ok')::boolean is not true or (v_r->>'week_spent')::numeric <> 0.014
     or (select followup_usd from public.ai_runs where id = v_hold) <> 0 then
    raise exception 'FALLA §4i: al cerrar la variante se suelta la parte del crítico → %', v_r;
  end if;
  if (public.ai_reserve(jsonb_build_object(
        'week_start', v_this, 'step', 'x', 'usd', 0.1, 'followup_usd', '0.1'))->>'error')
       is distinct from 'invalid_input'
     or (public.ai_reserve(jsonb_build_object(
        'week_start', v_this, 'step', 'x', 'usd', 0.1, 'followup_usd', -0.1))->>'error')
       is distinct from 'invalid_input' then
    raise exception 'FALLA §4i: una parte del crítico como texto o negativa no entra';
  end if;
  begin
    insert into public.ai_runs (week_start, step, cost_usd, followup_usd, status)
    values (v_this, 'cerrada', 0.1, 0.1, 'ok');
    raise exception 'FALLA §4i: una corrida cerrada no puede guardar parte del crítico';
  exception when check_violation then
    null;
  end;
  delete from public.ai_runs where tenant_id = public.current_tenant_id();
  if now() < v_ini + interval '11 minutes' then
    raise notice 'OMITIDO §4i (huérfana): la semana de Quito empezó hace menos de 11 minutos';
  else
    insert into public.ai_runs (week_start, step, model, cost_usd, followup_usd, status, created_at, reserved_by) values
      (v_this, 'variante_huerfana', 'claude-opus-5-5', 0.25, 0.23, 'reserva', now() - interval '11 minutes', 'service_role'),
      (v_this, 'reescritura_viva', 'claude-opus-5-5', 0.3, 0.2, 'reserva', now() - interval '2 minutes', 'service_role');
    if public.ai_spent_this_week() <> 0.75 then
      raise exception 'FALLA §4i: la huérfana cuenta 0,25 sin su crítico y la viva 0,30 + 0,20 (0,75) → %',
        public.ai_spent_this_week();
    end if;
  end if;

  -- j) Sin rol (anon), ni reserva ni lectura del gasto.
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  if (public.ai_reserve(jsonb_build_object('week_start', v_this, 'step', 'x', 'usd', 0.1))->>'error')
       is distinct from 'forbidden'
     or (public.ai_budget_status()->>'error') is distinct from 'forbidden' then
    raise exception 'FALLA §4j: anon no reserva ni ve el gasto';
  end if;
  raise notice 'OK §4: tope de 0 a 1,50; reserva bajo el candado y el tope; semana real desde el lunes de Quito; cierre con costo real; montos de 8 decimales hacia arriba; la parte del crítico se suelta al cerrar y en una huérfana a los 10 minutos';
end $$;
rollback;

-- 5) El tope mensual, la nota del freno y quién abrió la reserva (fila 1.8)
begin;
do $$
declare
  c_tz     constant text := 'America/Guayaquil';
  v_this   date := (date_trunc('week', now() at time zone 'America/Guayaquil'))::date;
  -- Los bordes como instantes, igual que ai_spent_this_week y ai_spent_this_month.
  v_ini    timestamptz := date_trunc('week', now() at time zone 'America/Guayaquil')
                            at time zone 'America/Guayaquil';
  v_mes    timestamptz := date_trunc('month', now() at time zone 'America/Guayaquil')
                            at time zone 'America/Guayaquil';
  -- Dos sesiones del mismo dueño (el panel y npm run ai:week): uuids fijos.
  c_sesion_a constant text := '0e7b4d6a-2222-4333-8444-955566667777';
  c_sesion_b constant text := '5c3f1e9b-3333-4444-8555-a66677778888';
  v_admin  uuid;
  v_claims text;
  v_claims_b text;
  v_mine   uuid;
  v_r      jsonb;
  v_hold   uuid;
  v_row    public.ai_runs%rowtype;
  v_exp_w  numeric;
  v_exp_m  numeric;
begin
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  delete from public.ai_runs where tenant_id = public.current_tenant_id();
  insert into public.app_settings (key, value) values
    ('ai_weekly_budget_usd', '1.5'::jsonb), ('ai_monthly_budget_usd', '6'::jsonb)
  on conflict (key) do update set value = excluded.value;

  -- a) De 0 a 6 USD, como número JSON (con centavos); 6,01, un texto, un
  --    negativo o null no. Un valor viejo fuera de rango se recorta al
  --    leerlo y, sin valor, vale el de fábrica (6).
  if public.validate_app_setting('ai_monthly_budget_usd', '6'::jsonb) is not null
     or public.validate_app_setting('ai_monthly_budget_usd', '0'::jsonb) is not null
     or public.validate_app_setting('ai_monthly_budget_usd', '2.75'::jsonb) is not null
     or public.validate_app_setting('ai_monthly_budget_usd', '6.01'::jsonb)
          is distinct from 'El tope mensual de la IA va de 0 a 6 dólares.'
     or public.validate_app_setting('ai_monthly_budget_usd', '"6"'::jsonb) is null
     or public.validate_app_setting('ai_monthly_budget_usd', '-0.01'::jsonb) is null
     or public.validate_app_setting('ai_monthly_budget_usd', 'null'::jsonb) is null then
    raise exception 'FALLA §5a: el tope mensual debe ir de 0 a 6 dólares, como número';
  end if;
  update public.app_settings set value = '50'::jsonb where key = 'ai_monthly_budget_usd';
  if public.ai_monthly_cap() is distinct from 6 then
    raise exception 'FALLA §5a: un tope mensual de 50 debía leerse como 6 → %', public.ai_monthly_cap();
  end if;
  delete from public.app_settings where key = 'ai_monthly_budget_usd';
  if public.ai_monthly_cap() is distinct from 6 then
    raise exception 'FALLA §5a: sin valor, el tope mensual es el de fábrica (6) → %', public.ai_monthly_cap();
  end if;
  insert into public.app_settings (key, value) values ('ai_monthly_budget_usd', '6'::jsonb);

  -- b) El mensual frena aunque quepa la semana, y la respuesta dice cuál
  --    frenó ('cap'). Si se pasan los dos, dice el mensual (no se libera el
  --    lunes); si solo la semana, el semanal.
  update public.app_settings set value = '0.5'::jsonb where key = 'ai_monthly_budget_usd';
  v_r := public.ai_reserve(jsonb_build_object(
    'week_start', v_this, 'step', 'guion', 'model', 'claude-opus-5-5', 'usd', 0.6));
  if v_r->>'error' is distinct from 'tope' or v_r->>'cap' is distinct from 'mensual'
     or v_r->>'message' is distinct from 'Se pasaría el tope mensual: llevado 0.000 + hasta 0.600 > 0.50 USD.'
     or (v_r->>'month_spent')::numeric is distinct from 0 or (v_r->>'week_spent')::numeric is distinct from 0 then
    raise exception 'FALLA §5b: con la semana libre, 0,60 no cabe en un mes de 0,50 → %', v_r;
  end if;
  update public.app_settings set value = '0.5'::jsonb where key = 'ai_weekly_budget_usd';
  v_r := public.ai_reserve(jsonb_build_object(
    'week_start', v_this, 'step', 'guion', 'model', 'claude-opus-5-5', 'usd', 0.6));
  if v_r->>'cap' is distinct from 'mensual' then
    raise exception 'FALLA §5b: si se pasan los dos topes, se dice el mensual → %', v_r;
  end if;
  update public.app_settings set value = '6'::jsonb where key = 'ai_monthly_budget_usd';
  v_r := public.ai_reserve(jsonb_build_object(
    'week_start', v_this, 'step', 'guion', 'model', 'claude-opus-5-5', 'usd', 0.6));
  if v_r->>'error' is distinct from 'tope' or v_r->>'cap' is distinct from 'semanal'
     or coalesce(v_r->>'message', '') not like 'Se pasaría el tope semanal:%' then
    raise exception 'FALLA §5b: con el mes libre, frena el semanal → %', v_r;
  end if;
  update public.app_settings set value = '1.5'::jsonb where key = 'ai_weekly_budget_usd';
  if exists (select 1 from public.ai_runs where tenant_id = public.current_tenant_id()) then
    raise exception 'FALLA §5b: una reserva que no cabe no se anota';
  end if;

  -- c) Lo gastado en el mes antes de esta semana cuenta para el mensual y no
  --    para el semanal: con 5,50 gastados el mes, 0,60 no cabe aunque la
  --    semana esté vacía; 0,40 sí, y la reserva devuelve los dos gastos.
  if v_mes < v_ini then
    insert into public.ai_runs (week_start, step, model, cost_usd, status, created_at)
    values (v_this - 7, 'antes_de_la_semana', 'claude-opus-5-5', 5.5, 'ok', v_ini - interval '1 second');
    if public.ai_spent_this_week() is distinct from 0 or public.ai_spent_this_month() is distinct from 5.5 then
      raise exception 'FALLA §5c: 5,50 del mes antes de la semana → semana %, mes %',
        public.ai_spent_this_week(), public.ai_spent_this_month();
    end if;
    v_r := public.ai_reserve(jsonb_build_object(
      'week_start', v_this, 'step', 'variante', 'model', 'claude-opus-5-5', 'usd', 0.6));
    if v_r->>'cap' is distinct from 'mensual' then
      raise exception 'FALLA §5c: 5,50 + 0,60 pasa el mes aunque quepa la semana → %', v_r;
    end if;
    v_r := public.ai_reserve(jsonb_build_object(
      'week_start', v_this, 'step', 'variante', 'model', 'claude-opus-5-5', 'usd', 0.4));
    if (v_r->>'ok')::boolean is not true or (v_r->>'week_spent')::numeric is distinct from 0.4
       or (v_r->>'month_spent')::numeric is distinct from 5.9 then
      raise exception 'FALLA §5c: 0,40 cabe (semana 0,40, mes 5,90) → %', v_r;
    end if;
    delete from public.ai_runs where tenant_id = public.current_tenant_id();
  else
    raise notice 'OMITIDO §5c: el mes empezó en esta misma semana (no hay gasto del mes fuera de la semana)';
  end if;

  -- d) Los bordes de Quito: el día 1 y el lunes a las 00:00 (05:00 UTC). Una
  --    corrida 3 horas antes del borde es todavía del día anterior en Quito
  --    (un mes o una semana en UTC sí la contaría) y una 1 segundo antes,
  --    también; la del borde justo, ya cuenta. Montos que no se confunden
  --    al sumar.
  if to_char(v_mes at time zone c_tz, 'DD HH24:MI:SS') is distinct from '01 00:00:00'
     or to_char(v_mes at time zone 'UTC', 'HH24:MI') is distinct from '05:00'
     or extract(isodow from v_ini at time zone c_tz) is distinct from 1
     or to_char(v_ini at time zone c_tz, 'HH24:MI:SS') is distinct from '00:00:00' then
    raise exception 'FALLA §5d: los bordes de la prueba no son el día 1 y el lunes de Quito';
  end if;
  insert into public.ai_runs (week_start, step, model, cost_usd, status, created_at) values
    (v_this, 'mes_menos_3h', 'claude-opus-5-5', 0.0001, 'ok', v_mes - interval '3 hours'),
    (v_this, 'mes_menos_1s', 'claude-opus-5-5', 0.0002, 'ok', v_mes - interval '1 second'),
    (v_this, 'dia_1', 'claude-opus-5-5', 0.0004, 'ok', v_mes),
    (v_this, 'lunes_menos_3h', 'claude-opus-5-5', 0.0008, 'ok', v_ini - interval '3 hours'),
    (v_this, 'lunes_menos_1s', 'claude-opus-5-5', 0.0016, 'ok', v_ini - interval '1 second'),
    (v_this, 'lunes', 'claude-opus-5-5', 0.0032, 'ok', v_ini);
  -- El mes cuenta el día 1 y, si la semana empezó dentro del mes, lo de la
  -- semana; la semana cuenta el lunes y, si el mes empezó dentro de la
  -- semana, lo del mes. Nunca lo de antes de cada borde.
  v_exp_m := 0.0004
    + case when v_ini - interval '3 hours' >= v_mes then 0.0008 else 0 end
    + case when v_ini - interval '1 second' >= v_mes then 0.0016 else 0 end
    + case when v_ini >= v_mes then 0.0032 else 0 end;
  v_exp_w := 0.0032
    + case when v_mes - interval '3 hours' >= v_ini then 0.0001 else 0 end
    + case when v_mes - interval '1 second' >= v_ini then 0.0002 else 0 end
    + case when v_mes >= v_ini then 0.0004 else 0 end;
  if public.ai_spent_this_month() is distinct from v_exp_m or public.ai_spent_this_week() is distinct from v_exp_w then
    raise exception 'FALLA §5d: el mes debía sumar % y la semana % → mes %, semana %',
      v_exp_m, v_exp_w, public.ai_spent_this_month(), public.ai_spent_this_week();
  end if;
  -- ai_budget_status y ai_week_input dicen lo mismo, con el tope del mes.
  v_r := public.ai_budget_status();
  if (v_r->>'month_spent')::numeric is distinct from v_exp_m or (v_r->>'month_cap')::numeric is distinct from 6
     or (v_r->>'spent')::numeric is distinct from v_exp_w or (v_r->>'cap')::numeric is distinct from 1.5
     or (public.ai_week_input(v_this)->>'month_spent')::numeric is distinct from v_exp_m
     or (public.ai_week_input(v_this)->>'month_cap')::numeric is distinct from 6 then
    raise exception 'FALLA §5d: ai_budget_status y ai_week_input deben traer el mes → %', v_r;
  end if;
  delete from public.ai_runs where tenant_id = public.current_tenant_id();

  -- e) La nota del freno: un texto de hasta 300 caracteres, sin espacios a
  --    los lados (vacía es sin nota); otra cosa no entra. Se guarda también
  --    al cerrar una reserva.
  v_r := public.ai_log_run(jsonb_build_object(
    'week_start', v_this, 'step', 'resumen', 'model', 'claude-opus-5-5',
    'input_tokens', 0, 'output_tokens', 0, 'cost_usd', 0, 'status', 'tope',
    'note', '  Se pasaría el tope mensual: llevado 5.900 + hasta 0.290 > 6.00 USD.  '));
  if (v_r->>'ok')::boolean is not true
     or (select note from public.ai_runs where id = (v_r->>'id')::uuid)
          is distinct from 'Se pasaría el tope mensual: llevado 5.900 + hasta 0.290 > 6.00 USD.' then
    raise exception 'FALLA §5e: la nota del tope debía guardarse sin espacios → %', v_r;
  end if;
  v_r := public.ai_log_run(jsonb_build_object(
    'week_start', v_this, 'step', 'x', 'input_tokens', 0, 'output_tokens', 0,
    'cost_usd', 0, 'status', 'fallido', 'note', repeat('n', 300)));
  if (v_r->>'ok')::boolean is not true then
    raise exception 'FALLA §5e: una nota de 300 caracteres entra → %', v_r;
  end if;
  for v_r in
    select public.ai_log_run(jsonb_build_object(
             'week_start', v_this, 'step', 'x', 'input_tokens', 0, 'output_tokens', 0,
             'cost_usd', 0, 'status', 'tope', 'note', n))
      from (values (to_jsonb(repeat('n', 301))), ('5'::jsonb), ('{"a":1}'::jsonb), ('true'::jsonb)) as t(n)
  loop
    if v_r->>'error' is distinct from 'invalid_input'
       or v_r->>'message' is distinct from 'La nota de la corrida es un texto de hasta 300 caracteres.' then
      raise exception 'FALLA §5e: una nota de 301 caracteres o que no es texto no entra → %', v_r;
    end if;
  end loop;
  v_r := public.ai_log_run(jsonb_build_object(
    'week_start', v_this, 'step', 'x', 'input_tokens', 0, 'output_tokens', 0,
    'cost_usd', 0, 'status', 'ok', 'note', '   '));
  if (v_r->>'ok')::boolean is not true
     or (select note from public.ai_runs where id = (v_r->>'id')::uuid) is not null then
    raise exception 'FALLA §5e: una nota en blanco es sin nota → %', v_r;
  end if;
  begin
    insert into public.ai_runs (week_start, step, cost_usd, status, note)
    values (v_this, 'nota_vacia', 0, 'ok', '');
    raise exception 'FALLA §5e: la tabla no acepta una nota vacía';
  exception when check_violation then
    null;
  end;

  -- f) De quién es la reserva (IA-TOPE-01 y su revisión): de la SESIÓN que
  --    la abrió. La de service_role (la Edge Function) no la cierra una
  --    sesión del dueño (not_found, sin tocarla: sigue «reserva» a su peor
  --    caso) y sí service_role, con su nota. La de una sesión del dueño (el
  --    panel) no la cierran ni service_role ni otra sesión del MISMO dueño
  --    (npm run ai:week, u otra pestaña): mismo sub, otro session_id; sí la
  --    suya. Un token sin session_id (o con uno que no es un uuid) cuenta por
  --    el usuario, sin romper el largo. reserved_by se conserva al cerrar.
  --    Toda reserva tiene dueño.
  delete from public.ai_runs where tenant_id = public.current_tenant_id();
  v_r := public.ai_reserve(jsonb_build_object(
    'week_start', v_this, 'step', 'resumen', 'model', 'claude-opus-5-5', 'usd', 0.29));
  v_hold := (v_r->>'id')::uuid;
  if (v_r->>'ok')::boolean is not true
     or (select reserved_by from public.ai_runs where id = v_hold) is distinct from 'service_role' then
    raise exception 'FALLA §5f: la reserva de service_role debía quedar a su nombre → %', v_r;
  end if;
  select p.id into v_admin from public.profiles p where p.role = 'admin' order by p.id limit 1;
  if v_admin is null then
    raise notice 'OMITIDO §5f (el dueño): no hay ningún perfil admin en esta base';
  else
    -- La sesión A del dueño (el panel) y la B (npm run ai:week): el mismo sub.
    v_claims := json_build_object('role', 'authenticated', 'sub', v_admin, 'aal', 'aal2',
                                  'session_id', c_sesion_a)::text;
    v_claims_b := json_build_object('role', 'authenticated', 'sub', v_admin, 'aal', 'aal2',
                                    'session_id', c_sesion_b)::text;
    perform set_config('request.jwt.claims', v_claims, true);
    v_r := public.ai_log_run(jsonb_build_object(
      'week_start', v_this, 'step', 'resumen', 'model', 'claude-opus-5-5',
      'input_tokens', 0, 'output_tokens', 0, 'cost_usd', 0, 'status', 'ok',
      'reservation_id', v_hold));
    select * into v_row from public.ai_runs where id = v_hold;
    if v_r->>'error' is distinct from 'not_found' or v_row.status is distinct from 'reserva'
       or v_row.cost_usd is distinct from 0.29 or v_row.reserved_by is distinct from 'service_role' then
      raise exception 'FALLA §5f: el dueño no cierra la reserva de la función → % / %', v_r, to_jsonb(v_row);
    end if;
    -- La de la sesión A queda a nombre de la sesión, no del usuario.
    v_r := public.ai_reserve(jsonb_build_object(
      'week_start', v_this, 'step', 'guion', 'model', 'claude-opus-5-5', 'usd', 0.2));
    v_mine := (v_r->>'id')::uuid;
    if (v_r->>'ok')::boolean is not true
       or (select reserved_by from public.ai_runs where id = v_mine) is distinct from c_sesion_a then
      raise exception 'FALLA §5f: la reserva del dueño debía quedar a su sesión → %', v_r;
    end if;
    -- Otra sesión del mismo dueño no la cierra (ni a costo 0), y no la toca.
    perform set_config('request.jwt.claims', v_claims_b, true);
    v_r := public.ai_log_run(jsonb_build_object(
      'week_start', v_this, 'step', 'guion', 'input_tokens', 0, 'output_tokens', 0,
      'cost_usd', 0, 'reservation_id', v_mine));
    select * into v_row from public.ai_runs where id = v_mine;
    if v_r->>'error' is distinct from 'not_found' or v_row.status is distinct from 'reserva'
       or v_row.cost_usd is distinct from 0.2 or v_row.reserved_by is distinct from c_sesion_a then
      raise exception 'FALLA §5f: otra sesión del mismo dueño no cierra la reserva → % / %', v_r, to_jsonb(v_row);
    end if;
    -- Ni service_role.
    perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
    if (public.ai_log_run(jsonb_build_object(
          'week_start', v_this, 'step', 'guion', 'input_tokens', 0, 'output_tokens', 0,
          'cost_usd', 0, 'reservation_id', v_mine))->>'error') is distinct from 'not_found'
       or (select status from public.ai_runs where id = v_mine) is distinct from 'reserva' then
      raise exception 'FALLA §5f: service_role no cierra la reserva del dueño';
    end if;
    -- Sí la sesión que la abrió, y reserved_by se conserva.
    perform set_config('request.jwt.claims', v_claims, true);
    if (public.ai_log_run(jsonb_build_object(
          'week_start', v_this, 'step', 'guion', 'input_tokens', 10, 'output_tokens', 5,
          'cost_usd', 0.01, 'reservation_id', v_mine))->>'ok')::boolean is not true
       or (select reserved_by from public.ai_runs where id = v_mine) is distinct from c_sesion_a then
      raise exception 'FALLA §5f: la sesión que abrió la reserva la cierra y la conserva a su nombre';
    end if;
    -- Un token sin session_id cuenta por el usuario; uno con un session_id
    -- que no es un uuid (de 70 caracteres) también, sin romper el largo de
    -- reserved_by; la sesión A no cierra esa reserva.
    perform set_config('request.jwt.claims',
      json_build_object('role', 'authenticated', 'sub', v_admin, 'aal', 'aal2')::text, true);
    v_r := public.ai_reserve(jsonb_build_object(
      'week_start', v_this, 'step', 'guion', 'model', 'claude-opus-5-5', 'usd', 0.1));
    v_mine := (v_r->>'id')::uuid;
    if (v_r->>'ok')::boolean is not true
       or (select reserved_by from public.ai_runs where id = v_mine) is distinct from v_admin::text then
      raise exception 'FALLA §5f: sin session_id, la reserva queda al id del dueño → %', v_r;
    end if;
    perform set_config('request.jwt.claims', v_claims, true);
    if (public.ai_log_run(jsonb_build_object(
          'week_start', v_this, 'step', 'guion', 'input_tokens', 0, 'output_tokens', 0,
          'cost_usd', 0, 'reservation_id', v_mine))->>'error') is distinct from 'not_found' then
      raise exception 'FALLA §5f: una sesión no cierra la reserva de un token sin sesión';
    end if;
    perform set_config('request.jwt.claims',
      json_build_object('role', 'authenticated', 'sub', v_admin, 'aal', 'aal2',
                        'session_id', repeat('x', 70))::text, true);
    if (public.ai_log_run(jsonb_build_object(
          'week_start', v_this, 'step', 'guion', 'input_tokens', 0, 'output_tokens', 0,
          'cost_usd', 0.0001, 'reservation_id', v_mine))->>'ok')::boolean is not true then
      raise exception 'FALLA §5f: un session_id que no es un uuid cuenta por el usuario';
    end if;
    perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  end if;
  v_r := public.ai_log_run(jsonb_build_object(
    'week_start', v_this, 'step', 'resumen', 'model', 'claude-opus-5-5',
    'input_tokens', 4000, 'output_tokens', 900, 'cost_usd', 0.0349, 'status', 'fallido',
    'duration_ms', 61000, 'reservation_id', v_hold,
    'note', 'No quedó tiempo para reintentar el paso «resumen» (límite de tiempo de la función).'));
  select * into v_row from public.ai_runs where id = v_hold;
  if (v_r->>'ok')::boolean is not true or v_row.status is distinct from 'fallido' or v_row.cost_usd is distinct from 0.0349
     or v_row.reserved_by is distinct from 'service_role'
     or v_row.note is distinct from 'No quedó tiempo para reintentar el paso «resumen» (límite de tiempo de la función).'
     or (v_r->>'month_spent')::numeric is distinct from public.ai_spent_this_month() then
    raise exception 'FALLA §5f: service_role cierra su reserva con la nota y conserva el dueño → % / %',
      v_r, to_jsonb(v_row);
  end if;
  begin
    insert into public.ai_runs (week_start, step, cost_usd, status)
    values (v_this, 'reserva_sin_dueno', 0.1, 'reserva');
    raise exception 'FALLA §5f: una reserva sin dueño no entra';
  exception when check_violation then
    null;
  end;
  raise notice 'OK §5: tope mensual de 0 a 6 y recortado; frena aunque quepa la semana (cap mensual, y mensual si se pasan los dos); mes y semana desde el día 1 y el lunes 00:00 de Quito; la nota del freno validada y guardada; la reserva solo la cierra la sesión que la abrió (no otra del mismo dueño)';
end $$;
rollback;

-- 6) F-03: la semana sin publicaciones queda «sin_datos» ----------------
-- ai_log_run anota el paso «omitido» sin costo; ai_save_week guarda la
-- semana «sin_datos» y no pisa una lista; un estado inventado no entra.
begin;
do $$
declare
  v_week date := '2024-02-05';
  v_r    jsonb;
begin
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  v_r := public.ai_log_run(jsonb_build_object(
    'week_start', v_week, 'step', 'resumen', 'input_tokens', 0, 'output_tokens', 0, 'cost_usd', 0,
    'status', 'omitido', 'note', 'No hay publicaciones registradas en la semana: se omitió la IA.'));
  if (v_r->>'ok')::boolean is not true
     or (select status from public.ai_runs where week_start = v_week order by created_at desc limit 1) <> 'omitido' then
    raise exception 'FALLA §6a: ai_log_run no anotó el paso omitido → %', v_r;
  end if;
  v_r := public.ai_log_run(jsonb_build_object(
    'week_start', v_week, 'step', 'resumen', 'input_tokens', 0, 'output_tokens', 0, 'cost_usd', 0,
    'status', 'inventado'));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §6b: un estado inventado entró en ai_runs → %', v_r;
  end if;

  v_r := public.ai_save_week(jsonb_build_object('week_start', v_week, 'status', 'sin_datos',
    'summary_3_lines', '', 'evidence', '[]'::jsonb, 'proposals', '[]'::jsonb, 'purchases', '[]'::jsonb));
  if (v_r->>'ok')::boolean is not true
     or (select status from public.weekly_briefs where week_start = v_week) <> 'sin_datos' then
    raise exception 'FALLA §6c: ai_save_week no guardó la semana sin datos → %', v_r;
  end if;
  -- Una semana lista no la pisa una corrida sin publicaciones.
  perform public.ai_save_week(jsonb_build_object('week_start', v_week, 'status', 'listo',
    'summary_3_lines', 'lista §6', 'evidence', '[]'::jsonb, 'proposals', '[]'::jsonb, 'purchases', '[]'::jsonb));
  v_r := public.ai_save_week(jsonb_build_object('week_start', v_week, 'status', 'sin_datos',
    'summary_3_lines', '', 'evidence', '[]'::jsonb, 'proposals', '[]'::jsonb, 'purchases', '[]'::jsonb));
  if v_r->>'error' is distinct from 'invalid_state'
     or (select status from public.weekly_briefs where week_start = v_week) <> 'listo' then
    raise exception 'FALLA §6d: una corrida sin publicaciones pisó la semana lista → %', v_r;
  end if;
  v_r := public.ai_save_week(jsonb_build_object('week_start', v_week, 'status', 'vacia'));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §6e: un estado inventado entró en weekly_briefs → %', v_r;
  end if;
  raise notice 'OK §6: la semana sin publicaciones queda «sin_datos» con su paso «omitido», no pisa una lista y nada inventado entra';
end $$;
rollback;

-- 7) Los topes por proveedor (B8.5) -----------------------------------
begin;
do $$
declare
  v_this  date := (date_trunc('week', now() at time zone 'America/Guayaquil'))::date;
  v_admin uuid := gen_random_uuid();
  v_r     jsonb;
  v_hold  uuid;
begin
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  delete from public.ai_runs where tenant_id = public.current_tenant_id();
  insert into public.app_settings (key, value) values
    ('ai_weekly_budget_usd', '1.5'::jsonb), ('ai_monthly_budget_usd', '6'::jsonb),
    ('ai_image_weekly_budget_usd', '0.5'::jsonb), ('ai_video_monthly_budget_usd', '0'::jsonb)
  on conflict (key) do update set value = excluded.value;

  -- a) Los ajustes nuevos: de 0 a 0,50 las imágenes y de 0 a 4 el video,
  --    como número; el modo del video y el tamaño, de su lista.
  if public.validate_app_setting('ai_image_weekly_budget_usd', '0.5'::jsonb) is not null
     or public.validate_app_setting('ai_image_weekly_budget_usd', '0'::jsonb) is not null
     or public.validate_app_setting('ai_image_weekly_budget_usd', '0.51'::jsonb)
          is distinct from 'El tope semanal de las imágenes con IA va de 0 a 0,50 dólares.'
     or public.validate_app_setting('ai_image_weekly_budget_usd', '"0.5"'::jsonb) is null
     or public.validate_app_setting('ai_video_monthly_budget_usd', '4'::jsonb) is not null
     or public.validate_app_setting('ai_video_monthly_budget_usd', '4.01'::jsonb)
          is distinct from 'El tope mensual del video con IA va de 0 a 4 dólares.'
     or public.validate_app_setting('ai_video_monthly_budget_usd', '-1'::jsonb) is null
     or public.validate_app_setting('ai_video_mode', '"copiar_prompt"'::jsonb) is not null
     or public.validate_app_setting('ai_video_mode', '"api"'::jsonb) is not null
     or public.validate_app_setting('ai_video_mode', '"otro"'::jsonb) is null
     or public.validate_app_setting('ai_image_size', '"1K"'::jsonb) is not null
     or public.validate_app_setting('ai_image_size', '"2K"'::jsonb) is not null
     or public.validate_app_setting('ai_image_size', '"4K"'::jsonb) is null then
    raise exception 'FALLA §7a: la validación de los ajustes de medios';
  end if;
  -- Recortados al leerlos; sin valor, las imágenes su máximo y el video 0.
  update public.app_settings set value = '9'::jsonb where key = 'ai_image_weekly_budget_usd';
  update public.app_settings set value = '90'::jsonb where key = 'ai_video_monthly_budget_usd';
  if public.ai_image_weekly_cap() <> 0.5 or public.ai_video_monthly_cap() <> 4 then
    raise exception 'FALLA §7a: los topes de medios se recortan a su máximo';
  end if;
  delete from public.app_settings where key in ('ai_image_weekly_budget_usd', 'ai_video_monthly_budget_usd');
  if public.ai_image_weekly_cap() <> 0.5 or public.ai_video_monthly_cap() <> 0 then
    raise exception 'FALLA §7a: sin valor, imágenes 0,50 y video 0';
  end if;

  -- b) Una imagen entra en su tope y no toca lo de Claude.
  v_r := public.ai_reserve(jsonb_build_object('week_start', v_this, 'step', 'imagen',
    'model', 'gemini-nano-banana-2.1', 'usd', 0.04, 'provider', 'google'));
  v_hold := public.try_uuid(v_r->>'id');
  if (v_r->>'ok')::boolean is not true or (v_r->>'spent')::numeric <> 0.04
     or public.ai_spent_this_week() <> 0 or public.ai_spent_this_month() <> 0
     or public.ai_image_spent_this_week() <> 0.04
     or (select provider from public.ai_runs where id = v_hold) <> 'google' then
    raise exception 'FALLA §7b: la imagen va a su propio tope → %', v_r;
  end if;
  -- c) Su tope frena (y dice cuál); el video, con 0 de fábrica, también.
  insert into public.app_settings (key, value) values ('ai_image_weekly_budget_usd', '0.05'::jsonb)
  on conflict (key) do update set value = excluded.value;
  v_r := public.ai_reserve(jsonb_build_object('week_start', v_this, 'step', 'imagen_reintento',
    'model', 'gemini-nano-banana-2.1', 'usd', 0.04, 'provider', 'google'));
  if v_r->>'error' is distinct from 'tope' or v_r->>'cap' is distinct from 'imagenes_semanal'
     or v_r->>'message' is distinct from 'Se pasaría el tope semanal de las imágenes: llevado 0.040 + hasta 0.040 > 0.05 USD.' then
    raise exception 'FALLA §7c: el tope de las imágenes → %', v_r;
  end if;
  v_r := public.ai_reserve(jsonb_build_object('week_start', v_this, 'step', 'video',
    'model', 'gemini-omni-1.1-flash', 'usd', 0.8, 'provider', 'google'));
  if v_r->>'error' is distinct from 'tope' or v_r->>'cap' is distinct from 'video_mensual' then
    raise exception 'FALLA §7c: el video con tope 0 → %', v_r;
  end if;
  -- d) Los de Claude no frenan a Google ni al revés.
  update public.app_settings set value = '0'::jsonb where key = 'ai_weekly_budget_usd';
  update public.app_settings set value = '0.5'::jsonb where key = 'ai_image_weekly_budget_usd';
  v_r := public.ai_reserve(jsonb_build_object('week_start', v_this, 'step', 'imagen',
    'model', 'gemini-nano-banana-2.1', 'usd', 0.04, 'provider', 'google'));
  if (v_r->>'ok')::boolean is not true then
    raise exception 'FALLA §7d: el semanal de Claude en 0 no frena una imagen → %', v_r;
  end if;
  update public.app_settings set value = '1.5'::jsonb where key = 'ai_weekly_budget_usd';
  update public.app_settings set value = '0'::jsonb where key = 'ai_image_weekly_budget_usd';
  v_r := public.ai_reserve(jsonb_build_object('week_start', v_this, 'step', 'guion',
    'model', 'claude-opus-5-5', 'usd', 0.1));
  if (v_r->>'ok')::boolean is not true
     or (select provider from public.ai_runs where id = public.try_uuid(v_r->>'id')) <> 'anthropic' then
    raise exception 'FALLA §7d: las imágenes sin tope no frenan a Claude → %', v_r;
  end if;
  -- e) Google solo anota pasos de medios; un proveedor que no existe, no.
  if public.ai_reserve(jsonb_build_object('week_start', v_this, 'step', 'resumen',
       'model', 'x', 'usd', 0.01, 'provider', 'google'))->>'error' is distinct from 'invalid_input'
     or public.ai_reserve(jsonb_build_object('week_start', v_this, 'step', 'imagen',
       'model', 'x', 'usd', 0.01, 'provider', 'openai'))->>'error' is distinct from 'invalid_input'
     or public.ai_log_run(jsonb_build_object('week_start', v_this, 'step', 'guion', 'input_tokens', 0,
       'output_tokens', 0, 'cost_usd', 0, 'provider', 'google'))->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §7e: Google solo en imagen o video, y solo dos proveedores';
  end if;
  begin
    insert into public.ai_runs (week_start, step, provider) values (v_this, 'resumen', 'google');
    raise exception 'FALLA §7e: la tabla aceptó una corrida de Google que no es de medios';
  exception when check_violation then
    null;
  end;
  -- f) Cerrar la reserva de la imagen: con su proveedor sí, con otro no.
  v_r := public.ai_log_run(jsonb_build_object('week_start', v_this, 'step', 'imagen', 'model', 'gemini-nano-banana-2.1',
    'input_tokens', 0, 'output_tokens', 0, 'cost_usd', 0.034, 'reservation_id', v_hold));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §7f: sin decir Google no se cierra una reserva de Google → %', v_r;
  end if;
  v_r := public.ai_log_run(jsonb_build_object('week_start', v_this, 'step', 'imagen', 'model', 'gemini-nano-banana-2.1',
    'input_tokens', 0, 'output_tokens', 0, 'cost_usd', 0.034, 'reservation_id', v_hold, 'provider', 'google'));
  if (v_r->>'ok')::boolean is not true
     or (select status from public.ai_runs where id = v_hold) <> 'ok'
     or (select cost_usd from public.ai_runs where id = v_hold) <> 0.034
     or (select provider from public.ai_runs where id = v_hold) <> 'google' then
    raise exception 'FALLA §7f: la reserva de la imagen se cierra con su costo → %', v_r;
  end if;

  -- g) Los seis montos (y los cuatro de antes).
  v_r := public.ai_budget_status();
  if not (v_r ?& array['cap', 'spent', 'month_cap', 'month_spent', 'translation_cap', 'translation_spent',
                       'image_cap', 'image_spent', 'video_cap', 'video_spent', 'total_month_spent'])
     or (v_r->>'image_spent')::numeric <> 0.074
     or (v_r->>'spent')::numeric <> 0.1
     or (v_r->>'total_month_spent')::numeric <> 0.174 then
    raise exception 'FALLA §7g: ai_budget_status con los seis montos → %', v_r;
  end if;

  -- h) Los frenos: solo el dueño, de 1 a 50, el último primero.
  perform public.ai_log_run(jsonb_build_object('week_start', v_this, 'step', 'imagen', 'input_tokens', 0,
    'output_tokens', 0, 'cost_usd', 0, 'status', 'tope', 'provider', 'google',
    'note', 'Se pasaría el tope semanal de las imágenes (prueba §7).'));
  if public.ai_recent_stops(5)->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §7h: service_role no ve los frenos del panel';
  end if;
  insert into auth.users (id, email) values (v_admin, 'b85-admin-' || v_admin || '@ci.test');
  update public.profiles set role = 'admin' where id = v_admin;
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  v_r := public.ai_recent_stops(5);
  if (v_r->>'ok')::boolean is not true
     or v_r->'stops'->0->>'note' <> 'Se pasaría el tope semanal de las imágenes (prueba §7).'
     or v_r->'stops'->0->>'provider' <> 'google'
     or public.ai_recent_stops(0)->>'error' is distinct from 'invalid_input'
     or public.ai_recent_stops(51)->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §7h: los frenos para el dueño → %', v_r;
  end if;

  -- i) La clave de Google: largo y caracteres, no la forma «AIza».
  if public.integration_input_error('google', 'AQ.' || repeat('a', 40), '{}'::jsonb) is not null
     or public.integration_input_error('google', 'AIza' || repeat('b', 35), '{}'::jsonb) is not null
     or public.integration_input_error('google', 'corta', '{}'::jsonb) is null
     or public.integration_input_error('google', repeat('c', 30) || ' espacio', '{}'::jsonb) is null
     or pg_get_constraintdef((select oid from pg_constraint where conname = 'integration_secrets_provider_check'))
          not like '%google%' then
    raise exception 'FALLA §7i: la clave de Google';
  end if;
  raise notice 'OK §7: topes por proveedor (imágenes por semana, video por mes, aparte de Claude); seis montos; frenos del dueño; la clave de Google';
end $$;
rollback;
