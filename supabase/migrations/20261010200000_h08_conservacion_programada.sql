-- =====================================================================
-- H08 · Conservación programada con pg_cron (docs/21, bloque 3; P1, P4; DR13)
--
-- La política de conservación («Aplicar ahora» en Datos personales) pasa a
-- correr sola el día 1 de cada mes. No basta con programar
-- anonymize_old_orders: exige is_admin(), que depende de auth.uid(), y bajo
-- pg_cron no hay sesión: fallaría todos los meses sin que nadie se entere.
--
-- Por eso la lógica se muda a run_scheduled_retention(): SECURITY DEFINER,
-- sin is_admin(), revocada a public/anon/authenticated (solo la llaman el
-- job y anonymize_old_orders, que conserva la exigencia de admin). Cada
-- corrida deja una fila en retention_runs (inicio, fin, resultado, filas
-- tocadas, comprobantes encolados, error), que el panel muestra por
-- get_retention_status(). Los comprobantes no se borran desde SQL
-- (storage.protect_delete): el job los encola y el botón del panel los
-- borra, como hasta ahora.
--
-- pg_cron trabaja en UTC: '0 8 1 * *' es el día 1 a las 03:00 de Ecuador.
-- Expand e idempotente: el job se reprograma por nombre.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) pg_cron (en Supabase viene preinstalado; aquí solo se habilita)
-- ---------------------------------------------------------------------
create extension if not exists pg_cron with schema pg_catalog;
do $$
begin
  grant usage on schema cron to postgres;
  grant all privileges on all tables in schema cron to postgres;
exception when others then
  raise warning 'Permisos de cron ya concedidos o no modificables: % / %', sqlstate, sqlerrm;
end $$;

-- ---------------------------------------------------------------------
-- 2) retention_runs · una fila por corrida (job o botón)
-- ---------------------------------------------------------------------
create table if not exists public.retention_runs (
  id                  bigint generated always as identity primary key,
  tenant_id           uuid not null default public.current_tenant_id()
                      references public.tenants(id) on delete cascade,
  source              text not null check (source in ('cron', 'manual')),
  started_at          timestamptz not null default now(),
  finished_at         timestamptz,
  ok                  boolean,
  contact_days        integer,
  billing_years       integer,
  abandoned_cancelled integer,
  contact_anonymized  integer,
  billing_anonymized  integer,
  receipts_queued     integer,
  error               text check (error is null or char_length(error) <= 500)
);
create index if not exists retention_runs_started_idx on public.retention_runs (started_at desc);
alter table public.retention_runs enable row level security;
revoke all on public.retention_runs from anon;
revoke insert, update, delete on public.retention_runs from authenticated;
drop policy if exists retention_runs_admin_select on public.retention_runs;
create policy retention_runs_admin_select on public.retention_runs
  for select to authenticated using ((select public.is_admin()));
comment on table public.retention_runs is
  'Corridas de la política de conservación (H08): las escribe run_scheduled_retention(); el admin solo las lee.';

-- ---------------------------------------------------------------------
-- 3) run_scheduled_retention · la lógica, en un solo lugar y sin sesión
-- ---------------------------------------------------------------------
create or replace function public.run_scheduled_retention(
  p_source        text default 'cron',
  p_contact_days  int  default null,
  p_billing_years int  default null
)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  v_uid        uuid := auth.uid();
  v_run_id     bigint;
  v_ids        uuid[];
  v_billing    int := 0;
  v_receipts   int := 0;
  v_cancelled  int := 0;
  v_new_days   int;
  v_other_days int;
  v_id         uuid;
begin
  if p_source not in ('cron', 'manual') then
    p_source := 'manual';
  end if;
  -- Sin argumentos, los plazos son los de Configuración → Datos (H07).
  p_contact_days  := coalesce(p_contact_days,
    (select public.try_int(value #>> '{}') from public.app_settings where key = 'contact_retention_days'), 90);
  p_billing_years := coalesce(p_billing_years,
    (select public.try_int(value #>> '{}') from public.app_settings where key = 'billing_retention_years'), 7);
  if p_contact_days < 30 or p_billing_years < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El plazo mínimo es de 30 días para contacto y 1 año para facturación.');
  end if;

  insert into public.retention_runs (source, contact_days, billing_years)
  values (p_source, p_contact_days, p_billing_years)
  returning id into v_run_id;

  begin
    -- 0) Pedidos abandonados: nadie los cerró. Se cancelan (el trigger devuelve
    --    el stock y deja el evento) y así entran en la retención de abajo.
    --    Las reservas cuentan desde su fecha, no desde que se pidieron.
    v_new_days   := coalesce((select public.try_int(value #>> '{}') from public.app_settings where key = 'abandoned_new_days'), 3);
    v_other_days := coalesce((select public.try_int(value #>> '{}') from public.app_settings where key = 'abandoned_other_days'), 7);
    for v_id in
      select id from public.orders
       where anonymized_at is null
         and (
           (status = 'nueva' and payment_status = 'pendiente'
            and greatest(created_at, coalesce(reservation_at, created_at)) < now() - make_interval(days => greatest(v_new_days, 1)))
           or
           (status in ('preparando', 'motorizado', 'retirada')
            and greatest(created_at, coalesce(reservation_at, created_at)) < now() - make_interval(days => greatest(v_other_days, 1)))
         )
    loop
      begin
        update public.orders set status = 'cancelada' where id = v_id;
        v_cancelled := v_cancelled + 1;
      exception when others then
        raise warning 'run_scheduled_retention no pudo cancelar %: % / %', v_id, sqlstate, sqlerrm;
      end;
    end loop;

    -- a) Pedidos cerrados con datos de contacto vencidos.
    select coalesce(array_agg(id), '{}'::uuid[]) into v_ids
      from public.orders
     where anonymized_at is null
       and status in ('entregado', 'cancelada')
       and created_at < now() - make_interval(days => p_contact_days);

    -- b) Sus comprobantes, a la cola de borrado del bucket.
    insert into public.receipt_cleanup_queue (path, reason)
    select public.receipt_path(payment_receipt_url), 'retention'
      from public.orders
     where id = any(v_ids)
       and public.receipt_path(payment_receipt_url) is not null
    on conflict (path) do nothing;
    get diagnostics v_receipts = row_count;

    -- c) Contacto operativo.
    update public.orders
       set customer_phone = null, address = null, delivery_reference = null,
           notes = null, allergy_notes = null, health_consent_at = null,
           payment_receipt_url = null,
           customer_name = case when billing_type = 'factura' then customer_name else 'Cliente' end,
           billing_name  = case when billing_type = 'factura' then billing_name end,
           billing_email = case when billing_type = 'factura' then billing_email end,
           anonymized_at = now()
     where id = any(v_ids);

    update public.order_items set notes = null
     where order_id = any(v_ids) and notes is not null;

    insert into public.order_events (order_id, event, actor, note)
    select unnest(v_ids), 'anonimizado', v_uid,
           format('Conservación (%s): datos de contacto retirados a los %s días', p_source, p_contact_days);

    -- d) Facturación, pasados los años de obligación tributaria.
    update public.orders
       set customer_name = 'Cliente', billing_name = null, billing_id = null,
           billing_email = null, billing_address = null
     where billing_type = 'factura'
       and created_at < now() - make_interval(years => p_billing_years)
       and (customer_name <> 'Cliente' or billing_name is not null or billing_id is not null
            or billing_email is not null or billing_address is not null);
    get diagnostics v_billing = row_count;
  exception when others then
    raise warning 'run_scheduled_retention falló: % / %', sqlstate, sqlerrm;
    update public.retention_runs
       set finished_at = now(), ok = false, error = left(sqlstate || ' ' || sqlerrm, 500)
     where id = v_run_id;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No se pudo ejecutar la política de conservación.', 'run_id', v_run_id);
  end;

  update public.retention_runs
     set finished_at = now(), ok = true,
         abandoned_cancelled = v_cancelled,
         contact_anonymized = coalesce(array_length(v_ids, 1), 0),
         billing_anonymized = v_billing,
         receipts_queued = v_receipts
   where id = v_run_id;

  return jsonb_build_object('ok', true,
    'run_id', v_run_id,
    'abandoned_cancelled', v_cancelled,
    'contact_anonymized', coalesce(array_length(v_ids, 1), 0),
    'billing_anonymized', v_billing, 'receipts_queued', v_receipts);
end;
$fn$;
revoke all on function public.run_scheduled_retention(text, int, int) from public, anon, authenticated;
comment on function public.run_scheduled_retention(text, int, int) is
  'Política de conservación sin sesión (H08): la llama el job retention-monthly de pg_cron y, con admin, anonymize_old_orders. Deja una fila en retention_runs.';

-- ---------------------------------------------------------------------
-- 4) anonymize_old_orders · sigue exigiendo admin; la lógica vive arriba
-- ---------------------------------------------------------------------
create or replace function public.anonymize_old_orders(
  p_contact_days  int default null,
  p_billing_years int default null
)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador ejecuta la política de conservación.');
  end if;
  return public.run_scheduled_retention('manual', p_contact_days, p_billing_years);
end;
$fn$;
revoke all on function public.anonymize_old_orders(int, int) from public, anon;
grant execute on function public.anonymize_old_orders(int, int) to authenticated;
comment on function public.anonymize_old_orders(int, int) is
  'Botón «Aplicar ahora» (solo admin): corre run_scheduled_retention con origen manual. Sin argumentos usa los plazos de Configuración (H07).';

-- ---------------------------------------------------------------------
-- 5) get_retention_status · última corrida, cola y job, para el panel
-- ---------------------------------------------------------------------
create or replace function public.get_retention_status()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $fn$
declare v_job jsonb;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador ve el estado de la conservación.');
  end if;
  begin
    select jsonb_build_object('schedule', j.schedule, 'active', j.active)
      into v_job
      from cron.job j where j.jobname = 'retention-monthly' limit 1;
  exception when others then
    v_job := null;
  end;
  return jsonb_build_object(
    'ok', true,
    'last_run', (
      select to_jsonb(r) - 'tenant_id'
        from public.retention_runs r
       where r.tenant_id = public.current_tenant_id()
       order by r.started_at desc limit 1),
    'queued_receipts', (select count(*) from public.receipt_cleanup_queue where processed_at is null),
    'job', v_job
  );
end $fn$;
revoke all on function public.get_retention_status() from public, anon;
grant execute on function public.get_retention_status() to authenticated;

-- ---------------------------------------------------------------------
-- 6) El job: una sola vez aunque la migración corra dos veces
-- ---------------------------------------------------------------------
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'retention-monthly';
  perform cron.schedule('retention-monthly', '0 8 1 * *',
    $job$select public.run_scheduled_retention('cron')$job$);
exception when others then
  raise warning 'No se pudo programar retention-monthly: % / %', sqlstate, sqlerrm;
end $$;
