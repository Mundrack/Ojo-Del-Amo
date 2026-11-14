-- =====================================================================
-- F-140 (B9.3 parte 2): la anulación en PayPhone ya no depende del
-- navegador de quien autoriza.
--
-- Al autorizar la devolución de un pedido pagado con tarjeta en línea, el
-- panel le pide a la Edge Function `payphone` que anule el cobro (el total,
-- el mismo día). Si esa pestaña se cerraba o la llamada fallaba, la base
-- quedaba «reembolsada» y PayPhone «aprobado», sin cola ni aviso. Desde aquí:
--   · al autorizarse una devolución completa (cancelar, anular o revertir)
--     de un cobro en línea del mismo día, la base anota la anulación debida
--     (online_payments.reverse_due_at; disparador en refund_requests);
--   · la tarea `payphone-reverse` (cada 5 minutos, no se pausa: es el dinero
--     del cliente) despierta a la Edge Function, que la reintenta con
--     `online_payments_reverse_due` hasta las 23:59 de Ecuador;
--   · online_payment_voided v2 la da por hecha o anota el intento fallido;
--   · la tarjeta del pedido dice «Anulación en PayPhone pendiente» o, si ya
--     no se puede (otro día o 12 intentos), que se devuelva por transferencia
--     (`order_online_reverse`, solo para el personal).
-- PayPhone sigue apagado: nada de esto corre hasta encenderlo (B11).
-- Idempotente y no destructiva.
-- =====================================================================

alter table public.online_payments add column if not exists reverse_due_at timestamptz;
alter table public.online_payments add column if not exists reverse_attempts int not null default 0;
alter table public.online_payments add column if not exists reverse_error text;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'online_payments_reverse_error_len') then
    alter table public.online_payments add constraint online_payments_reverse_error_len
      check (reverse_error is null or char_length(reverse_error) <= 300);
  end if;
end $$;
comment on column public.online_payments.reverse_due_at is
  'F-140: cuándo se autorizó la devolución que obliga a anular este cobro en PayPhone (null si no hay que anular o ya se anuló).';
comment on column public.online_payments.reverse_attempts is
  'F-140: cuántas veces la tarea payphone-reverse intentó anularlo sin éxito.';

-- Los intentos que hace la tarea antes de dejarlo para una devolución a mano.
create or replace function public.online_reverse_max_attempts()
returns int
language sql immutable
set search_path = public
as $$ select 12 $$;
revoke all on function public.online_reverse_max_attempts() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- Al autorizarse una devolución completa, la anulación queda debida.
-- ---------------------------------------------------------------------
create or replace function public.refund_requests_online_reverse()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  c_cents constant int := 100;
begin
  if new.status = 'autorizada' and old.status is distinct from 'autorizada'
     and new.kind in ('cancel', 'void', 'revert') then
    -- PayPhone anula solo el cobro completo y el mismo día (online_payment_reverse_info).
    update public.online_payments op
       set reverse_due_at = now()
     where op.order_id = new.order_id and op.status = 'aprobado' and op.reverse_due_at is null
       and op.amount_cents = round(new.amount * c_cents)::int
       and (op.confirmed_at at time zone 'America/Guayaquil')::date
           = (now() at time zone 'America/Guayaquil')::date;
  end if;
  return new;
end $$;
revoke all on function public.refund_requests_online_reverse() from public, anon, authenticated;
drop trigger if exists trg_refund_requests_online_reverse on public.refund_requests;
create trigger trg_refund_requests_online_reverse
  after update of status on public.refund_requests
  for each row execute function public.refund_requests_online_reverse();

-- ---------------------------------------------------------------------
-- Las anulaciones que todavía se pueden hacer hoy (para la Edge Function).
-- ---------------------------------------------------------------------
create or replace function public.online_payments_reverse_due(p_limit int)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object('client_tx_id', d.client_tx_id,
                                               'provider_tx_id', d.provider_tx_id)), '[]'::jsonb)
    from (
      select op.client_tx_id, op.provider_tx_id
        from public.online_payments op
       where op.status = 'aprobado' and op.reverse_due_at is not null
         and op.provider_tx_id is not null
         and op.reverse_attempts < public.online_reverse_max_attempts()
         and (op.confirmed_at at time zone 'America/Guayaquil')::date
             = (now() at time zone 'America/Guayaquil')::date
       order by op.reverse_due_at
       limit greatest(1, least(coalesce(p_limit, 20), 50))
    ) d;
$$;
revoke all on function public.online_payments_reverse_due(int) from public, anon, authenticated;
grant execute on function public.online_payments_reverse_due(int) to service_role;
comment on function public.online_payments_reverse_due(int) is
  'F-140: los cobros en línea que hay que anular en PayPhone y todavía se pueden (el mismo día, menos de 12 intentos), para la Edge Function payphone. Solo service_role.';

-- ---------------------------------------------------------------------
-- Lo que dice la tarjeta del pedido (solo el personal).
-- ---------------------------------------------------------------------
create or replace function public.order_online_reverse(o public.orders)
returns text
language sql stable security definer
set search_path = public
as $$
  select case
           when op.reverse_attempts >= public.online_reverse_max_attempts()
                or (op.confirmed_at at time zone 'America/Guayaquil')::date
                   <> (now() at time zone 'America/Guayaquil')::date then 'failed'
           else 'pending' end
    from public.online_payments op
   where op.order_id = o.id and op.status = 'aprobado' and op.reverse_due_at is not null
     and exists (select 1 from public.profiles me where me.id = auth.uid() and me.role in ('admin', 'personal'))
   order by op.confirmed_at desc
   limit 1;
$$;
revoke all on function public.order_online_reverse(public.orders) from public, anon;
grant execute on function public.order_online_reverse(public.orders) to authenticated;
comment on function public.order_online_reverse(public.orders) is
  'F-140: si la anulación en PayPhone de un cobro devuelto está pendiente (pending) o ya no se puede hacer sola (failed: otro día o 12 intentos; se devuelve por transferencia), como columna calculada para la tarjeta; solo al personal.';

-- ---------------------------------------------------------------------
-- online_payment_voided v2: el intento fallido queda contado.
-- ---------------------------------------------------------------------
create or replace function public.online_payment_voided(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_tx text := left(btrim(coalesce(p->>'client_tx_id', '')), 50);
  v_ok boolean := coalesce(p->>'ok', 'false') = 'true';
  v_id uuid;
begin
  update public.online_payments
     set status = case when v_ok then 'anulado' else status end,
         voided_at = case when v_ok then now() else voided_at end,
         reverse_due_at = case when v_ok then null else reverse_due_at end,
         reverse_attempts = case when v_ok or reverse_due_at is null then reverse_attempts
                                 else reverse_attempts + 1 end,
         reverse_error = case when v_ok then null
                              else left(coalesce(p->>'message', 'sin respuesta'), 300) end,
         message = left(case when v_ok then 'Anulado en PayPhone.'
                             else 'No se pudo anular en PayPhone: ' || coalesce(p->>'message', 'sin respuesta') end, 300)
   where client_tx_id = v_tx and status in ('aprobado', 'error')
  returning id into v_id;
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'No encontramos ese pago.');
  end if;
  return jsonb_build_object('ok', true, 'voided', v_ok);
end $$;
revoke all on function public.online_payment_voided(jsonb) from public, anon, authenticated;
grant execute on function public.online_payment_voided(jsonb) to service_role;

-- ---------------------------------------------------------------------
-- El despertador: payphone, solo con una anulación pendiente de hoy.
-- ---------------------------------------------------------------------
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
  if p_function = 'payphone' then
    if jsonb_array_length(public.online_payments_reverse_due(1)) = 0 then
      return;
    end if;
    perform public.jobs_post('payphone', jsonb_build_object('action', 'reverse_pending'));
    return;
  end if;
  perform public.jobs_post(p_function, jsonb_build_object('action', 'process_queue'));
end $$;

revoke all on function public.jobs_dispatch(text) from public, anon, authenticated;

-- La tarea (idempotente: si ya existe, se deja como está).
do $$
declare v_job bigint;
begin
  select jobid into v_job from cron.job where jobname = 'payphone-reverse' and username = current_user;
  if v_job is null then
    perform cron.schedule('payphone-reverse', '*/5 * * * *', $c$select public.jobs_dispatch('payphone')$c$);
  end if;
end $$;

-- ---------------------------------------------------------------------
-- Configuración → Automatizaciones: la tarea nueva (el texto es el de messages/es.json).
-- ---------------------------------------------------------------------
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
    ('payphone-reverse', 'Anulaciones en PayPhone',
     'Cada 5 minutos anula en PayPhone los cobros con tarjeta en línea cuya devolución se autorizó y que la pantalla de quien autorizó no alcanzó a anular. PayPhone solo anula el mismo día: después, la devolución va por transferencia. Es el dinero del cliente: no se pausa. Con PayPhone apagado no hace nada.',
     'legal', false, 'fixed', 15),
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
    ('refund-expiry', 'Devoluciones sin decidir',
     'Cada 15 minutos vence las devoluciones pedidas que nadie autorizó ni rechazó en 72 horas y libera su pedido; si todavía hace falta, se pide de nuevo.',
     'negocio', true, 'fixed', 105),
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
    ('cron-history-weekly', 'Historial de las tareas',
     'Cada semana borra el registro de las corridas de las tareas programadas de más de 30 días; deja la última de cada tarea, la que se ve aquí.',
     'negocio', true, 'weekly', 150),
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
  '2.5: las tareas de pg_cron que ve el dueño en Configuración → Automatizaciones: qué hacen, tipo, si se pausan (las legales no) y qué forma de horario admiten. 3.1: sri-dispatch queda de respaldo cada minuto. B7.1: translation-dispatch cada 5 minutos. B8.8: la limpieza diaria también borra las imágenes con IA. B9.1: refund-expiry cada 15 minutos y cron-history-weekly (el historial de las tareas). F-140: payphone-reverse cada 5 minutos (no se pausa).';
revoke all on function public.automation_catalog() from public, anon, authenticated;
