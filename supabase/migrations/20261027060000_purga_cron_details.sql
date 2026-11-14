-- =====================================================================
-- El historial de pg_cron no crece sin fin (B9.1 del plan de cierre).
--
-- cron.job_run_details guarda una fila por corrida: con sri-dispatch cada
-- minuto, la traducción cada 5 y los vencimientos cada 15, suma ~525 000
-- filas al año, y Supabase no lo purga solo.
--
-- 1) purge_cron_history(): borra las corridas de más de 30 días, salvo la
--    última de cada tarea (Configuración → Automatizaciones la muestra como
--    «última corrida»; una tarea mensual quedaría sin ella).
-- 2) La tarea cron-history-weekly, los domingos a las 09:40 UTC (04:40 en
--    Quito), y automation_catalog v7 con su fila (el texto es el de
--    messages/es.json).
--
-- Idempotente y no destructiva con lo que se ve: solo borra historial viejo.
-- =====================================================================

create or replace function public.purge_cron_history()
returns integer
language plpgsql
set search_path = public
as $$
declare
  c_keep  constant interval := interval '30 days';
  v_count integer;
begin
  with latest as (
    select jobid, max(runid) as runid from cron.job_run_details group by jobid
  )
  delete from cron.job_run_details d
   where coalesce(d.end_time, d.start_time) < now() - c_keep
     and not exists (select 1 from latest l where l.runid = d.runid);
  get diagnostics v_count = row_count;
  return v_count;
end $$;
revoke all on function public.purge_cron_history() from public, anon, authenticated;
comment on function public.purge_cron_history() is
  'B9.1: borra de cron.job_run_details las corridas de más de 30 días, salvo la última de cada tarea; la corre la tarea cron-history-weekly.';

-- Los domingos a las 09:40 UTC. Si ya existe, se conserva el horario que
-- eligió el dueño (docs/08: la migración no pisa lo que eligió).
do $$
begin
  if not exists (select 1 from cron.job where jobname = 'cron-history-weekly' and username = current_user) then
    perform cron.schedule('cron-history-weekly', '40 9 * * 0', $c$select public.purge_cron_history()$c$);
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
  '2.5: las tareas de pg_cron que ve el dueño en Configuración → Automatizaciones: qué hacen, tipo, si se pausan (las legales no) y qué forma de horario admiten. 3.1: sri-dispatch queda de respaldo cada minuto. B7.1: translation-dispatch cada 5 minutos. B8.8: la limpieza diaria también borra las imágenes con IA. B9.1: refund-expiry cada 15 minutos y cron-history-weekly (el historial de las tareas).';
revoke all on function public.automation_catalog() from public, anon, authenticated;
