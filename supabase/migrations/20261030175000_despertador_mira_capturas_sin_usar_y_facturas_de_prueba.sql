-- =====================================================================
-- El despertador de la limpieza diaria mira también las capturas que
-- nadie usó y los archivos de las facturas de prueba borradas (F-367;
-- 3-nov).
--
-- `jobs_dispatch` v11 (20261029325000:27) despierta a `receipt-cleanup`
-- solo si hay algo en `receipt_cleanup_queue` sin procesar, facturas
-- vencidas (`invoices_expired`) o archivos vencidos de los documentos del
-- personal, las declaraciones, los activos, los oficios o las imágenes con
-- IA. Pero esa Edge Function borra además dos cosas que el despertador no
-- miraba (`supabase/functions/receipt-cleanup/index.ts:83` y `:110-120`):
-- - las capturas de pago de `payment-receipts` que nadie usó en 24 horas:
--   entran a la cola solo cuando la función ya corre (`receipts_pending` →
--   `receipts_enqueue_orphans`, 20261027490000:117 y :148);
-- - los XML y RIDE de facturas del ambiente de pruebas que ya no existen
--   (`invoice_orphan_files`, 20261027530000:20), con el nombre, la
--   identificación, el correo y la dirección del comprador.
-- Si no había nada más que borrar, esos archivos esperaban para siempre,
-- aunque la tarea «Archivos vencidos» de Configuración → Automatizaciones
-- promete borrar «las capturas de pago que nadie usó en 24 horas»
-- (`automation_catalog`, 20261029240000:643). Es la gemela de F-124.
--
-- Qué cambia: `jobs_dispatch` v12 = la v11 con un solo cambio, en la rama
-- `receipt-cleanup`: antes de decidir, encola las capturas sin usar con la
-- regla que ya existe (`receipts_enqueue_orphans`, la misma que llama
-- `receipts_pending`: una sola regla, C2) y suma `invoice_orphan_files(1)`
-- a lo que despierta la limpieza. Lo demás (las otras ramas, el envío y el
-- aviso de F-336 cuando falta el despertador) queda igual. Sin la clave del
-- despertador en Vault (`jobs_post` devuelve false, 20261016010000:465),
-- ahora la tarea también avisa cuando lo pendiente son esas capturas o esos
-- archivos, y las capturas esperan en la cola con su motivo `sin_usar`.
--
-- Idempotente (create or replace, revoke y comment) y no destructiva: no
-- cambia datos; encolar es lo mismo que ya hacía la limpieza
-- (`on conflict (path) do nothing`). Se revierte volviendo a crear la v11
-- (20261029325000:27) en una migración nueva.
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
  if p_function = 'receipt-cleanup' then
    -- F-367: las capturas que nadie usó en 24 horas entran a la cola aquí
    -- mismo, con la regla de receipts_pending; y los archivos de las facturas
    -- de prueba que ya no existen también despiertan la limpieza. Sin esto
    -- esperaban para siempre si no había nada más que borrar.
    perform public.receipts_enqueue_orphans();
    if not exists (select 1 from public.receipt_cleanup_queue where processed_at is null)
       and jsonb_array_length(public.invoices_expired(1)) = 0
       and jsonb_array_length(public.invoice_orphan_files(1)) = 0
       and jsonb_array_length(public.employee_documents_to_remove(1)) = 0
       and jsonb_array_length(public.compliance_receipts_to_remove(1)) = 0
       and jsonb_array_length(public.asset_documents_to_remove(1)) = 0
       and jsonb_array_length(public.authority_files_to_remove(1)) = 0
       and jsonb_array_length(public.ai_media_to_remove(1)) = 0 then
      return;
    end if;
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
comment on function public.jobs_dispatch(text) is
  'v12 (F-367, 20261030175000): despierta la Edge Function de una tarea de pg_cron solo si tiene trabajo; la limpieza diaria (receipt-cleanup) encola antes las capturas sin usar (receipts_enqueue_orphans) y mira también los archivos de facturas de prueba sin factura (invoice_orphan_files). Sin el despertador en Vault deja el aviso de F-336 (D78). Interna: la llama pg_cron como postgres.';

comment on function public.receipts_enqueue_orphans() is
  'F-174: encola para borrar las capturas de payment-receipts de más de 24 horas que ningún pedido ni pago de reserva usa (motivo sin_usar) y borra las rutas reservadas vencidas; la llaman receipts_pending (la limpieza diaria) y, desde F-367 (20261030175000), jobs_dispatch(''receipt-cleanup'') antes de decidir si la despierta.';
