-- =====================================================================
-- H27 · SRI-3: RIDE, correo, pedidos del local, conservación y paso a
-- producción (docs/21 H27, docs/22 §5.3). Primera parte: las notas de
-- crédito van en la siguiente migración.
--
--   · el RIDE (PDF) y el correo con el XML y el RIDE los hace la Edge
--     Function sri-invoices; aquí se guarda dónde quedó y si salió;
--   · add_billing_to_order: datos de factura para un pedido del local;
--   · el cliente ve y descarga sus propias facturas (Mis pedidos);
--   · la purga de los 7 años: la hace la Edge Function receipt-cleanup con
--     invoices_expired y purge_invoice (solo service_role);
--   · enable_sri_production: el paso al ambiente 2, solo con la lista de
--     control completa (docs/22 §5.3) y una confirmación escrita.
-- Los términos v3 esperan el visto bueno del dueño y del abogado.
-- Idempotente y no destructiva.
-- =====================================================================

alter table public.electronic_invoices add column if not exists emailed_at timestamptz;
alter table public.electronic_invoices add column if not exists email_note text
  check (email_note is null or char_length(email_note) <= 200);

-- El cliente lee los archivos de sus propias facturas (enlaces firmados).
drop policy if exists "invoices_select_own" on storage.objects;
create policy "invoices_select_own" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'invoices'
    and exists (select 1 from public.electronic_invoices i
                 where i.customer_id = (select auth.uid())
                   and storage.objects.name in (i.xml_path, i.ride_path))
  );

-- ---------------------------------------------------------------------
-- 1) Datos de factura para un pedido ya creado (el dueño), con las mismas
--    reglas que el pedido de la web: cédula o RUC por formato (D23) y
--    correo válido. No cambia un pedido que ya tiene factura.
-- ---------------------------------------------------------------------
create or replace function public.add_billing_to_order(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_order uuid := public.try_uuid(p->>'order_id');
  v_type  text := coalesce(p->>'billing_type', 'factura');
  v_id    text := nullif(regexp_replace(coalesce(p->>'billing_id', ''), '\D', '', 'g'), '');
  v_name  text := nullif(btrim(coalesce(p->>'billing_name', '')), '');
  v_email text := nullif(lower(btrim(coalesce(p->>'billing_email', ''))), '');
  v_addr  text := nullif(btrim(coalesce(p->>'billing_address', '')), '');
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño cambia los datos de factura.');
  end if;
  if not exists (select 1 from public.orders where id = v_order) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if exists (select 1 from public.electronic_invoices where order_id = v_order) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese pedido ya tiene factura: corrígela con una nota de crédito.');
  end if;
  if v_type not in ('consumidor_final', 'factura') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Tipo de comprobante no válido.');
  end if;
  if v_type = 'factura' and (v_id is null or not public.is_valid_billing_id(v_id) or v_name is null
     or char_length(v_name) > 300
     or (v_email is not null and v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$')
     or char_length(coalesce(v_addr, '')) > 300) then
    return jsonb_build_object('ok', false, 'error', 'invalid_billing_id',
      'message', 'Revisa la cédula o el RUC, el nombre y el correo de la factura.');
  end if;
  update public.orders set
    billing_type = v_type::public.billing_type,
    billing_id = case when v_type = 'factura' then v_id end,
    billing_name = case when v_type = 'factura' then v_name end,
    billing_email = case when v_type = 'factura' then v_email end,
    billing_address = case when v_type = 'factura' then v_addr end
  where id = v_order;
  perform public.log_audit('sri.billing_added', 'order', v_order::text,
    jsonb_build_object('type', v_type));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.add_billing_to_order(jsonb) from public, anon;
grant execute on function public.add_billing_to_order(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 2) Conservación: las facturas de producción vencidas (7 años) y su
--    purga. Storage no se borra desde SQL: receipt-cleanup borra los
--    archivos y después llama a purge_invoice.
-- ---------------------------------------------------------------------
create or replace function public.invoices_expired(p_limit int)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'paths',
           to_jsonb(array_remove(array[xml_path, ride_path,
             environment || '/' || access_key || '-firmado.xml'], null)))), '[]'::jsonb)
    from (select id, xml_path, ride_path, environment, access_key from public.electronic_invoices
           where environment = 2 and keep_until is not null
             and keep_until <= (now() at time zone 'America/Guayaquil')::date
           order by keep_until
           limit greatest(least(coalesce(p_limit, 50), 200), 1)) q;
$$;
revoke all on function public.invoices_expired(int) from public, anon, authenticated;
grant execute on function public.invoices_expired(int) to service_role;

create or replace function public.purge_invoice(p_invoice uuid)
returns boolean
language plpgsql security definer
set search_path = public
as $$
declare v_count int;
begin
  perform set_config('ojo.invoice_purge', '1', true);
  delete from public.electronic_invoices
   where id = p_invoice and environment = 2
     and keep_until <= (now() at time zone 'America/Guayaquil')::date;
  get diagnostics v_count = row_count;
  perform set_config('ojo.invoice_purge', '', true);
  if v_count > 0 then
    insert into public.audit_log (actor, action, target_type, target_id, detail)
    values (null, 'sri.invoice_purged', 'electronic_invoice', p_invoice::text, '{}'::jsonb);
  end if;
  return v_count > 0;
end $$;
revoke all on function public.purge_invoice(uuid) from public, anon, authenticated;
grant execute on function public.purge_invoice(uuid) to service_role;

-- ---------------------------------------------------------------------
-- 3) Paso a producción (el dueño): solo con la lista de control completa
--    de docs/22 §5.3, la firma vigente, el establecimiento y el punto de
--    emisión de la web en producción, y escribiendo PRODUCCION.
-- ---------------------------------------------------------------------
create or replace function public.enable_sri_production(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_entity uuid := (select id from public.legal_entities
                     where tenant_id = public.current_tenant_id() and is_default);
  v_checks text[] := array['accountant', 'issuer_authorized', 'web_point', 'signature', 'test_invoices',
                           'email', 'backup_plan', 'terms_v3', 'first_supervised'];
  v_key    text;
  v_branch uuid := (select id from public.branches where tenant_id = public.current_tenant_id() and is_default);
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño pasa la facturación a producción.');
  end if;
  foreach v_key in array v_checks loop
    if coalesce((p->'checklist'->>v_key)::boolean, false) is distinct from true then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Falta un punto de la lista de control: ' || v_key || '.');
    end if;
  end loop;
  if p->>'confirm' is distinct from 'PRODUCCION' or char_length(btrim(coalesce(p->>'accountant_name', ''))) < 3 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe PRODUCCION y el nombre del contador que lo aprobó.');
  end if;
  if not exists (select 1 from public.sri_signing_certificates
                  where legal_entity_id = v_entity
                    and expires_on > (now() at time zone 'America/Guayaquil')::date)
     or not exists (select 1 from public.sri_emission_points ep
                      join public.cash_registers r on r.id = ep.cash_register_id
                     where r.branch_id = v_branch and r.kind = 'web'
                       and ep.environment = 2 and ep.doc_type = '01') then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Hace falta una firma vigente y el punto de emisión de la web.');
  end if;
  update public.sri_issuer_settings set environment = 2, updated_at = now(), updated_by = auth.uid()
   where legal_entity_id = v_entity;
  perform public.log_audit('sri.production_enabled', 'legal_entity', v_entity::text,
    jsonb_build_object('accountant', left(btrim(p->>'accountant_name'), 120)));
  return jsonb_build_object('ok', true);
exception when invalid_text_representation then
  return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa la lista de control.');
end $$;
revoke all on function public.enable_sri_production(jsonb) from public, anon;
grant execute on function public.enable_sri_production(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 4) record_invoice_result · versión H26 + H27 (RIDE y correo)
-- ---------------------------------------------------------------------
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
    ride_path = coalesce(p->>'ride_path', ride_path),
    emailed_at = case when (p->>'emailed')::boolean then now() else emailed_at end,
    email_note = case when p ? 'email_note' then left(p->>'email_note', 200) else email_note end,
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

-- ---------------------------------------------------------------------
-- 5) invoice_for_signing · versión H26 + H27 (lo ya hecho y el remitente)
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
    'module_on', public.is_module_enabled('module_facturacion'),
    'authorization_number', i.authorization_number, 'authorized_at', i.authorized_at,
    'xml_path', i.xml_path, 'ride_path', i.ride_path, 'emailed_at', i.emailed_at,
    'sender_email', (select s.sender_email from public.sri_issuer_settings s where s.legal_entity_id = i.legal_entity_id),
    'copy_email', (select s.copy_email from public.sri_issuer_settings s where s.legal_entity_id = i.legal_entity_id))
    from public.electronic_invoices i where i.id = p_invoice;
$$;
revoke all on function public.invoice_for_signing(uuid) from public, anon, authenticated;
grant execute on function public.invoice_for_signing(uuid) to service_role;

-- ---------------------------------------------------------------------
-- 6) jobs_dispatch · versión H26 + H27 (también las facturas vencidas)
-- ---------------------------------------------------------------------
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
     and not exists (select 1 from public.receipt_cleanup_queue where processed_at is null)
     and jsonb_array_length(public.invoices_expired(1)) = 0 then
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
