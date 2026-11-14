-- =====================================================================
-- F-174 · Las capturas de pago se suben a un lugar reservado, con tope
--
-- La policy receipts_insert_anyone dejaba a cualquiera (también anon) subir
-- archivos de hasta 5 MB al bucket payment-receipts sin límite, y nada
-- borraba los que nunca se ligaron a un pedido (R11; B9.3, partes 5 y 4).
-- Un contador dentro de la policy no sirve: Storage prueba el permiso en una
-- transacción que se deshace y escribe el archivo después como superusuario,
-- así que lo que la policy anota se pierde.
--
-- - reserve_receipt_upload(tipo) (anon y authenticated) da la ruta (el día de
--   Quito y un uuid) y la reserva 15 minutos en receipt_upload_slots. El
--   público tiene un tope por conexión (10 por hora) y entre todos (120 por
--   hora); el personal, uno por persona (120 por hora).
-- - La policy pide que la ruta esté reservada y vigente (receipt_slot_ok).
-- - receipts_pending v2 (la limpieza diaria, receipt-cleanup) encola antes
--   las capturas de más de 24 horas que ningún pedido ni pago de reserva usa
--   (receipts_enqueue_orphans) y borra las reservas de ruta vencidas.
--
-- Idempotente y no destructiva.
-- =====================================================================

-- 1) Las rutas reservadas. Solo las tocan funciones DEFINER (como rate_limits).
create table if not exists public.receipt_upload_slots (
  path       text primary key,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  constraint receipt_upload_slots_path_chk
    check (path ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}/[0-9a-f]{32}\.(jpg|png|webp|pdf)$')
);
alter table public.receipt_upload_slots enable row level security;
revoke all on public.receipt_upload_slots from public, anon, authenticated;
create index if not exists receipt_upload_slots_expires_idx on public.receipt_upload_slots (expires_at);
comment on table public.receipt_upload_slots is
  'F-174: las rutas del bucket payment-receipts que reserve_receipt_upload dio para subir una captura (15 minutos). Sin policies: solo la tocan funciones DEFINER.';

-- 2) Reservar la ruta de una captura.
create or replace function public.reserve_receipt_upload(p_mime text)
returns jsonb
language plpgsql volatile security definer
set search_path = public
as $$
declare
  c_slot_minutes constant int := 15;
  c_window       constant int := 3600;
  c_per_ip       constant int := 10;
  c_all          constant int := 120;
  c_per_staff    constant int := 120;
  v_ext   text;
  v_path  text;
  v_staff boolean;
begin
  v_ext := case p_mime
             when 'image/jpeg' then 'jpg'
             when 'image/png' then 'png'
             when 'image/webp' then 'webp'
             when 'application/pdf' then 'pdf'
           end;
  if v_ext is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Sube la captura en JPG, PNG, WEBP o PDF.');
  end if;
  v_staff := auth.uid() is not null
             and exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal'));
  if v_staff then
    if public.rate_limit_hit('receipt_upload_staff', auth.uid()::text, c_per_staff, c_window) then
      return jsonb_build_object('ok', false, 'error', 'rate_limited',
        'message', 'Demasiadas capturas seguidas: espera unos minutos y vuelve a intentar.');
    end if;
  else
    if public.rate_limit_hit('receipt_upload_ip', public.client_ip(), c_per_ip, c_window) then
      return jsonb_build_object('ok', false, 'error', 'rate_limited',
        'message', 'Demasiadas capturas seguidas desde esta conexión: espera unos minutos y vuelve a intentar.');
    end if;
    if public.rate_limit_hit('receipt_upload_all', 'all', c_all, c_window) then
      return jsonb_build_object('ok', false, 'error', 'rate_limited',
        'message', 'Ahora no se pueden subir más capturas: espera unos minutos y vuelve a intentar.');
    end if;
  end if;
  v_path := to_char(now() at time zone 'America/Guayaquil', 'YYYY-MM-DD') || '/'
            || replace(gen_random_uuid()::text, '-', '') || '.' || v_ext;
  insert into public.receipt_upload_slots (path, expires_at)
  values (v_path, now() + make_interval(mins => c_slot_minutes));
  return jsonb_build_object('ok', true, 'path', v_path);
end $$;
revoke all on function public.reserve_receipt_upload(text) from public;
grant execute on function public.reserve_receipt_upload(text) to anon, authenticated;
comment on function public.reserve_receipt_upload(text) is
  'F-174: la ruta para subir una captura de pago (el día de Quito y un uuid), reservada 15 minutos; el público con tope por conexión (10 por hora) y entre todos (120), el personal por persona (120). La policy del bucket solo acepta rutas reservadas.';

-- 3) ¿Esa ruta está reservada y vigente? (la usa la policy del bucket)
create or replace function public.receipt_slot_ok(p_name text)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select p_name is not null
     and exists (select 1 from public.receipt_upload_slots s
                  where s.path = p_name and s.expires_at > now());
$$;
revoke all on function public.receipt_slot_ok(text) from public;
grant execute on function public.receipt_slot_ok(text) to anon, authenticated;
comment on function public.receipt_slot_ok(text) is
  'F-174: true si la ruta la dio reserve_receipt_upload y no venció; la usa la policy receipts_insert_anyone.';

drop policy if exists receipts_insert_anyone on storage.objects;
create policy receipts_insert_anyone on storage.objects
  for insert to anon, authenticated
  with check (
    bucket_id = 'payment-receipts'
    and name ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}/[0-9a-f-]{8,40}\.(jpg|jpeg|png|webp|pdf)$'
    -- F-174: solo una ruta reservada (con su tope) y vigente.
    and public.receipt_slot_ok(name)
  );

-- 4) Las capturas que nadie usó, a la cola de la limpieza diaria.
create or replace function public.receipts_enqueue_orphans()
returns integer
language plpgsql volatile security definer
set search_path = public
as $$
declare
  c_orphan_after constant interval := interval '24 hours';
  c_max          constant int := 500;
  v_prefix text := public.app_storage_host() || '/storage/v1/object/public/payment-receipts/';
  v_n      integer;
begin
  insert into public.receipt_cleanup_queue (path, reason)
  select o.name, 'sin_usar'
    from storage.objects o
   where o.bucket_id = 'payment-receipts'
     and o.created_at < now() - c_orphan_after
     and char_length(o.name) <= 200
     and not exists (select 1 from public.orders where payment_receipt_url = v_prefix || o.name)
     and not exists (select 1 from public.reservation_payments where receipt_url = v_prefix || o.name)
     and not exists (select 1 from public.receipt_cleanup_queue q where q.path = o.name)
   order by o.created_at
   limit c_max
  on conflict (path) do nothing;
  get diagnostics v_n = row_count;
  delete from public.receipt_upload_slots where expires_at < now() - interval '1 day';
  return v_n;
end $$;
revoke all on function public.receipts_enqueue_orphans() from public, anon, authenticated;
comment on function public.receipts_enqueue_orphans() is
  'F-174: encola para borrar las capturas de payment-receipts de más de 24 horas que ningún pedido ni pago de reserva usa (motivo sin_usar) y borra las rutas reservadas vencidas; la llama receipts_pending (la limpieza diaria).';

create or replace function public.receipts_pending(p_limit int)
returns jsonb
language plpgsql volatile security definer
set search_path = public
as $$
begin
  -- F-174: antes, las capturas que nadie usó en 24 horas.
  perform public.receipts_enqueue_orphans();
  return (
    select coalesce(jsonb_agg(jsonb_build_object('id', id, 'path', path) order by requested_at), '[]'::jsonb)
      from (select id, path, requested_at from public.receipt_cleanup_queue
             where processed_at is null order by requested_at
             limit greatest(least(coalesce(p_limit, 50), 200), 1)) q);
end $$;
revoke all on function public.receipts_pending(int) from public, anon, authenticated;
grant execute on function public.receipts_pending(int) to service_role;

-- 5) La tarea diaria lo dice (el español de Automatizaciones es el de la base).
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
     'Borra del almacenamiento los comprobantes, los documentos del personal, las facturas y las imágenes con IA que cumplieron su plazo de conservación, y las capturas de pago que nadie usó en 24 horas.',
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
  '2.5: las tareas de pg_cron que ve el dueño en Configuración → Automatizaciones: qué hacen, tipo, si se pausan (las legales no) y qué forma de horario admiten. 3.1: sri-dispatch queda de respaldo cada minuto. B7.1: translation-dispatch cada 5 minutos. B8.8: la limpieza diaria también borra las imágenes con IA. B9.1: refund-expiry cada 15 minutos y cron-history-weekly (el historial de las tareas). F-140: payphone-reverse cada 5 minutos (no se pausa). F-174: la limpieza diaria también borra las capturas de pago sin usar.';
