-- =====================================================================
-- F-161 (B9.3, auditoría final parte 3, SRI): con Facturación apagada en
-- producción, la venta cobrada no se pierde.
--
-- orders_auto_invoice salía sin rastro con el módulo apagado, y el dueño
-- lo apagaba en producción (ambiente 2) sin reautenticarse ni dar motivo
-- (set_module_switch solo pedía la cola vacía): las ventas cobradas
-- quedaban sin factura ni aviso, también después de volver a encenderlo.
--
-- - orders_auto_invoice v3: con el módulo apagado y el emisor de esa
--   sucursal en producción, la venta cobrada queda en «Ventas sin
--   comprobante» (module_disabled), para emitirla a mano. En pruebas o sin
--   emisor, apagado sigue siendo «todavía no se factura».
-- - set_module_switch v3 (con p_reason): apagar Facturación con un emisor en
--   producción pide la reautenticación fuerte y el motivo (S15), y deja
--   sri.billing_switched_off en la bitácora. La firma cambia: se quita la de
--   dos argumentos para que no quede una sobrecarga.
--
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.orders_auto_invoice()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  -- La marca de la semilla de demostración (DEMO_CLIENT_REF_PREFIX de
  -- lib/demo/plan.ts; la misma de demo_set_delivery_locations).
  c_demo_min    constant uuid := 'de300000-d3a0-4000-8000-000000000000';
  c_demo_max    constant uuid := 'de300000-d3a0-4000-8000-ffffffffffff';
  c_error_max   constant int := 40;
  c_message_max constant int := 300;
  v_order       public.orders%rowtype;
  v_result      jsonb;
  v_reactivated boolean;
  v_served      boolean;
begin
  -- Reactivar un pedido cobrado (cancelada → nueva o preparando, con el pago
  -- en pagada) también lo factura: mientras estuvo cancelado no se facturó, o
  -- su venta sin comprobante quedó «cancelada» (revisión de 3.1).
  v_reactivated := tg_op = 'UPDATE' and old.status = 'cancelada' and new.status <> 'cancelada';
  -- R4 (el dueño, 20-oct; LRTI art. 61, docs/investigacion/sri/
  -- devoluciones-y-anticipos.md): una reserva es un servicio en el local y se
  -- factura al prestarlo, una sola vez y por el total, cuando se entrega; el
  -- anticipo no se factura. Si se cancela antes, no queda factura que anular.
  v_served := tg_op = 'UPDATE' and new.order_type = 'reserva'
              and new.status = 'entregado' and old.status is distinct from 'entregado';
  if new.payment_status <> 'pagada'
     or (tg_op = 'UPDATE' and old.payment_status = 'pagada' and not v_reactivated and not v_served) then
    return null;
  end if;
  if new.order_type = 'reserva' and new.status <> 'entregado' then
    return null;
  end if;
  -- La semilla de demostración no se factura. Su marca (client_ref) la
  -- manda el navegador y create_order la acepta de cualquiera (la semilla
  -- crea los pedidos web como invitado), así que sola no basta: también
  -- tiene que registrar el cobro el dueño, y hacerlo como la semilla, al
  -- crear el pedido ya cobrado o en el mismo cambio que le fija su fecha
  -- real (created_at, que solo el dueño cambia; finalPatch de
  -- lib/demo/order-payload.ts). «Cobrar» en el panel nunca cambia la fecha:
  -- un pedido con la marca puesta a mano se factura (revisión de 3.1).
  if new.client_ref between c_demo_min and c_demo_max
     and public.is_admin()
     and (tg_op = 'INSERT' or new.created_at is distinct from old.created_at) then
    return null;
  end if;
  -- El pedido como quedó al final de la transacción (pudo cancelarse,
  -- revertirse o borrarse después del cobro).
  select * into v_order from public.orders where id = new.id;
  if not found or v_order.payment_status <> 'pagada' or v_order.status = 'cancelada'
     or (v_order.order_type = 'reserva' and v_order.status <> 'entregado')
     or exists (select 1 from public.electronic_invoices where order_id = new.id and doc_type = '01') then
    return null;
  end if;

  -- F-161: con Facturación apagada, en producción la venta queda a la vista
  -- para emitirla a mano; en pruebas o sin emisor, apagado es «todavía no se
  -- factura».
  if not public.is_module_enabled('module_facturacion') then
    if not exists (select 1 from public.branches b
                     join public.sri_issuer_settings s on s.legal_entity_id = b.legal_entity_id
                    where b.id = v_order.branch_id and s.environment = 2) then
      return null;
    end if;
    v_result := jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'Facturación estaba apagada al cobrar: emite la factura a mano.');
  else
    begin
      perform set_config('ojo.invoice_auto', '1', true);
      v_result := public.prepare_invoice(new.id);
      perform set_config('ojo.invoice_auto', '', true);
    exception when others then
      perform set_config('ojo.invoice_auto', '', true);
      raise warning 'factura automática del pedido % falló: % / %', new.id, sqlstate, sqlerrm;
      v_result := jsonb_build_object('ok', false, 'error', 'internal_error',
        'message', 'La base no pudo preparar la factura: el detalle quedó en su registro.');
    end;
  end if;

  if coalesce((v_result->>'ok')::boolean, false) then
    -- Envío inmediato (3.1), con esta factura primero. Si pg_net o Vault
    -- fallan, el reloj de respaldo la manda en menos de un minuto: el cobro
    -- sigue.
    begin
      perform public.sri_dispatch_now(public.try_uuid(v_result->>'invoice_id'));
    exception when others then
      raise warning 'envío inmediato de la factura del pedido % falló: % / %', new.id, sqlstate, sqlerrm;
    end;
  elsif coalesce(v_result->>'error', '') <> 'duplicate' then
    -- «Venta cobrada sin comprobante», con el mensaje real de la base. No se
    -- reintenta sola (la fecha de emisión sería otra): se emite a mano.
    begin
      insert into public.uninvoiced_sales as u (order_id, tenant_id, branch_id, error, message)
      values (new.id,
              coalesce((select b.tenant_id from public.branches b where b.id = v_order.branch_id),
                       public.current_tenant_id()),
              v_order.branch_id,
              left(coalesce(nullif(v_result->>'error', ''), 'internal_error'), c_error_max),
              left(coalesce(nullif(btrim(v_result->>'message'), ''), 'No se pudo preparar la factura.'),
                   c_message_max))
      on conflict (order_id) do update
        set error = excluded.error, message = excluded.message, branch_id = excluded.branch_id,
            attempts = u.attempts + 1, last_attempt_at = now(),
            resolved_at = null, resolution = null, resolved_by = null, note = null;
    exception when others then
      raise warning 'venta sin comprobante del pedido %: % / %', new.id, sqlstate, sqlerrm;
    end;
  end if;
  return null;
end $$;

revoke all on function public.orders_auto_invoice() from public, anon, authenticated;

drop function if exists public.set_module_switch(text, boolean);

create or replace function public.set_module_switch(p_key text, p_enabled boolean, p_reason text default null)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_production constant smallint := 2;
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_queued int;
  v_reason text := btrim(coalesce(p_reason, ''));
  v_live   boolean := false;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador enciende o apaga módulos.');
  end if;
  if p_key is null or p_key not in ('module_mapa', 'module_clientes', 'module_envios', 'module_facturacion', 'module_personalizacion', 'module_sucursales', 'module_caja', 'module_rrhh', 'module_declaraciones', 'module_activos', 'module_contabilidad') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Ese módulo no existe.');
  end if;
  if p_enabled is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Indica si el módulo queda encendido o apagado.');
  end if;
  if p_key = 'module_facturacion' and not p_enabled then
    select count(*) into v_queued from public.electronic_invoices
     where tenant_id = public.current_tenant_id() and environment = c_production
       and status in ('pendiente', 'firmada', 'recibida');
    if v_queued > 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', format('Hay comprobantes en cola para el SRI (%s): Facturación se apaga cuando se hayan enviado (el SRI pide enviarlos sin demora).', v_queued));
    end if;
    -- F-161 (S15): con un emisor en producción, apagarla deja de facturar
    -- las ventas: pide la reautenticación fuerte y el motivo.
    v_live := exists (select 1 from public.sri_issuer_settings
                       where tenant_id = public.current_tenant_id() and environment = c_production);
    if v_live then
      if v_reason = '' or not public.recent_strong_auth() then
        return public.reauth_required();
      end if;
      if char_length(v_reason) not between c_reason_min and c_reason_max then
        return jsonb_build_object('ok', false, 'error', 'invalid_input',
          'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
      end if;
    end if;
  end if;
  insert into public.module_switches (key, enabled, updated_by)
  values (p_key, p_enabled, auth.uid())
  on conflict (tenant_id, key) do update
    set enabled = excluded.enabled, updated_by = excluded.updated_by, updated_at = now();
  if v_live then
    perform public.log_audit('sri.billing_switched_off', 'module', p_key, jsonb_build_object('reason', v_reason));
  end if;
  return jsonb_build_object('ok', true, 'key', p_key, 'enabled', p_enabled);
end $$;

revoke all on function public.set_module_switch(text, boolean, text) from public, anon;
grant execute on function public.set_module_switch(text, boolean, text) to authenticated;
