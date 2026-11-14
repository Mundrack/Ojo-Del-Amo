-- =====================================================================
-- La limpieza diaria se despierta por todo lo que borra (B8.8 del plan de
-- cierre y F-124).
--
-- jobs_dispatch('receipt-cleanup') solo despertaba a la Edge Function si
-- había comprobantes, facturas vencidas, documentos del personal o
-- comprobantes de obligaciones por borrar. No miraba los documentos de los
-- activos (G15b) ni los oficios de autoridad (G06), que la función sí borra:
-- sin nada de lo otro, esos archivos esperaban para siempre (en la base local
-- había 4 oficios esperando). Tampoco miraría las imágenes con IA (B8.6).
--
-- jobs_dispatch v9 mira también asset_documents_to_remove,
-- authority_files_to_remove y ai_media_to_remove. Lo demás, igual.
-- automation_catalog v5: la descripción de la limpieza diaria nombra las
-- imágenes con IA (la de messages/es.json es la misma).
--
-- Idempotente y no destructiva.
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
begin
  if p_function not in ('sri-invoices', 'receipt-cleanup', 'compliance-reminders', 'ai-weekly', 'sources-collect',
                        'translate') then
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
  perform public.jobs_post(p_function, jsonb_build_object('action', 'process_queue'));
end $$;

revoke all on function public.jobs_dispatch(text) from public, anon, authenticated;

create or replace function public.automation_catalog()
returns table (
  jobname       text,
  title         text,
  description   text,
  category      text,
  pausable      boolean,
  schedule_kind text,
  sort_order    int
)
language sql
immutable
set search_path = public
as $$
  values
    ('sri-dispatch', 'Envío de facturas al SRI (respaldo)',
     'Cada cobro ya envía su factura al SRI en el acto. Esta tarea es el respaldo: cada minuto manda las que quedaron en cola y reintenta las que fallaron, como máximo cada 15 minutos. El SRI pide enviarlas sin demora: no se pausa ni cambia de horario.',
     'legal', false, 'fixed', 10),
    ('retention-monthly', 'Conservación de datos personales',
     'Retira los datos de contacto y de facturación que cumplieron su plazo (Configuración → Datos) y cancela los pedidos abandonados. La exige la LOPDP.',
     'legal', false, 'monthly', 20),
    ('delivery-coords-daily', 'Ubicaciones de entrega vencidas',
     'Borra las coordenadas de los domicilios que pasaron el plazo de contacto.',
     'legal', false, 'daily', 30),
    ('loyalty-unlink-daily', 'Plazo de clientes frecuentes',
     'Desvincula del programa de clientes frecuentes los pedidos de más de 24 meses.',
     'legal', false, 'daily', 40),
    ('delivery-drivers-daily', 'Motorizados dados de baja',
     'Borra los datos de los motorizados desactivados que cumplieron su plazo.',
     'legal', false, 'daily', 50),
    ('receipt-cleanup-daily', 'Archivos vencidos',
     'Borra del almacenamiento los comprobantes, los documentos del personal, las facturas y las imágenes con IA que cumplieron su plazo de conservación.',
     'legal', false, 'daily', 60),
    ('audit-log-monthly', 'Plazo de la bitácora',
     'Borra las filas de la bitácora de más de 5 años.',
     'legal', false, 'monthly', 70),
    ('legal-watch-purge-monthly', 'Copias del vigilante normativo',
     'Borra las copias de fuentes oficiales de más de 400 días que no respaldan ninguna detección.',
     'legal', false, 'monthly', 80),
    ('unpaid-expiry', 'Pedidos sin pagar vencidos',
     'Cada 15 minutos cancela los pedidos nuevos que nadie pagó en el plazo de Configuración → Datos (las reservas cuentan desde su fecha), con el motivo «No llegó el pago», y devuelve su stock.',
     'negocio', true, 'fixed', 100),
    ('accounting-daily', 'Asientos contables automáticos',
     'Pasa al libro diario lo del día anterior: ventas, caja, compras, gastos y nómina. Sin la contabilidad encendida no hace nada.',
     'negocio', true, 'daily', 110),
    ('compliance-daily', 'Calendario de obligaciones',
     'Pone al día las fechas de declaraciones y pagos (SRI e IESS) y manda los recordatorios por correo.',
     'negocio', true, 'daily', 120),
    ('legal-watch-checks-daily', 'Valores legales por vencer',
     'Revisa qué valores legales de la nómina se acaban pronto o no llegaron, y deja el aviso.',
     'negocio', true, 'daily', 130),
    ('translation-dispatch', 'Traducción de la carta con IA',
     'Cada 5 minutos traduce con la IA lo que cambió en la carta (platos, opciones, ingredientes y categorías), dentro de su tope del mes. Con la traducción en el navegador, la de fábrica, no hace nada.',
     'negocio', true, 'fixed', 140),
    ('zone-stats-daily', 'Ventas por sector',
     'Recalcula las ventas por sector del mapa de Marketing.',
     'marketing', true, 'daily', 210),
    ('sources-weekly', 'Fuentes oficiales (YouTube e Instagram)',
     'Recoge las publicaciones de las cuentas que sigues en YouTube e Instagram; conviene que corra antes del lote de la IA. Sin claves no hace nada.',
     'marketing', true, 'weekly', 220),
    ('ai-weekly', 'Lote semanal de la IA',
     'Prepara las propuestas de contenido de la semana, dentro del tope de gasto. Si la semana ya está lista, no hace nada.',
     'marketing', true, 'weekly', 230)
$$;

comment on function public.automation_catalog() is
  '2.5: las tareas de pg_cron que ve el dueño en Configuración → Automatizaciones: qué hacen, tipo, si se pausan (las legales no) y qué forma de horario admiten. 3.1: sri-dispatch queda de respaldo cada minuto. B7.1: translation-dispatch cada 5 minutos. B8.8: la limpieza diaria también borra las imágenes con IA.';
revoke all on function public.automation_catalog() from public, anon, authenticated;
