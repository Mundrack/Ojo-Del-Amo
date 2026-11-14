-- =====================================================================
-- F-168 (B9.3, auditoría final parte 3, SRI): una nota de crédito sin
-- solicitud la emite solo el dueño.
--
-- D-g (docs/39): «con datos de comprador, siempre por solicitud
-- (credit_note_requests) que emite quien tiene invoices.send». Pero
-- issue_credit_note aceptaba también una factura suelta, sin solicitud, de
-- cualquiera con invoices.send: quien factura podía acreditar cualquier
-- factura autorizada (y bajar las ventas declaradas) sin que el pedido
-- cambiara. Ahora el camino sin solicitud es solo del dueño; el personal
-- emite las que piden un plato quitado o un pedido cancelado o
-- reembolsado.
--
-- CREATE OR REPLACE conserva los permisos (se repiten tal cual).
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.issue_credit_note(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_request  uuid := public.try_uuid(p->>'request_id');
  v_invoice  uuid := public.try_uuid(p->>'invoice_id');
  -- El motivo va en una sola línea (el XSD no admite saltos).
  v_reason   text := nullif(btrim(regexp_replace(coalesce(p->>'reason', ''), '\s+', ' ', 'g')), '');
  v_req      public.credit_note_requests%rowtype;
  v_inv      public.electronic_invoices%rowtype;
  v_point    public.sri_emission_points%rowtype;
  v_today    date := (now() at time zone 'America/Guayaquil')::date;
  v_issuer   jsonb;
  v_key48    text;
  v_key      text;
  v_id       uuid;
  v_number   text;
  v_l        record;
  v_want     numeric;
  v_base     numeric;
  v_tax      numeric;
  v_n        int := 0;
  v_lines    jsonb := '[]'::jsonb;
  v_subtotal numeric := 0;
  v_taxsum   numeric := 0;
  v_rates    jsonb := '{}'::jsonb;
begin
  -- 3.2: también quien puede enviar al SRI (invoices.send y no cobra en caja).
  if not public.invoice_send_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño o quien envía facturas al SRI emite notas de crédito.');
  end if;
  if not public.is_module_enabled('module_facturacion') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'La facturación electrónica está apagada (Configuración → Módulos).');
  end if;
  if v_reason is null or char_length(v_reason) not between 3 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe el motivo de la nota de crédito (de 3 a 300 caracteres).');
  end if;
  -- P6b: por solicitud (lo normal: un plato quitado o el pedido cancelado);
  -- sin ella, por factura y por todo lo que quede, y solo el dueño (F-168,
  -- D-g: el personal emite las que piden los pedidos).
  if v_request is null and not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Sin una solicitud (un plato quitado o un pedido cancelado), la nota de crédito la emite el dueño.');
  end if;
  if v_request is not null then
    select * into v_req from public.credit_note_requests
     where id = v_request and tenant_id = public.current_tenant_id()
     for update;
    if not found or v_req.status <> 'pendiente' then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa solicitud ya no está abierta.');
    end if;
    v_invoice := v_req.invoice_id;
  end if;
  select * into v_inv from public.electronic_invoices
   where id = v_invoice and doc_type = '01' and tenant_id = public.current_tenant_id()
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa factura no existe.');
  end if;
  if v_inv.buyer_id_type = '07' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Una factura a consumidor final no admite nota de crédito desde 2026 (SRI).');
  end if;
  if v_inv.status <> 'autorizada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La nota de crédito modifica una factura autorizada: primero envía la factura al SRI.');
  end if;

  -- Qué se acredita, línea por línea de la factura: lo que pide la solicitud
  -- o todo lo que queda sin acreditar (las notas no anuladas ni rechazadas).
  for v_l in
    with credited as (
      select l.modifies_line_no as line_no, sum(l.quantity) as qty,
             sum(l.tax_base) as base, sum(l.tax_value) as tax
        from public.electronic_invoice_lines l
        join public.electronic_invoices n on n.id = l.invoice_id
       where n.modifies_invoice_id = v_inv.id and n.doc_type = '04'
         and n.status not in ('no_autorizada', 'anulada')
       group by l.modifies_line_no)
    select il.line_no, il.main_code, il.description, il.quantity, il.unit_price, il.tax_code,
           il.rate_code, il.rate, il.tax_base, il.tax_value, il.order_item_id,
           coalesce(c.qty, 0) as c_qty, coalesce(c.base, 0) as c_base, coalesce(c.tax, 0) as c_tax
      from public.electronic_invoice_lines il
      left join credited c on c.line_no = il.line_no
     where il.invoice_id = v_inv.id
     order by il.line_no
  loop
    if v_req.lines is not null then
      select sum(public.try_numeric(x->>'quantity')) into v_want
        from jsonb_array_elements(v_req.lines) x
       where v_l.order_item_id is not null and public.try_uuid(x->>'order_item_id') = v_l.order_item_id;
      continue when coalesce(v_want, 0) <= 0;
      if v_want > v_l.quantity - v_l.c_qty then
        return jsonb_build_object('ok', false, 'error', 'invalid_state',
          'message', 'Ese plato ya tiene su nota de crédito: no queda qué acreditar en esa línea.');
      end if;
    else
      v_want := v_l.quantity - v_l.c_qty;
      continue when v_want <= 0;
    end if;
    -- Lo último que queda de una línea va exacto (sin sumar redondeos).
    if v_want = v_l.quantity - v_l.c_qty then
      v_base := v_l.tax_base - v_l.c_base;
      v_tax := v_l.tax_value - v_l.c_tax;
    else
      v_base := round(v_want * v_l.unit_price, 2);
      v_tax := round(v_base * v_l.rate / 100, 2);
    end if;
    v_n := v_n + 1;
    v_lines := v_lines || jsonb_build_object('n', v_n, 'line_no', v_l.line_no, 'order_item_id', v_l.order_item_id,
      'main_code', v_l.main_code, 'description', v_l.description, 'quantity', v_want,
      'unit_price', v_l.unit_price, 'tax_code', v_l.tax_code, 'rate_code', v_l.rate_code, 'rate', v_l.rate,
      'base', v_base, 'tax', v_tax);
    v_subtotal := v_subtotal + v_base;
    v_taxsum := v_taxsum + v_tax;
    v_rates := jsonb_set(v_rates, array[v_l.rate_code], jsonb_build_object(
      'code', v_l.rate_code, 'rate', v_l.rate,
      'base', coalesce((v_rates->v_l.rate_code->>'base')::numeric, 0) + v_base,
      'value', coalesce((v_rates->v_l.rate_code->>'value')::numeric, 0) + v_tax));
  end loop;
  if v_req.lines is not null and v_n = 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La factura no tiene la línea de ese plato: emite la nota por factura desde la lista.');
  end if;
  if v_n = 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa factura ya está acreditada por completo: no queda qué devolver.');
  end if;

  -- La numeración 04 de la misma caja y del mismo ambiente, sin huecos.
  select np.* into v_point
    from public.sri_emission_points fp
    join public.sri_emission_points np
      on np.cash_register_id = fp.cash_register_id and np.environment = fp.environment and np.doc_type = '04'
   where fp.id = v_inv.emission_point_id
     for update of np;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'La caja de esa factura no tiene numeración de notas de crédito (Configuración → Facturación).');
  end if;
  v_issuer := public.sri_issuer_snapshot(v_inv.legal_entity_id, v_point.establishment_id);
  if v_issuer is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Completa los datos del emisor en Configuración → Facturación.');
  end if;

  v_key48 := to_char(v_today, 'DDMMYYYY') || '04' || (v_issuer->>'ruc') || v_inv.environment::text
          || v_inv.establishment_code || v_point.code || lpad(v_point.next_sequential::text, 9, '0')
          || lpad(floor(random() * 100000000)::bigint::text, 8, '0') || '1';
  v_key := v_key48 || public.sri_access_key_check_digit(v_key48)::text;
  update public.sri_emission_points set next_sequential = next_sequential + 1 where id = v_point.id;
  v_number := v_inv.establishment_code || '-' || v_point.code || '-' || lpad(v_point.next_sequential::text, 9, '0');

  insert into public.electronic_invoices (
    order_id, customer_id, legal_entity_id, emission_point_id, environment, doc_type,
    establishment_code, emission_point_code, sequential, access_key, issue_date, issuer,
    buyer_id_type, buyer_id, buyer_name, buyer_address, buyer_email,
    subtotal, total_discount, tax_total, tip, total, payment_code, totals_by_rate,
    keep_until, created_by, modifies_invoice_id, modified_number, modified_issue_date, reason)
  values (
    v_inv.order_id, v_inv.customer_id, v_inv.legal_entity_id, v_point.id, v_inv.environment, '04',
    v_inv.establishment_code, v_point.code, v_point.next_sequential, v_key, v_today, v_issuer,
    v_inv.buyer_id_type, v_inv.buyer_id, v_inv.buyer_name, v_inv.buyer_address, v_inv.buyer_email,
    v_subtotal, 0, v_taxsum, 0, v_subtotal + v_taxsum, v_inv.payment_code,
    (select coalesce(jsonb_agg(value order by key), '[]'::jsonb) from jsonb_each(v_rates)),
    case when v_inv.environment = 2 then v_today + interval '7 years' end, auth.uid(),
    v_inv.id,
    v_inv.establishment_code || '-' || v_inv.emission_point_code || '-' || lpad(v_inv.sequential::text, 9, '0'),
    v_inv.issue_date, v_reason)
  returning id into v_id;
  insert into public.electronic_invoice_lines (invoice_id, line_no, main_code, description, quantity,
    unit_price, discount, subtotal, tax_code, rate_code, rate, tax_base, tax_value, order_item_id, modifies_line_no)
  select v_id, (x->>'n')::int, x->>'main_code', x->>'description', (x->>'quantity')::numeric,
         (x->>'unit_price')::numeric, 0, (x->>'base')::numeric, x->>'tax_code', x->>'rate_code',
         (x->>'rate')::numeric, (x->>'base')::numeric, (x->>'tax')::numeric,
         public.try_uuid(x->>'order_item_id'), (x->>'line_no')::int
    from jsonb_array_elements(v_lines) x;

  -- La solicitud queda emitida; una nota por todo lo que quedaba cierra
  -- también las demás solicitudes abiertas de la factura.
  update public.credit_note_requests
     set status = 'emitida', credit_note_id = v_id, decided_at = now(), decided_by = auth.uid()
   where status = 'pendiente'
     and (id = v_req.id or (v_req.lines is null and invoice_id = v_inv.id));
  perform public.log_audit('sri.credit_note_prepared', 'electronic_invoice', v_id::text,
    jsonb_build_object('number', v_number, 'modifies', v_inv.id, 'environment', v_inv.environment,
                       'total', v_subtotal + v_taxsum, 'partial', v_req.lines is not null));
  -- 3.2: sale al SRI en el acto, como la factura del cobro; si pg_net o Vault
  -- fallan, el reloj de respaldo la manda en menos de un minuto.
  begin
    perform public.sri_dispatch_now(v_id);
  exception when others then
    raise warning 'envío inmediato de la nota de crédito % falló: % / %', v_id, sqlstate, sqlerrm;
  end;
  return jsonb_build_object('ok', true, 'invoice_id', v_id, 'access_key', v_key, 'number', v_number,
    'total', v_subtotal + v_taxsum);
end $$;

revoke all on function public.issue_credit_note(jsonb) from public, anon;
grant execute on function public.issue_credit_note(jsonb) to authenticated;
comment on function public.issue_credit_note(jsonb) is
  'H27/3.2/P6b: emite una nota de crédito de una factura autorizada con datos: por solicitud (request_id; un plato quitado acredita solo sus líneas) o, solo el dueño (F-168, D-g), por factura (invoice_id; todo lo que queda). Varias por factura, sin pasar su total (trg_credit_note_sum_guard). Sale al SRI en el acto.';
