-- =====================================================================
-- F-181 · Un cliente frecuente que se retira o que no vuelve se borra
--
-- loyalty_members no tenía cómo borrarse (B9.3, parte 4; latente: el
-- módulo de clientes está apagado): al retirar el consentimiento quedaban
-- el nombre, la huella de la cédula y sus 3 últimos dígitos, y ninguna
-- tarea los borraba después; tampoco estaba en el mapa de conservación.
-- - withdraw_member_consent v2: al retirar «cliente_frecuente», el nombre
--   pasa a «Cliente retirado» y la cédula a una huella al azar y «000»;
--   queda la prueba del consentimiento (customer_consents, con su retiro).
-- - unlink_old_loyalty v2: quien no tuvo pedidos en la ventana del programa
--   (loyalty_window_months, 24) sale del programa y sus datos se borran
--   igual («Cliente sin actividad»).
-- - Lo retirado antes de esta migración, también.
--
-- Idempotente.
-- =====================================================================

create or replace function public.withdraw_member_consent(p_member_id uuid, p_purpose text)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_withdrawn constant text := 'Cliente retirado';
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador retira consentimientos del local.');
  end if;
  if p_member_id is null or p_purpose is null
     or p_purpose not in ('cliente_frecuente', 'contacto_promociones') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Finalidad no válida.');
  end if;
  if not exists (select 1 from public.loyalty_members
                 where id = p_member_id and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese cliente frecuente no existe.');
  end if;
  perform set_config('app.consent_withdraw', 'on', true);
  update public.customer_consents set withdrawn_at = now()
   where member_id = p_member_id and purpose = p_purpose and withdrawn_at is null;
  perform set_config('app.consent_withdraw', 'off', true);
  if p_purpose = 'cliente_frecuente' then
    -- Retirar el programa desvincula al momento: deja de aparecer.
    -- F-181: y su nombre y su cédula se borran; queda la prueba del consentimiento.
    update public.loyalty_members
       set withdrawn_at = coalesce(withdrawn_at, now()), name = c_withdrawn,
           cedula_hmac = encode(extensions.gen_random_bytes(32), 'hex'), cedula_last3 = '000'
     where id = p_member_id;
    update public.orders set loyalty_member_id = null where loyalty_member_id = p_member_id;
  end if;
  return jsonb_build_object('ok', true, 'purpose', p_purpose);
end $$;

create or replace function public.unlink_old_loyalty()
returns integer
language plpgsql security definer
set search_path = public
as $$
declare
  c_inactive  constant text := 'Cliente sin actividad';
  c_withdrawn constant text := 'Cliente retirado';
  v_months int;
  v_n      int;
begin
  select public.try_int(value #>> '{}') into v_months
  from public.app_settings where key = 'loyalty_window_months';
  v_months := coalesce(v_months, 24);
  update public.orders set loyalty_member_id = null
   where loyalty_member_id is not null
     and created_at < now() - make_interval(months => v_months);
  get diagnostics v_n = row_count;
  -- F-181: quien no tuvo pedidos en la ventana sale del programa y su nombre
  -- y su cédula se borran (queda la prueba del consentimiento).
  update public.loyalty_members m
     set withdrawn_at = coalesce(m.withdrawn_at, now()), name = c_inactive,
         cedula_hmac = encode(extensions.gen_random_bytes(32), 'hex'), cedula_last3 = '000'
   where m.name not in (c_inactive, c_withdrawn)
     and m.created_at < now() - make_interval(months => v_months)
     and not exists (select 1 from public.orders o where o.loyalty_member_id = m.id);
  return v_n;
end $$;

revoke all on function public.withdraw_member_consent(uuid, text) from public, anon;
grant execute on function public.withdraw_member_consent(uuid, text) to authenticated;
revoke all on function public.unlink_old_loyalty() from public, anon, authenticated;

-- Lo retirado antes de esta migración, sin sus datos.
update public.loyalty_members
   set name = 'Cliente retirado', cedula_hmac = encode(extensions.gen_random_bytes(32), 'hex'),
       cedula_last3 = '000'
 where withdrawn_at is not null and name not in ('Cliente retirado', 'Cliente sin actividad');

-- La tarea diaria lo dice (el español de Automatizaciones es el de la base).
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
     'Desvincula del programa de clientes frecuentes los pedidos de más de 24 meses y borra el nombre y la cédula de quien no pidió en ese tiempo.',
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
  '2.5: las tareas de pg_cron que ve el dueño en Configuración → Automatizaciones: qué hacen, tipo, si se pausan (las legales no) y qué forma de horario admiten. 3.1: sri-dispatch queda de respaldo cada minuto. B7.1: translation-dispatch cada 5 minutos. B8.8: la limpieza diaria también borra las imágenes con IA. B9.1: refund-expiry cada 15 minutos y cron-history-weekly (el historial de las tareas). F-140: payphone-reverse cada 5 minutos (no se pausa). F-174: la limpieza diaria también borra las capturas de pago sin usar. F-181: el plazo de clientes frecuentes también borra a quien no volvió.';
