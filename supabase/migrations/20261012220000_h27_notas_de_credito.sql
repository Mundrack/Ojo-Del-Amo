-- =====================================================================
-- H27 · SRI-3, segunda parte: notas de crédito 1.1.0 (codDoc 04,
-- docs/22 §2.7 y §5.3).
--
--   · cuando un pedido facturado se cancela o pasa a «reembolsada», queda
--     una solicitud de nota de crédito para que el dueño la revise
--     (credit_note_requests); el número y la clave de acceso se toman
--     recién al emitirla, así una solicitud descartada no deja huecos;
--   · issue_credit_note: el dueño la emite por el total de una factura
--     autorizada, con su motivo. Copia las líneas y las tarifas de la
--     factura (también la del 8 %) y usa la numeración 04 de la misma caja;
--   · una factura a consumidor final no admite nota de crédito desde 2026
--     (docs/22 §2.4): la solicitud queda «bloqueada» con la explicación y
--     la función la rechaza;
--   · si el pedido se reactiva (o se revierte el reembolso), su solicitud
--     abierta se descarta sola;
--   · la propina no entra: el esquema 1.1.0 de la nota de crédito no tiene
--     ese campo; su devolución va por fuera del comprobante;
--   · la nota de crédito vive en electronic_invoices (doc_type 04) y sigue
--     el mismo camino que la factura: cola, firma, SRI, RIDE y correo.
-- Idempotente y no destructiva (order_id deja de ser único para todo
-- comprobante: sigue siendo único para las facturas).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) La nota de crédito en electronic_invoices
-- ---------------------------------------------------------------------
alter table public.electronic_invoices add column if not exists modifies_invoice_id uuid
  references public.electronic_invoices(id) on delete set null;
-- Copias congeladas de la factura que modifica (la factura puede purgarse antes).
alter table public.electronic_invoices add column if not exists modified_number text
  check (modified_number is null or modified_number ~ '^[0-9]{3}-[0-9]{3}-[0-9]{9}$');
alter table public.electronic_invoices add column if not exists modified_issue_date date;
alter table public.electronic_invoices add column if not exists reason text
  check (reason is null or char_length(reason) between 3 and 300);

alter table public.electronic_invoices drop constraint if exists electronic_invoices_credit_note_check;
alter table public.electronic_invoices add constraint electronic_invoices_credit_note_check
  check (doc_type = '01'
         or (modified_number is not null and modified_issue_date is not null and reason is not null));

-- Un pedido tiene una sola factura, pero también puede tener su nota de crédito.
alter table public.electronic_invoices drop constraint if exists electronic_invoices_order_id_key;
create unique index if not exists electronic_invoices_order_invoice_uidx
  on public.electronic_invoices (order_id) where doc_type = '01';
create index if not exists electronic_invoices_order_idx on public.electronic_invoices (order_id);
-- Una nota de crédito por factura (por el total).
create unique index if not exists electronic_invoices_one_credit_note_uidx
  on public.electronic_invoices (modifies_invoice_id) where doc_type = '04';

-- ---------------------------------------------------------------------
-- 2) Las solicitudes que el dueño revisa
-- ---------------------------------------------------------------------
create table if not exists public.credit_note_requests (
  id             uuid primary key default gen_random_uuid(),
  tenant_id      uuid not null default public.current_tenant_id()
                 references public.tenants(id) on delete cascade,
  invoice_id     uuid not null references public.electronic_invoices(id) on delete cascade,
  order_id       uuid references public.orders(id) on delete set null,
  cause          text not null check (cause in ('cancelada', 'reembolsada')),
  status         text not null default 'pendiente'
                 check (status in ('pendiente', 'bloqueada', 'emitida', 'descartada')),
  note           text check (note is null or char_length(note) <= 300),
  credit_note_id uuid references public.electronic_invoices(id) on delete set null,
  created_at     timestamptz not null default now(),
  decided_at     timestamptz,
  decided_by     uuid
);
-- Una sola solicitud abierta por factura.
create unique index if not exists credit_note_requests_open_uidx
  on public.credit_note_requests (invoice_id) where status in ('pendiente', 'bloqueada');

alter table public.credit_note_requests enable row level security;
revoke all on public.credit_note_requests from anon;
revoke insert, update, delete, truncate on public.credit_note_requests from authenticated;
drop policy if exists credit_note_requests_admin_select on public.credit_note_requests;
create policy credit_note_requests_admin_select on public.credit_note_requests
  for select to authenticated using ((select public.is_admin()));

-- ---------------------------------------------------------------------
-- 3) Al cancelar o reembolsar un pedido facturado, su solicitud
-- ---------------------------------------------------------------------
create or replace function public.orders_credit_note_request()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_cause text;
  v_inv   public.electronic_invoices%rowtype;
begin
  -- Un pedido cancelado puede reactivarse (y un reembolso, revertirse): su
  -- solicitud abierta ya no corresponde.
  if new.status <> 'cancelada' and new.payment_status <> 'reembolsada'
     and (old.status = 'cancelada' or old.payment_status = 'reembolsada') then
    update public.credit_note_requests
       set status = 'descartada', decided_at = now(),
           note = left(coalesce(note || ' ', '') || 'El pedido se reactivó.', 300)
     where order_id = new.id and status in ('pendiente', 'bloqueada');
    return null;
  end if;
  if new.status = 'cancelada' and old.status <> 'cancelada' then
    v_cause := 'cancelada';
  elsif new.payment_status = 'reembolsada' and old.payment_status <> 'reembolsada' then
    v_cause := 'reembolsada';
  else
    return null;
  end if;
  select * into v_inv from public.electronic_invoices
   where order_id = new.id and doc_type = '01' and status <> 'anulada';
  if not found
     or exists (select 1 from public.electronic_invoices where modifies_invoice_id = v_inv.id)
     or exists (select 1 from public.credit_note_requests
                 where invoice_id = v_inv.id and status in ('pendiente', 'bloqueada')) then
    return null;
  end if;
  insert into public.credit_note_requests (tenant_id, invoice_id, order_id, cause, status, note)
  values (v_inv.tenant_id, v_inv.id, new.id, v_cause,
          case when v_inv.buyer_id_type = '07' then 'bloqueada' else 'pendiente' end,
          case when v_inv.buyer_id_type = '07' then
            'La factura fue a consumidor final: desde 2026 no admite nota de crédito (SRI). '
            || 'La devolución se registra solo en el pedido.' end);
  return null;
end $$;
revoke all on function public.orders_credit_note_request() from public, anon, authenticated;
drop trigger if exists trg_orders_credit_note_request on public.orders;
create trigger trg_orders_credit_note_request
  after update of status, payment_status on public.orders
  for each row execute function public.orders_credit_note_request();

-- ---------------------------------------------------------------------
-- 4) Los datos del emisor a la fecha (los mismos campos que congela
--    prepare_invoice), para un comprobante nuevo.
-- ---------------------------------------------------------------------
create or replace function public.sri_issuer_snapshot(p_entity uuid, p_establishment uuid)
returns jsonb
language sql stable
set search_path = public
as $$
  select jsonb_build_object(
    'ruc', le.ruc, 'legal_name', le.legal_name, 'trade_name', s.trade_name,
    'head_office_address', s.head_office_address, 'establishment_address', e.address,
    'keeps_books', le.keeps_books, 'regime', le.regime,
    'rimpe_legend', public.sri_rimpe_legend(le.regime),
    'special_taxpayer', s.special_taxpayer, 'withholding_agent', s.withholding_agent,
    'provider_ruc', s.provider_ruc)
    from public.legal_entities le
    join public.sri_issuer_settings s on s.legal_entity_id = le.id
    join public.sri_establishments e on e.id = p_establishment
   where le.id = p_entity;
$$;
revoke all on function public.sri_issuer_snapshot(uuid, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 5) Emitir la nota de crédito (el dueño): por el total de una factura
--    autorizada, con su motivo. Queda «pendiente» para el envío.
-- ---------------------------------------------------------------------
create or replace function public.issue_credit_note(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_invoice uuid := public.try_uuid(p->>'invoice_id');
  -- El motivo va en una sola línea (el XSD no admite saltos).
  v_reason  text := nullif(btrim(regexp_replace(coalesce(p->>'reason', ''), '\s+', ' ', 'g')), '');
  v_inv     public.electronic_invoices%rowtype;
  v_point   public.sri_emission_points%rowtype;
  v_today   date := (now() at time zone 'America/Guayaquil')::date;
  v_issuer  jsonb;
  v_key48   text;
  v_key     text;
  v_id      uuid;
  v_number  text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño emite notas de crédito.');
  end if;
  if not public.is_module_enabled('module_facturacion') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'La facturación electrónica está apagada (Configuración → Módulos).');
  end if;
  if v_reason is null or char_length(v_reason) not between 3 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe el motivo de la nota de crédito (de 3 a 300 caracteres).');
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
  if exists (select 1 from public.electronic_invoices where modifies_invoice_id = v_inv.id) then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Esa factura ya tiene nota de crédito.');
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
    v_inv.subtotal, v_inv.total_discount, v_inv.tax_total, 0, v_inv.subtotal + v_inv.tax_total,
    v_inv.payment_code, v_inv.totals_by_rate,
    case when v_inv.environment = 2 then v_today + interval '7 years' end, auth.uid(),
    v_inv.id,
    v_inv.establishment_code || '-' || v_inv.emission_point_code || '-' || lpad(v_inv.sequential::text, 9, '0'),
    v_inv.issue_date, v_reason)
  returning id into v_id;
  -- Las mismas líneas y tarifas de la factura (también la del 8 %).
  insert into public.electronic_invoice_lines (invoice_id, line_no, main_code, description, quantity,
    unit_price, discount, subtotal, tax_code, rate_code, rate, tax_base, tax_value)
  select v_id, line_no, main_code, description, quantity, unit_price, discount, subtotal,
         tax_code, rate_code, rate, tax_base, tax_value
    from public.electronic_invoice_lines where invoice_id = v_inv.id;

  update public.credit_note_requests
     set status = 'emitida', credit_note_id = v_id, decided_at = now(), decided_by = auth.uid()
   where invoice_id = v_inv.id and status = 'pendiente';
  perform public.log_audit('sri.credit_note_prepared', 'electronic_invoice', v_id::text,
    jsonb_build_object('number', v_number, 'modifies', v_inv.id, 'environment', v_inv.environment));
  return jsonb_build_object('ok', true, 'invoice_id', v_id, 'access_key', v_key, 'number', v_number,
    'total', v_inv.subtotal + v_inv.tax_total);
exception when unique_violation then
  return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Esa factura ya tiene nota de crédito.');
end $$;
revoke all on function public.issue_credit_note(jsonb) from public, anon;
grant execute on function public.issue_credit_note(jsonb) to authenticated;

-- Descartar una solicitud (por ejemplo, la bloqueada de consumidor final, ya leída).
create or replace function public.dismiss_credit_note_request(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño revisa las notas de crédito.');
  end if;
  update public.credit_note_requests
     set status = 'descartada', decided_at = now(), decided_by = auth.uid()
   where id = p_id and status in ('pendiente', 'bloqueada') and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa solicitud ya no está abierta.');
  end if;
  perform public.log_audit('sri.credit_note_dismissed', 'credit_note_request', p_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.dismiss_credit_note_request(uuid) from public, anon;
grant execute on function public.dismiss_credit_note_request(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 6) invoice_for_signing · versión H26 + H27 + notas de crédito
-- ---------------------------------------------------------------------
create or replace function public.invoice_for_signing(p_invoice uuid)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object(
    'id', i.id, 'legal_entity_id', i.legal_entity_id, 'status', i.status, 'attempts', i.attempts,
    'environment', i.environment, 'doc_type', i.doc_type, 'access_key', i.access_key,
    'establishment_code', i.establishment_code, 'emission_point_code', i.emission_point_code,
    'sequential', i.sequential, 'issue_date', i.issue_date, 'issuer', i.issuer,
    'buyer_id_type', i.buyer_id_type, 'buyer_id', i.buyer_id, 'buyer_name', i.buyer_name,
    'buyer_address', i.buyer_address, 'buyer_email', i.buyer_email,
    'subtotal', i.subtotal, 'total_discount', i.total_discount, 'tip', i.tip, 'total', i.total,
    'payment_code', i.payment_code, 'totals_by_rate', i.totals_by_rate,
    'modified_number', i.modified_number, 'modified_issue_date', i.modified_issue_date,
    'reason', i.reason,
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
