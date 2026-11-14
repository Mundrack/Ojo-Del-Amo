-- =====================================================================
-- Una devolución pedida que nadie decide vence sola a las 72 horas (B9.1 del
-- plan de cierre, F-35; respuesta del dueño a Q-B9.4).
--
-- Desde P4b, una solicitud «pendiente» pausa su pedido (orders_refund_hold):
-- quien la pidió la retira y un gerente la rechaza, pero si nadie hacía nada
-- el pedido cobrado quedaba pausado para siempre.
--
-- 1) refund_requests_expire(): las pendientes de más de 72 horas pasan a
--    «vencida» (el estado ya existía: lo usa cash_close), con su fecha y una
--    nota; el pedido se libera (y el panel se entera por realtime) y queda en
--    la bitácora (orders.refund_expired, sin persona: lo hizo la tarea). Hasta
--    200 por corrida, con skip locked: no espera a quien está decidiendo.
-- 2) La tarea refund-expiry cada 15 minutos (se pausa en Configuración →
--    Automatizaciones, como unpaid-expiry).
-- 3) automation_catalog v6 con su fila (el texto es el de messages/es.json).
--
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.refund_requests_expire()
returns integer
language plpgsql security definer
set search_path = public
as $$
declare
  -- Q-B9.4: lo que espera una solicitud antes de vencer.
  c_ttl   constant interval := interval '72 hours';
  c_batch constant integer := 200;
  v_req   record;
  v_count integer := 0;
begin
  for v_req in
    select id, order_id, kind, requested_by
      from public.refund_requests
     where status = 'pendiente' and requested_at < now() - c_ttl
     order by requested_at
     limit c_batch
       for update skip locked
  loop
    update public.refund_requests
       set status = 'vencida', decided_at = now(),
           decision_note = 'Venció sin decisión en 72 horas: si todavía hace falta, pídela de nuevo.'
     where id = v_req.id;
    -- Como decide_refund al rechazar: el pedido se toca para que el panel lo
    -- vea libre (realtime).
    update public.orders set status = status where id = v_req.order_id;
    perform public.log_audit('orders.refund_expired', 'order', v_req.order_id::text,
      jsonb_build_object('request_id', v_req.id, 'kind', v_req.kind, 'requested_by', v_req.requested_by));
    v_count := v_count + 1;
  end loop;
  return v_count;
end $$;
revoke all on function public.refund_requests_expire() from public, anon, authenticated;
comment on function public.refund_requests_expire() is
  'B9.1 (F-35, Q-B9.4): las devoluciones pendientes de más de 72 horas pasan a vencida y su pedido se libera; la corre la tarea refund-expiry cada 15 minutos.';

-- La tarea cada 15 minutos. Si ya existe, solo se ajusta el horario y se
-- conserva si está activa (docs/08: la migración no pisa lo que eligió el
-- dueño).
do $$
declare v_job bigint;
begin
  select jobid into v_job from cron.job where jobname = 'refund-expiry' and username = current_user;
  if v_job is null then
    perform cron.schedule('refund-expiry', '*/15 * * * *', $c$select public.refund_requests_expire()$c$);
  else
    perform cron.alter_job(job_id := v_job, schedule := '*/15 * * * *');
  end if;
end $$;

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
  '2.5: las tareas de pg_cron que ve el dueño en Configuración → Automatizaciones: qué hacen, tipo, si se pausan (las legales no) y qué forma de horario admiten. 3.1: sri-dispatch queda de respaldo cada minuto. B7.1: translation-dispatch cada 5 minutos. B8.8: la limpieza diaria también borra las imágenes con IA. B9.1: refund-expiry cada 15 minutos.';
revoke all on function public.automation_catalog() from public, anon, authenticated;
