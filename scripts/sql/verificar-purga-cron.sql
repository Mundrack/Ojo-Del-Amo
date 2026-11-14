-- =====================================================================
-- La purga del historial de pg_cron (B9.1, migración 20261027060000) ·
-- pruebas como postgres (CI y npm run ci:local). El bloque va en una
-- transacción que se deshace.
--
-- 1) purge_cron_history borra las corridas de más de 30 días, deja las
--    recientes y la última de cada tarea (Configuración → Automatizaciones la
--    muestra), y está programada cada semana.
-- 2) Por la API nadie la llama (42501).
-- =====================================================================
\set ON_ERROR_STOP on

begin;
do $$
declare
  v_old1   bigint;
  v_old2   bigint;
  v_last   bigint;
  v_alone  bigint;
  v_recent bigint;
  v_n      integer;
  -- Los runid a mano (postgres no usa la secuencia de pg_cron en Supabase),
  -- por encima del último y en orden: el más alto de cada tarea es su última.
  v_base   bigint := (select coalesce(max(runid), 0) + 1000 from cron.job_run_details);
begin
  -- Tareas de prueba con ids negativos: no chocan con las de verdad.
  insert into cron.job_run_details (runid, jobid, status, start_time, end_time)
  values (v_base + 1, -101, 'succeeded', now() - interval '40 days', now() - interval '40 days') returning runid into v_old1;
  insert into cron.job_run_details (runid, jobid, status, start_time, end_time)
  values (v_base + 2, -101, 'succeeded', now() - interval '39 days', now() - interval '39 days') returning runid into v_old2;
  -- La última de la tarea -101, aunque tenga 35 días, se queda.
  insert into cron.job_run_details (runid, jobid, status, start_time, end_time)
  values (v_base + 3, -101, 'failed', now() - interval '35 days', now() - interval '35 days') returning runid into v_last;
  insert into cron.job_run_details (runid, jobid, status, start_time, end_time)
  values (v_base + 4, -102, 'succeeded', now() - interval '40 days', null) returning runid into v_alone;
  insert into cron.job_run_details (runid, jobid, status, start_time, end_time)
  values (v_base + 5, -102, 'succeeded', now() - interval '1 day', now() - interval '1 day') returning runid into v_recent;
  v_n := public.purge_cron_history();
  if v_n < 3
     or exists (select 1 from cron.job_run_details where runid in (v_old1, v_old2, v_alone))
     or (select count(*) from cron.job_run_details where runid in (v_last, v_recent)) <> 2 then
    raise exception 'FALLA §1: la purga borra lo viejo y deja lo reciente y la última de cada tarea (borró %)', v_n;
  end if;
  if not exists (select 1 from cron.job where jobname = 'cron-history-weekly'
                  and command = 'select public.purge_cron_history()')
     or not exists (select 1 from public.automation_catalog()
                     where jobname = 'cron-history-weekly' and schedule_kind = 'weekly' and pausable) then
    raise exception 'FALLA §1: la tarea semanal y su fila del catálogo';
  end if;
  raise notice 'OK §1: borra lo de más de 30 días, deja lo reciente y la última de cada tarea; corre cada semana';

  set local role authenticated;
  begin
    perform public.purge_cron_history();
    reset role;
    raise exception 'FALLA §2: authenticated llamó a la purga';
  exception when insufficient_privilege then
    reset role;
  end;
  raise notice 'OK §2: por la API nadie la llama';
end $$;
rollback;
