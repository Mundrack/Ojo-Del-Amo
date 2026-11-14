-- =====================================================================
-- H26 · SRI-2: XML, firma y envío al ambiente de pruebas (docs/21 H26,
-- docs/22 §3 y §5.2)
--
-- La Edge Function `sri-invoices` arma el XML 1.1.0, lo firma con la firma
-- de Vault, lo envía a recepción y consulta la autorización. Aquí queda lo
-- que decide la base:
--   · quién puede pedir un envío (sri_send_authorize, con el JWT);
--   · los datos para el XML y el resultado de cada intento, solo para
--     service_role (invoice_for_signing, record_invoice_result);
--   · la cola: espera creciente entre intentos y un job de pg_cron que
--     despierta a la función con pg_net (sri_dispatch);
--   · la factura automática cuando un pedido con datos de factura queda
--     cobrado (orders_auto_invoice, al final de la transacción).
-- Solo ambiente 1 (pruebas): producción sigue bloqueada hasta H27.
-- Idempotente y no destructiva.
-- =====================================================================

create extension if not exists pg_net;

-- ---------------------------------------------------------------------
-- 1) Bucket privado de los comprobantes: XML firmado y autorizado (y el
--    RIDE de H27). Escribe solo service_role; el dueño los lee.
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('invoices', 'invoices', false, 1048576, array['application/xml', 'text/xml', 'application/pdf'])
on conflict (id) do update set public = false;

drop policy if exists "invoices_select_admin" on storage.objects;
create policy "invoices_select_admin" on storage.objects
  for select to authenticated
  using (bucket_id = 'invoices' and (select public.is_admin()));

-- ---------------------------------------------------------------------
-- 2) Espera entre intentos: 1, 2, 4… minutos, hasta 6 horas (gemela de
--    retryDelayMinutes en supabase/functions/sri-invoices/soap.ts).
-- ---------------------------------------------------------------------
create or replace function public.sri_retry_delay(p_attempt int)
returns interval
language sql immutable
set search_path = ''
as $$
  select make_interval(mins => least(power(2, greatest(coalesce(p_attempt, 1) - 1, 0))::int, 360));
$$;
revoke all on function public.sri_retry_delay(int) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) Pedir el envío de una factura (el dueño, desde el panel)
-- ---------------------------------------------------------------------
create or replace function public.sri_send_authorize(p_invoice uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_inv public.electronic_invoices%rowtype;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño envía facturas al SRI.');
  end if;
  select * into v_inv from public.electronic_invoices where id = p_invoice and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa factura no existe.');
  end if;
  if v_inv.status in ('autorizada', 'anulada') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa factura ya está autorizada.');
  end if;
  return jsonb_build_object('ok', true, 'invoice_id', v_inv.id);
end $$;
revoke all on function public.sri_send_authorize(uuid) from public, anon;
grant execute on function public.sri_send_authorize(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 4) Para el firmador (solo service_role): los datos del XML y el resultado
-- ---------------------------------------------------------------------
create or replace function public.invoice_for_signing(p_invoice uuid)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object(
    'id', i.id, 'legal_entity_id', i.legal_entity_id, 'status', i.status, 'attempts', i.attempts,
    'environment', i.environment, 'access_key', i.access_key,
    'establishment_code', i.establishment_code, 'emission_point_code', i.emission_point_code,
    'sequential', i.sequential, 'issue_date', i.issue_date, 'issuer', i.issuer,
    'buyer_id_type', i.buyer_id_type, 'buyer_id', i.buyer_id, 'buyer_name', i.buyer_name,
    'buyer_address', i.buyer_address, 'buyer_email', i.buyer_email,
    'subtotal', i.subtotal, 'total_discount', i.total_discount, 'tip', i.tip, 'total', i.total,
    'payment_code', i.payment_code, 'totals_by_rate', i.totals_by_rate,
    'lines', (select coalesce(jsonb_agg(jsonb_build_object(
                'main_code', l.main_code, 'description', l.description, 'quantity', l.quantity,
                'unit_price', l.unit_price, 'discount', l.discount, 'subtotal', l.subtotal,
                'tax_code', l.tax_code, 'rate_code', l.rate_code, 'rate', l.rate,
                'tax_base', l.tax_base, 'tax_value', l.tax_value) order by l.line_no), '[]'::jsonb)
                from public.electronic_invoice_lines l where l.invoice_id = i.id),
    'module_on', public.is_module_enabled('module_facturacion'))
    from public.electronic_invoices i where i.id = p_invoice;
$$;
revoke all on function public.invoice_for_signing(uuid) from public, anon, authenticated;
grant execute on function public.invoice_for_signing(uuid) to service_role;

-- El resultado de un paso (firma, recepción o autorización): estado,
-- mensajes, el intento en la bitácora y, si fue un corte, cuándo reintentar.
create or replace function public.record_invoice_result(p_invoice uuid, p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_inv       public.electronic_invoices%rowtype;
  v_status    text := p->>'status';
  v_transient boolean := coalesce((p->>'transient')::boolean, false);
  v_attempts  int;
begin
  select * into v_inv from public.electronic_invoices where id = p_invoice for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa factura no existe.');
  end if;
  if v_status is not null and v_status not in
     ('pendiente', 'firmada', 'recibida', 'devuelta', 'autorizada', 'no_autorizada') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Estado no válido.');
  end if;
  v_attempts := v_inv.attempts + 1;
  insert into public.electronic_invoice_attempts (invoice_id, service, outcome, messages)
  values (p_invoice, left(coalesce(p->>'service', 'firma'), 40), left(coalesce(p->>'outcome', ''), 200),
          coalesce(p->'messages', '[]'::jsonb));
  update public.electronic_invoices set
    status = coalesce(v_status, status),
    attempts = v_attempts,
    sri_messages = case when p ? 'messages' then p->'messages' else sri_messages end,
    authorization_number = coalesce(p->>'authorization_number', authorization_number),
    authorized_at = coalesce(public.try_timestamptz(p->>'authorized_at'), authorized_at),
    xml_path = coalesce(p->>'xml_path', xml_path),
    -- Un corte (o «en proceso») vuelve a la cola con espera creciente.
    next_attempt_at = case when v_transient or v_status = 'recibida'
                           then now() + public.sri_retry_delay(v_attempts) end
  where id = p_invoice;
  if v_status = 'autorizada' then
    insert into public.audit_log (actor, action, target_type, target_id, detail)
    values (null, 'sri.invoice_authorized', 'electronic_invoice', p_invoice::text,
            jsonb_build_object('environment', v_inv.environment));
  elsif v_status in ('devuelta', 'no_autorizada') then
    insert into public.audit_log (actor, action, target_type, target_id, detail)
    values (null, 'sri.invoice_rejected', 'electronic_invoice', p_invoice::text,
            jsonb_build_object('status', v_status));
  end if;
  return jsonb_build_object('ok', true, 'attempts', v_attempts);
end $$;
revoke all on function public.record_invoice_result(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.record_invoice_result(uuid, jsonb) to service_role;

-- Las facturas que toca procesar ahora (la cola).
create or replace function public.sri_due_invoices(p_limit int)
returns uuid[]
language sql stable security definer
set search_path = public
as $$
  select coalesce(array_agg(id), '{}') from (
    select id from public.electronic_invoices
     where tenant_id = public.current_tenant_id()
       and status in ('pendiente', 'firmada', 'recibida')
       and (next_attempt_at is null or next_attempt_at <= now())
       and public.is_module_enabled('module_facturacion')
     order by created_at
     limit greatest(least(coalesce(p_limit, 10), 50), 1)) due;
$$;
revoke all on function public.sri_due_invoices(int) from public, anon, authenticated;
grant execute on function public.sri_due_invoices(int) to service_role;

-- ---------------------------------------------------------------------
-- 5) El despertador de las tareas programadas (H26, y lo pendiente de
--    H08): pg_cron llama a una Edge Function con pg_net. La URL base de las
--    funciones y el token viven en Vault (jobs_base_url y
--    jobs_dispatch_token); sin ellos no hace nada. La función compara el
--    token con jobs_token_ok (solo service_role).
-- ---------------------------------------------------------------------
create or replace function public.jobs_token_ok(p_token text)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select p_token is not null and char_length(p_token) >= 32
     and exists (select 1 from vault.decrypted_secrets
                  where name = 'jobs_dispatch_token' and decrypted_secret = p_token);
$$;
revoke all on function public.jobs_token_ok(text) from public, anon, authenticated;
grant execute on function public.jobs_token_ok(text) to service_role;

create or replace function public.jobs_dispatch(p_function text)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_base  text;
  v_token text;
begin
  if p_function not in ('sri-invoices', 'receipt-cleanup') then
    return;
  end if;
  -- Solo si hay algo que hacer: la cola del SRI o comprobantes por borrar.
  if p_function = 'sri-invoices' and (not public.is_module_enabled('module_facturacion')
     or cardinality(public.sri_due_invoices(1)) = 0) then
    return;
  end if;
  if p_function = 'receipt-cleanup'
     and not exists (select 1 from public.receipt_cleanup_queue where processed_at is null) then
    return;
  end if;
  select decrypted_secret into v_base from vault.decrypted_secrets where name = 'jobs_base_url';
  select decrypted_secret into v_token from vault.decrypted_secrets where name = 'jobs_dispatch_token';
  if v_base is null or v_token is null then
    return;
  end if;
  perform net.http_post(
    url := rtrim(v_base, '/') || '/' || p_function,
    body := jsonb_build_object('action', 'process_queue'),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-dispatch-token', v_token),
    timeout_milliseconds := 30000);
end $$;
revoke all on function public.jobs_dispatch(text) from public, anon, authenticated;

do $$
begin
  if exists (select 1 from cron.job where jobname = 'sri-dispatch') then
    perform cron.unschedule('sri-dispatch');
  end if;
  perform cron.schedule('sri-dispatch', '*/5 * * * *', $c$select public.jobs_dispatch('sri-invoices')$c$);
  if exists (select 1 from cron.job where jobname = 'receipt-cleanup-daily') then
    perform cron.unschedule('receipt-cleanup-daily');
  end if;
  perform cron.schedule('receipt-cleanup-daily', '10 9 * * *', $c$select public.jobs_dispatch('receipt-cleanup')$c$);
end $$;

-- Para receipt-cleanup: los comprobantes que esperan borrarse (solo
-- service_role) y marcarlos como borrados.
create or replace function public.receipts_pending(p_limit int)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'path', path) order by requested_at), '[]'::jsonb)
    from (select id, path, requested_at from public.receipt_cleanup_queue
           where processed_at is null order by requested_at
           limit greatest(least(coalesce(p_limit, 50), 200), 1)) q;
$$;
revoke all on function public.receipts_pending(int) from public, anon, authenticated;
grant execute on function public.receipts_pending(int) to service_role;

create or replace function public.receipts_mark_removed(p_ids bigint[])
returns int
language plpgsql security definer
set search_path = public
as $$
declare v_count int;
begin
  update public.receipt_cleanup_queue set processed_at = now()
   where id = any(p_ids) and processed_at is null;
  get diagnostics v_count = row_count;
  return v_count;
end $$;
revoke all on function public.receipts_mark_removed(bigint[]) from public, anon, authenticated;
grant execute on function public.receipts_mark_removed(bigint[]) to service_role;

-- ---------------------------------------------------------------------
-- 5b) Borrar un decreto del 8 % mal cargado (el dueño). Solo los de
--     catastro turístico: la tarifa general no se borra. Las facturas ya
--     emitidas guardan su tarifa, así que no cambian.
-- ---------------------------------------------------------------------
create or replace function public.delete_tax_rate_period(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño configura la facturación.');
  end if;
  delete from public.tax_rate_periods
   where id = p_id and tourism_only and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Solo se borran los decretos del catastro turístico.');
  end if;
  perform public.log_audit('sri.tax_period_deleted', 'tax_rate_period', p_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.delete_tax_rate_period(uuid) from public, anon;
grant execute on function public.delete_tax_rate_period(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 6) Factura automática: un pedido con datos de factura que queda cobrado
--    se factura al final de la transacción (cuando ya tiene sus platos).
--    Un fallo aquí no impide el cobro: queda para «Facturar» a mano.
-- ---------------------------------------------------------------------
create or replace function public.orders_auto_invoice()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare v_result jsonb;
begin
  if new.payment_status <> 'pagada' or new.billing_type <> 'factura'
     or (tg_op = 'UPDATE' and old.payment_status = 'pagada')
     or not public.is_module_enabled('module_facturacion')
     or exists (select 1 from public.electronic_invoices where order_id = new.id) then
    return null;
  end if;
  begin
    perform set_config('ojo.invoice_auto', '1', true);
    v_result := public.prepare_invoice(new.id);
    perform set_config('ojo.invoice_auto', '', true);
    if not coalesce((v_result->>'ok')::boolean, false) then
      raise warning 'factura automática del pedido %: %', new.id, v_result->>'message';
    end if;
  exception when others then
    perform set_config('ojo.invoice_auto', '', true);
    raise warning 'factura automática del pedido % falló: % / %', new.id, sqlstate, sqlerrm;
  end;
  return null;
end $$;
revoke all on function public.orders_auto_invoice() from public, anon, authenticated;
drop trigger if exists trg_orders_auto_invoice on public.orders;
create constraint trigger trg_orders_auto_invoice
  after insert or update of payment_status on public.orders
  deferrable initially deferred
  for each row execute function public.orders_auto_invoice();

-- ---------------------------------------------------------------------
-- 7) prepare_invoice · versión H25 + H26 (factura automática del cobro)
-- ---------------------------------------------------------------------
create or replace function public.prepare_invoice(p_order uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_order    public.orders%rowtype;
  v_entity   public.legal_entities%rowtype;
  v_cfg      public.sri_issuer_settings%rowtype;
  v_estab    public.sri_establishments%rowtype;
  v_point    public.sri_emission_points%rowtype;
  v_register uuid;
  v_today    date := (now() at time zone 'America/Guayaquil')::date;
  v_type     text;
  v_bid      text;
  v_bname    text;
  v_payment  text;
  v_numeric  text;
  v_key48    text;
  v_key      text;
  v_id       uuid;
  v_line     int := 0;
  v_item     record;
  v_tax      record;
  v_qty      numeric;
  v_unit     numeric;
  v_sub      numeric;
  v_val      numeric;
  v_subtotal numeric := 0;
  v_taxsum   numeric := 0;
  v_tip      numeric := 0;
  v_rates    jsonb := '{}'::jsonb;
begin
  -- H26: también la factura automática del cobro (orders_auto_invoice
  -- marca la transacción con ojo.invoice_auto; un cliente no puede fijarla
  -- por la API).
  if not public.is_admin() and coalesce(current_setting('ojo.invoice_auto', true), '') <> '1' then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño prepara facturas.');
  end if;
  if not public.is_module_enabled('module_facturacion') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'La facturación electrónica está apagada (Configuración → Módulos).');
  end if;
  select * into v_order from public.orders where id = p_order;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if v_order.payment_status <> 'pagada' or v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se factura un pedido cobrado: una factura a consumidor final ya no se anula.');
  end if;
  if exists (select 1 from public.electronic_invoices where order_id = p_order) then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Ese pedido ya tiene factura.');
  end if;

  -- Emisor, establecimiento y punto de emisión del pedido.
  select le.* into v_entity from public.branches b join public.legal_entities le on le.id = b.legal_entity_id
   where b.id = v_order.branch_id;
  select * into v_cfg from public.sri_issuer_settings where legal_entity_id = v_entity.id;
  select * into v_estab from public.sri_establishments where branch_id = v_order.branch_id;
  if v_entity.ruc is null or v_cfg.legal_entity_id is null or v_estab.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Completa el RUC, los datos del emisor y el establecimiento en Configuración → Facturación.');
  end if;
  -- La caja del cobro en efectivo; la web, su caja propia; si no, la principal.
  v_register := coalesce(
    (select cash_register_id from public.cash_sessions where id = v_order.cash_session_id),
    case when v_order.channel = 'web' then
      (select id from public.cash_registers where branch_id = v_order.branch_id and kind = 'web' limit 1) end,
    (select id from public.cash_registers where branch_id = v_order.branch_id and kind = 'pos' and active
      order by created_at limit 1));
  -- Un bloqueo por punto de emisión: numeración sin huecos.
  select * into v_point from public.sri_emission_points
   where cash_register_id = v_register and environment = v_cfg.environment and doc_type = '01'
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'La caja de este pedido no tiene punto de emisión (Configuración → Facturación).');
  end if;

  -- Comprador: RUC (04), cédula (05) o consumidor final (07).
  v_bid := nullif(regexp_replace(coalesce(v_order.billing_id, ''), '\D', '', 'g'), '');
  if v_order.billing_type = 'factura' and v_bid ~ '^[0-9]{13}$' then
    v_type := '04';
  elsif v_order.billing_type = 'factura' and v_bid ~ '^[0-9]{10}$' then
    v_type := '05';
  else
    v_type := '07';
    v_bid := '9999999999999';
  end if;
  v_bname := case when v_type = '07' then 'CONSUMIDOR FINAL'
                  else left(btrim(coalesce(v_order.billing_name, v_order.customer_name)), 300) end;
  v_payment := case v_order.payment_method
    when 'efectivo' then '01' when 'transferencia' then '20'
    when 'tarjeta' then v_cfg.card_payment_code end;
  if v_payment is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'El pedido no tiene una forma de pago válida.');
  end if;

  -- Numeración y clave de acceso (una sola vez, en esta transacción).
  v_numeric := lpad(floor(random() * 100000000)::bigint::text, 8, '0');
  v_key48 := to_char(v_today, 'DDMMYYYY') || '01' || v_entity.ruc || v_cfg.environment::text
          || v_estab.code || v_point.code || lpad(v_point.next_sequential::text, 9, '0')
          || v_numeric || '1';
  v_key := v_key48 || public.sri_access_key_check_digit(v_key48)::text;
  update public.sri_emission_points set next_sequential = next_sequential + 1 where id = v_point.id;

  insert into public.electronic_invoices (
    order_id, customer_id, legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id,
    buyer_name, buyer_address, buyer_email, subtotal, tax_total, total, payment_code,
    totals_by_rate, keep_until, created_by)
  values (
    p_order, v_order.customer_id, v_entity.id, v_point.id, v_cfg.environment, v_estab.code,
    v_point.code, v_point.next_sequential, v_key, v_today,
    jsonb_build_object(
      'ruc', v_entity.ruc, 'legal_name', v_entity.legal_name, 'trade_name', v_cfg.trade_name,
      'head_office_address', v_cfg.head_office_address, 'establishment_address', v_estab.address,
      'keeps_books', v_entity.keeps_books, 'regime', v_entity.regime,
      'rimpe_legend', public.sri_rimpe_legend(v_entity.regime),
      'special_taxpayer', v_cfg.special_taxpayer, 'withholding_agent', v_cfg.withholding_agent,
      'provider_ruc', v_cfg.provider_ruc),
    v_type, v_bid, v_bname,
    case when v_type <> '07' then left(v_order.billing_address, 300) end,
    case when v_type <> '07' then left(v_order.billing_email, 254) end,
    0, 0, 0, v_payment, '[]'::jsonb,
    case when v_cfg.environment = 2 then v_today + interval '7 years' end, auth.uid())
  returning id into v_id;

  -- Líneas (docs/22 §3.9): precio sin IVA con 6 decimales, base e IVA por
  -- línea a 2 decimales; los totales son la suma exacta de las líneas.
  for v_item in
    select oi.quantity::numeric as qty, oi.subtotal, oi.name, oi.variant_label,
           coalesce(mi.sri_code, left(replace(mi.id::text, '-', ''), 25), 'ITEM') as code,
           coalesce(mi.tax_category, 'general') as category
      from public.order_items oi left join public.menu_items mi on mi.id = oi.menu_item_id
     where oi.order_id = p_order
     order by oi.created_at, oi.id
  loop
    select * into v_tax from public.sri_tax_rate(v_item.category, v_today, v_entity.regime,
      v_cfg.tourism_registry and (v_cfg.luaf_until is null or v_cfg.luaf_until >= v_today));
    v_line := v_line + 1;
    v_qty := greatest(v_item.qty, 1);
    v_unit := round(v_item.subtotal / v_qty / (1 + v_tax.rate / 100), 6);
    v_sub := round(v_qty * v_unit, 2);
    v_val := round(v_sub * v_tax.rate / 100, 2);
    insert into public.electronic_invoice_lines (invoice_id, line_no, main_code, description, quantity,
      unit_price, subtotal, rate_code, rate, tax_base, tax_value)
    values (v_id, v_line, v_item.code,
            left(v_item.name || coalesce(' · ' || nullif(v_item.variant_label, ''), ''), 300),
            v_qty, v_unit, v_sub, v_tax.code, v_tax.rate, v_sub, v_val);
    v_subtotal := v_subtotal + v_sub;
    v_taxsum := v_taxsum + v_val;
    v_rates := jsonb_set(v_rates, array[v_tax.code], jsonb_build_object(
      'code', v_tax.code, 'rate', v_tax.rate,
      'base', coalesce((v_rates->v_tax.code->>'base')::numeric, 0) + v_sub,
      'value', coalesce((v_rates->v_tax.code->>'value')::numeric, 0) + v_val));
  end loop;
  -- El envío (DR22) es un servicio con IVA general.
  if coalesce(v_order.delivery_fee, 0) > 0 then
    select * into v_tax from public.sri_tax_rate('general', v_today, v_entity.regime, false);
    v_line := v_line + 1;
    v_unit := round(v_order.delivery_fee / (1 + v_tax.rate / 100), 6);
    v_sub := round(v_unit, 2);
    v_val := round(v_sub * v_tax.rate / 100, 2);
    insert into public.electronic_invoice_lines (invoice_id, line_no, main_code, description, quantity,
      unit_price, subtotal, rate_code, rate, tax_base, tax_value)
    values (v_id, v_line, 'ENVIO', 'Servicio de entrega a domicilio', 1, v_unit, v_sub, v_tax.code, v_tax.rate, v_sub, v_val);
    v_subtotal := v_subtotal + v_sub;
    v_taxsum := v_taxsum + v_val;
    v_rates := jsonb_set(v_rates, array[v_tax.code], jsonb_build_object(
      'code', v_tax.code, 'rate', v_tax.rate,
      'base', coalesce((v_rates->v_tax.code->>'base')::numeric, 0) + v_sub,
      'value', coalesce((v_rates->v_tax.code->>'value')::numeric, 0) + v_val));
  end if;
  if v_line = 0 then
    raise exception 'El pedido no tiene platos que facturar.' using errcode = 'P0001';
  end if;
  v_tip := round(v_subtotal * v_cfg.service_charge_pct / 100, 2);

  -- Consumidor final: tope del importe total (docs/22 §2.4).
  if v_type = '07' and v_subtotal + v_taxsum + v_tip > v_cfg.final_consumer_cap then
    raise exception 'A consumidor final se factura hasta % dólares: pide los datos del comprador.',
      v_cfg.final_consumer_cap using errcode = 'P0001';
  end if;

  update public.electronic_invoices
     set subtotal = v_subtotal, tax_total = v_taxsum, tip = v_tip,
         total = v_subtotal + v_taxsum + v_tip,
         totals_by_rate = (select coalesce(jsonb_agg(value order by key), '[]'::jsonb) from jsonb_each(v_rates))
   where id = v_id;
  perform public.log_audit('sri.invoice_prepared', 'electronic_invoice', v_id::text,
    jsonb_build_object('number', v_estab.code || '-' || v_point.code || '-' || lpad(v_point.next_sequential::text, 9, '0'),
                       'environment', v_cfg.environment));
  return jsonb_build_object('ok', true, 'invoice_id', v_id, 'access_key', v_key,
    'number', v_estab.code || '-' || v_point.code || '-' || lpad(v_point.next_sequential::text, 9, '0'),
    'total', v_subtotal + v_taxsum + v_tip);
exception when sqlstate 'P0001' then
  return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', sqlerrm);
end $$;
revoke all on function public.prepare_invoice(uuid) from public, anon;
grant execute on function public.prepare_invoice(uuid) to authenticated;
