-- =====================================================================
-- La tarea que no puede despertar su Edge Function lo avisa (D78; F-336;
-- 29-oct).
--
-- `jobs_post` busca en Vault `jobs_base_url` y `jobs_dispatch_token`; si
-- falta alguno devuelve false sin llamar a nadie, y `jobs_dispatch` (void)
-- terminaba bien: pg_cron anotaba «succeeded» y Configuración →
-- Automatizaciones decía «salió bien» aunque la tarea no hiciera nada. En
-- la base local del dueño falta el token: el reloj del SRI (cada minuto)
-- corría «bien» con dos facturas en cola que nunca salían.
--
-- Qué cambia: `jobs_dispatch` v11 = la v10 (20261027250000) con un solo
-- envío al final (la rama de PayPhone ya no tiene el suyo) y, si había
-- trabajo y `jobs_post` devolvió false, un aviso en `automation_notices` en
-- la tarea de pg_cron que la llama (el mapa función → tarea; compliance-daily
-- la llama por compliance_daily()), uno cada 20 horas por tarea: las diarias
-- corren cada 24 y con 24 justas el aviso de mañana a la misma hora no
-- saldría. `list_automations` v2 y la tarjeta de la tarea ya lo muestran
-- (F-16b). Las salidas tempranas («sin trabajo») no cambian: sin trabajo no
-- hay aviso. Descartado `raise warning`: pg_cron anota «succeeded» igual y
-- nadie lo lee. El token no se crea aquí (pregunta 52 del dueño).
--
-- Idempotente (create or replace y revoke) y no destructiva. Se revierte
-- volviendo a crear la v10 en una migración nueva.
-- =====================================================================

create or replace function public.jobs_dispatch(p_function text)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  -- Lo que se quedó «running» más de esto vuelve a la cola (translation_jobs_claim).
  c_stuck    constant interval := interval '15 minutes';
  -- Con menos de esto libre en un tope no cabe ni un lote de traducción (el
  -- peor caso de uno es ~0,005 USD): no se despierta la función, que si no
  -- dejaría cada 5 minutos una corrida «tope» en ai_runs.
  c_min_room constant numeric := 0.01;
  -- F-336: cada cuánto se repite el aviso de una tarea que no puede despertar
  -- su función (menos de 24 horas: las diarias también avisan cada día).
  c_notice_every  constant interval := interval '20 hours';
  c_no_dispatcher constant text :=
    'Esta tarea no hace nada en esta base: al despertador le falta su dirección o su clave en Vault (jobs_base_url, jobs_dispatch_token). Lo pendiente espera en la cola hasta que se carguen (docs/08).';
  v_job text;
begin
  if p_function not in ('sri-invoices', 'receipt-cleanup', 'compliance-reminders', 'ai-weekly', 'sources-collect',
                        'translate', 'payphone') then
    return;
  end if;
  -- Solo si hay algo que hacer: la cola del SRI, archivos por borrar (desde
  -- B8.8 también los de los activos, los oficios y las imágenes con IA, F-124),
  -- recordatorios por mandar o una semana de la IA que todavía no está lista.
  if p_function = 'sri-invoices' and (not public.is_module_enabled('module_facturacion')
     or cardinality(public.sri_due_invoices(1)) = 0) then
    return;
  end if;
  if p_function = 'receipt-cleanup'
     and not exists (select 1 from public.receipt_cleanup_queue where processed_at is null)
     and jsonb_array_length(public.invoices_expired(1)) = 0
     and jsonb_array_length(public.employee_documents_to_remove(1)) = 0
     and jsonb_array_length(public.compliance_receipts_to_remove(1)) = 0
     and jsonb_array_length(public.asset_documents_to_remove(1)) = 0
     and jsonb_array_length(public.authority_files_to_remove(1)) = 0
     and jsonb_array_length(public.ai_media_to_remove(1)) = 0 then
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
  -- Sin claves de YouTube ni de Meta no hay nada que recolectar.
  if p_function = 'sources-collect' and not exists (
       select 1 from public.integration_secrets
        where tenant_id = public.current_tenant_id() and provider in ('youtube', 'meta')) then
    return;
  end if;
  -- B7.1: la traducción, solo con el motor «ai», algo en la cola y los
  -- topes con lugar (el suyo, el semanal y el mensual de la IA).
  if p_function = 'translate' and (
       public.translation_engine() <> 'ai'
       or not exists (select 1 from public.translation_jobs
                       where status = 'pending' or (status = 'running' and updated_at < now() - c_stuck))
       or public.ai_translation_spent_this_month() + c_min_room > public.ai_translation_cap()
       or public.ai_spent_this_week() + c_min_room > public.ai_weekly_cap()
       or public.ai_spent_this_month() + c_min_room > public.ai_monthly_cap()) then
    return;
  end if;
  -- F-140: PayPhone, solo si hay una anulación que todavía se puede hacer hoy.
  if p_function = 'payphone' and jsonb_array_length(public.online_payments_reverse_due(1)) = 0 then
    return;
  end if;
  if public.jobs_post(p_function, case when p_function = 'payphone'
                                       then jsonb_build_object('action', 'reverse_pending')
                                       else jsonb_build_object('action', 'process_queue') end) then
    return;
  end if;
  -- F-336: había trabajo y nadie lo va a hacer. El aviso va en la tarea de
  -- pg_cron que llama a esta función.
  v_job := case p_function
             when 'sri-invoices' then 'sri-dispatch'
             when 'receipt-cleanup' then 'receipt-cleanup-daily'
             when 'compliance-reminders' then 'compliance-daily'
             when 'ai-weekly' then 'ai-weekly'
             when 'sources-collect' then 'sources-weekly'
             when 'translate' then 'translation-dispatch'
             when 'payphone' then 'payphone-reverse'
           end;
  if not exists (select 1 from public.automation_notices n
                  where n.tenant_id = public.current_tenant_id() and n.jobname = v_job
                    and n.message = c_no_dispatcher and n.created_at > now() - c_notice_every) then
    insert into public.automation_notices (jobname, message) values (v_job, c_no_dispatcher);
  end if;
end $$;
revoke all on function public.jobs_dispatch(text) from public, anon, authenticated;
