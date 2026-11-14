-- =====================================================================
-- Fuentes oficiales (H24) · pruebas como postgres (CI, docs/16 §5). Cada
-- bloque va en una transacción que se deshace.
--
-- 1) El job sources-weekly existe (lunes 10:30 UTC, antes del lote).
-- 2) Integraciones valida la clave de YouTube y el token + ID de Meta.
-- 3) Con el rol service_role (el de la Edge Function) collector_targets da
--    las cuentas activas de la red y la ventana de 8 días; el upsert guarda,
--    actualiza la misma URL, salta lo inválido o de otra red y marca la
--    cuenta como api; collector_record_run anota la corrida.
-- 4) jobs_dispatch no despierta el recolector sin claves (con pg_net).
-- =====================================================================
\set ON_ERROR_STOP on

-- 1) El job ---------------------------------------------------------
do $$
begin
  if not exists (select 1 from cron.job
                  where jobname = 'sources-weekly' and schedule = '30 10 * * 1' and active) then
    raise exception 'FALLA §1: falta el job sources-weekly de los lunes a las 10:30 UTC';
  end if;
  raise notice 'OK §1: el job sources-weekly';
end $$;

-- 2) Integraciones ---------------------------------------------------
do $$
begin
  if public.integration_input_error('youtube', 'AIza' || repeat('a', 35), '{}'::jsonb) is not null
     or public.integration_input_error('youtube', 'mala', '{}'::jsonb) is null
     or public.integration_input_error('meta', repeat('b', 40), '{"ig_user_id":"17841400000000000"}'::jsonb) is not null
     or public.integration_input_error('meta', repeat('b', 40), '{}'::jsonb) is null
     or public.integration_input_error('meta', 'corto', '{"ig_user_id":"17841400000000000"}'::jsonb) is null
     or public.integration_input_error('tiktok', repeat('b', 40), '{}'::jsonb) is null then
    raise exception 'FALLA §2: la validación de las claves de YouTube y Meta';
  end if;
  raise notice 'OK §2: Integraciones valida youtube y meta; tiktok no es una integración';
end $$;

-- 3) El recolector como service_role -----------------------------------
begin;
do $$
declare
  v_comp uuid;
  v_ig   uuid;
  v_t    jsonb;
  v_r    jsonb;
  v_url  text := 'https://www.youtube.com/watch?v=sql' || substr(gen_random_uuid()::text, 1, 8);
begin
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  insert into public.competitors (name, platform, handle)
  values ('Fuente §3', 'youtube', 'h3-' || gen_random_uuid()) returning id into v_comp;
  insert into public.competitors (name, platform, handle)
  values ('Fuente IG §3', 'instagram', 'ig3-' || gen_random_uuid()) returning id into v_ig;

  v_t := public.collector_targets('youtube');
  if (v_t->>'ok')::boolean is not true or (v_t->>'limit')::int <> 25
     or (v_t->>'since')::date <> (now() at time zone 'America/Guayaquil')::date - 8
     or not exists (select 1 from jsonb_array_elements(v_t->'accounts') a where (a->>'id')::uuid = v_comp)
     or exists (select 1 from jsonb_array_elements(v_t->'accounts') a where (a->>'id')::uuid = v_ig) then
    raise exception 'FALLA §3: collector_targets → %', v_t;
  end if;
  if public.collector_targets('tiktok')->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §3: tiktok no se recolecta por API';
  end if;

  v_r := public.collector_upsert_posts(jsonb_build_object('platform', 'youtube', 'posts', jsonb_build_array(
    jsonb_build_object('competitor_id', v_comp, 'url', v_url, 'post_type', 'video_corto',
                       'published_at', now(), 'views', 10, 'likes', 1, 'comments', 0),
    jsonb_build_object('competitor_id', v_comp, 'url', 'http://inseguro', 'post_type', 'foto', 'published_at', now()),
    jsonb_build_object('competitor_id', v_ig, 'url', 'https://www.instagram.com/p/x/', 'post_type', 'foto', 'published_at', now()),
    jsonb_build_object('competitor_id', v_comp, 'url', v_url || 'b', 'post_type', 'rara', 'published_at', now()),
    jsonb_build_object('competitor_id', v_comp, 'url', v_url || 'c', 'post_type', 'foto', 'published_at', 'ayer'))));
  if (v_r->>'inserted')::int <> 1 or (v_r->>'skipped')::int <> 4 or (v_r->>'updated')::int <> 0 then
    raise exception 'FALLA §3: el primer upsert guarda 1 y salta 4 → %', v_r;
  end if;
  v_r := public.collector_upsert_posts(jsonb_build_object('platform', 'youtube', 'posts', jsonb_build_array(
    jsonb_build_object('competitor_id', v_comp, 'url', v_url, 'post_type', 'video_corto',
                       'published_at', now(), 'views', 50, 'likes', 7, 'comments', 2, 'caption_public', 'nuevo texto'))));
  if (v_r->>'updated')::int <> 1 or (v_r->>'inserted')::int <> 0 then
    raise exception 'FALLA §3: el segundo upsert actualiza → %', v_r;
  end if;
  if (select likes from public.competitor_posts where url = v_url) <> 7
     or (select caption_public from public.competitor_posts where url = v_url) <> 'nuevo texto'
     or (select count(*) from public.competitor_posts where competitor_id = v_comp) <> 1 then
    raise exception 'FALLA §3: la misma URL se actualiza, no se duplica';
  end if;
  if (select source from public.competitors where id = v_comp) <> 'api'
     or (select source from public.competitors where id = v_ig) <> 'manual' then
    raise exception 'FALLA §3: solo la cuenta con publicaciones por API queda marcada';
  end if;
  if public.collector_upsert_posts(jsonb_build_object('platform', 'tiktok', 'posts', '[]'::jsonb))->>'error'
     is distinct from 'invalid_input' then
    raise exception 'FALLA §3: el upsert valida la red';
  end if;

  v_r := public.collector_record_run(jsonb_build_object('platform', 'youtube', 'status', 'ok',
    'competitors', 1, 'fetched', 1, 'inserted', 1, 'updated', 0, 'note', 'prueba §3', 'triggered_by', 'cron'));
  if (v_r->>'ok')::boolean is not true
     or not exists (select 1 from public.source_runs where id = (v_r->>'id')::uuid and triggered_by = 'cron') then
    raise exception 'FALLA §3: collector_record_run → %', v_r;
  end if;
  if public.collector_record_run(jsonb_build_object('platform', 'tiktok', 'status', 'ok'))->>'error'
     is distinct from 'invalid_input' then
    raise exception 'FALLA §3: collector_record_run valida la red';
  end if;
  raise notice 'OK §3: cuentas y ventana; upsert por URL; lo inválido se salta; la cuenta queda api; la corrida se anota';
end $$;
rollback;

-- 4) El despertador sin claves ---------------------------------------
begin;
do $$
declare
  v_before bigint;
  v_after  bigint;
begin
  if to_regclass('net.http_request_queue') is null then
    raise notice 'OMITIDO §4: sin pg_net en esta base';
    return;
  end if;
  if not exists (select 1 from vault.secrets where name = 'jobs_base_url') then
    perform vault.create_secret('http://kong:8000/functions/v1', 'jobs_base_url');
  end if;
  if not exists (select 1 from vault.secrets where name = 'jobs_dispatch_token') then
    perform vault.create_secret('token-de-prueba-h24', 'jobs_dispatch_token');
  end if;
  delete from public.integration_secrets where provider in ('youtube', 'meta');
  select count(*) into v_before from net.http_request_queue;
  perform public.jobs_dispatch('sources-collect');
  select count(*) into v_after from net.http_request_queue;
  if v_after <> v_before then
    raise exception 'FALLA §4: jobs_dispatch despertó el recolector sin claves';
  end if;
  insert into public.integration_secrets (provider, secret_id, last4) values ('youtube', gen_random_uuid(), 'abcd');
  perform public.jobs_dispatch('sources-collect');
  select count(*) into v_after from net.http_request_queue;
  if v_after <> v_before + 1 then
    raise exception 'FALLA §4: jobs_dispatch no despertó el recolector con una clave';
  end if;
  raise notice 'OK §4: el despertador solo llama con alguna clave cargada';
end $$;
rollback;
