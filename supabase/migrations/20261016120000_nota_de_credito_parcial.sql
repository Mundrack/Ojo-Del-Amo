-- =====================================================================
-- P6b · La nota de crédito parcial
-- =====================================================================
-- Desde P6a (PR #117) quitar un plato de un pedido con factura con los
-- datos del cliente se bloqueaba: faltaba la nota de crédito parcial
-- (docs/39 §9). Ahora:
-- 1. Cada línea de la factura sabe de qué plato del pedido es
--    (electronic_invoice_lines.order_item_id; lo llena prepare_invoice desde
--    order_tax_lines). Las facturas de antes no lo saben: en ellas quitar un
--    plato sigue bloqueado.
-- 2. Una factura admite varias notas de crédito: en vez del índice de una
--    sola, un disparador impide que la suma de las notas pase la factura
--    (sin la propina, que la nota no lleva).
-- 3. Quitar un plato (order_remove_item, al autorizarse) deja una solicitud
--    «item_removed» con sus líneas y su monto.
-- 4. issue_credit_note v3 emite por solicitud: solo esas líneas, con sus
--    totales; sin solicitud o con una de cancelación, todo lo que quede sin
--    acreditar. Lo último de cada línea va exacto, sin redondeos sumados.
-- 5. Cancelar o reembolsar después de una nota parcial pide una nota por lo
--    que queda; reactivar el pedido solo descarta esa, no las de los platos.
-- La contabilidad ya restaba todas las notas autorizadas (acct_order_target).
-- Idempotente.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Esquema
-- ---------------------------------------------------------------------
alter table public.electronic_invoice_lines
  add column if not exists order_item_id uuid references public.order_items(id) on delete set null;
alter table public.electronic_invoice_lines add column if not exists modifies_line_no int;
create index if not exists electronic_invoice_lines_order_item_idx
  on public.electronic_invoice_lines (order_item_id) where order_item_id is not null;
comment on column public.electronic_invoice_lines.order_item_id is
  'P6b: el plato del pedido de esta línea (null en el envío y en las facturas anteriores a P6b).';
comment on column public.electronic_invoice_lines.modifies_line_no is
  'P6b: en una nota de crédito, la línea de la factura que acredita.';

alter table public.credit_note_requests add column if not exists amount numeric(12, 2);
alter table public.credit_note_requests add column if not exists lines jsonb;
alter table public.credit_note_requests
  add column if not exists refund_request_id uuid references public.refund_requests(id) on delete set null;
alter table public.credit_note_requests drop constraint if exists credit_note_requests_cause_check;
alter table public.credit_note_requests add constraint credit_note_requests_cause_check
  check (cause in ('cancelada', 'reembolsada', 'item_removed'));
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'credit_note_requests_lines_check') then
    alter table public.credit_note_requests add constraint credit_note_requests_lines_check
      check ((cause = 'item_removed') = (lines is not null)
             and (lines is null or (jsonb_typeof(lines) = 'array' and jsonb_array_length(lines) between 1 and 50))
             and (amount is null or amount >= 0));
  end if;
end $$;
comment on column public.credit_note_requests.lines is
  'P6b: lo que acredita una solicitud «item_removed»: [{order_item_id, quantity}]. Null = todo lo que queda.';

-- Varias notas por factura (una por cada plato quitado y otra por lo que
-- quede): el disparador de abajo cuida la suma. Sigue habiendo una sola
-- solicitud abierta de cancelación o reembolso por factura.
drop index if exists public.electronic_invoices_one_credit_note_uidx;
drop index if exists public.credit_note_requests_open_uidx;
create unique index if not exists credit_note_requests_open_full_uidx
  on public.credit_note_requests (invoice_id)
  where status in ('pendiente', 'bloqueada') and lines is null;

create or replace function public.credit_note_sum_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_cap  numeric;
  v_used numeric;
begin
  if new.doc_type <> '04' or new.modifies_invoice_id is null then
    return new;
  end if;
  select subtotal + tax_total into v_cap from public.electronic_invoices
   where id = new.modifies_invoice_id for update;
  select coalesce(sum(total), 0) into v_used from public.electronic_invoices
   where modifies_invoice_id = new.modifies_invoice_id and doc_type = '04'
     and status not in ('no_autorizada', 'anulada');
  if v_used + new.total > v_cap + 0.005 then
    raise exception 'Las notas de crédito de esa factura sumarían % y la factura es de %: no se acredita más de lo facturado.',
      v_used + new.total, v_cap using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke all on function public.credit_note_sum_guard() from public, anon, authenticated;
drop trigger if exists trg_credit_note_sum_guard on public.electronic_invoices;
create trigger trg_credit_note_sum_guard
  before insert on public.electronic_invoices
  for each row execute function public.credit_note_sum_guard();

-- ---------------------------------------------------------------------
-- 2. Las líneas de la factura con su plato
-- ---------------------------------------------------------------------
-- order_tax_lines devuelve una columna más (cambia su forma: se recrea).
drop function if exists public.order_tax_lines(uuid, date);
create function public.order_tax_lines(p_order uuid, p_on date)
returns table (line_no int, kind text, main_code text, description text, quantity numeric, unit_price numeric,
               rate_code text, rate numeric, base numeric, tax numeric, order_item_id uuid)
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_order   public.orders%rowtype;
  v_entity  public.legal_entities%rowtype;
  v_cfg     public.sri_issuer_settings%rowtype;
  v_item    record;
  v_tax     record;
  v_tourism boolean;
  v_n       int := 0;
begin
  select * into v_order from public.orders where id = p_order;
  if not found then
    return;
  end if;
  select le.* into v_entity from public.branches b join public.legal_entities le on le.id = b.legal_entity_id
   where b.id = coalesce(v_order.branch_id, public.default_branch_id());
  select * into v_cfg from public.sri_issuer_settings where legal_entity_id = v_entity.id;
  v_tourism := coalesce(v_cfg.tourism_registry and (v_cfg.luaf_until is null or v_cfg.luaf_until >= p_on), false);
  for v_item in
    select oi.id as item_id, oi.quantity::numeric as qty, oi.subtotal, oi.name, oi.variant_label, oi.modifiers_label,
           coalesce(mi.sri_code, left(replace(mi.id::text, '-', ''), 25), 'ITEM') as code,
           coalesce(mi.tax_category, 'general') as category
      from public.order_items oi left join public.menu_items mi on mi.id = oi.menu_item_id
     where oi.order_id = p_order
       -- P5: la cortesía no se factura (va a 0 y no es una venta).
       and oi.line_kind = 'normal'
     order by oi.created_at, oi.id
  loop
    select * into v_tax from public.sri_tax_rate(v_item.category, p_on, v_entity.regime, v_tourism);
    v_n := v_n + 1;
    line_no := v_n;
    kind := 'item';
    -- P6b: de qué plato es la línea (la nota de crédito parcial la busca así).
    order_item_id := v_item.item_id;
    main_code := v_item.code;
    -- H28: los cambios de ingredientes también van en la descripción de la línea.
    description := left(v_item.name || coalesce(' · ' || nullif(v_item.variant_label, ''), '')
                        || coalesce(' · ' || nullif(v_item.modifiers_label, ''), ''), 300);
    quantity := greatest(v_item.qty, 1);
    unit_price := round(v_item.subtotal / quantity / (1 + v_tax.rate / 100), 6);
    rate_code := v_tax.code;
    rate := v_tax.rate;
    base := round(quantity * unit_price, 2);
    tax := round(base * v_tax.rate / 100, 2);
    return next;
  end loop;
  -- El envío (DR22) es un servicio con IVA general.
  if coalesce(v_order.delivery_fee, 0) > 0 then
    select * into v_tax from public.sri_tax_rate('general', p_on, v_entity.regime, false);
    v_n := v_n + 1;
    line_no := v_n;
    kind := 'delivery';
    order_item_id := null;
    main_code := 'ENVIO';
    description := 'Servicio de entrega a domicilio';
    quantity := 1;
    unit_price := round(v_order.delivery_fee / (1 + v_tax.rate / 100), 6);
    rate_code := v_tax.code;
    rate := v_tax.rate;
    base := round(unit_price, 2);
    tax := round(base * v_tax.rate / 100, 2);
    return next;
  end if;
end $$;
revoke all on function public.order_tax_lines(uuid, date) from public, anon, authenticated;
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
  v_l        record;
  v_subtotal numeric := 0;
  v_taxsum   numeric := 0;
  v_tip      numeric := 0;
  v_rates    jsonb := '{}'::jsonb;
begin
  -- H26: también la factura automática del cobro (orders_auto_invoice
  -- marca la transacción con ojo.invoice_auto; un cliente no puede fijarla
  -- por la API). 3.1: y quien tiene «enviar facturas» sin cobrar ni caja.
  if not public.is_admin() and coalesce(current_setting('ojo.invoice_auto', true), '') <> '1'
     and not public.invoice_send_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño o quien envía facturas prepara facturas.');
  end if;
  if not public.is_module_enabled('module_facturacion') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'La facturación electrónica está apagada (Configuración → Módulos).');
  end if;
  -- El pedido se bloquea antes de mirarlo, como en confirm_payment y
  -- revert_payment (revisión de P2, P2-08): si alguien revierte el cobro a la
  -- vez, una de las dos espera a la otra. Así nunca queda un pedido pendiente
  -- con factura (la reversión ve la factura y responde has_invoice, o esta ve
  -- el pedido pendiente y responde invalid_state). En el cobro, el pedido ya
  -- está bloqueado por la misma transacción.
  select * into v_order from public.orders where id = p_order for update;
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

  -- Líneas (docs/22 §3.9): las de order_tax_lines; los totales son la suma
  -- exacta de las líneas.
  for v_l in select * from public.order_tax_lines(p_order, v_today) loop
    if v_l.rate is null then
      raise exception 'No hay una tarifa de IVA vigente el %: revísala en Configuración → Facturación.',
        to_char(v_today, 'DD/MM/YYYY') using errcode = 'P0001';
    end if;
    insert into public.electronic_invoice_lines (invoice_id, line_no, main_code, description, quantity,
      unit_price, subtotal, rate_code, rate, tax_base, tax_value, order_item_id)
    values (v_id, v_l.line_no, v_l.main_code, v_l.description, v_l.quantity, v_l.unit_price, v_l.base,
            v_l.rate_code, v_l.rate, v_l.base, v_l.tax, v_l.order_item_id);
    v_line := v_l.line_no;
    v_subtotal := v_subtotal + v_l.base;
    v_taxsum := v_taxsum + v_l.tax;
    v_rates := jsonb_set(v_rates, array[v_l.rate_code], jsonb_build_object(
      'code', v_l.rate_code, 'rate', v_l.rate,
      'base', coalesce((v_rates->v_l.rate_code->>'base')::numeric, 0) + v_l.base,
      'value', coalesce((v_rates->v_l.rate_code->>'value')::numeric, 0) + v_l.tax));
  end loop;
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

-- ---------------------------------------------------------------------
-- 3. Quitar un plato de un pedido con factura con datos
-- ---------------------------------------------------------------------
create or replace function public.order_removal_blocker(p_order public.orders)
returns text
language sql stable security definer
set search_path = public
as $$
  select case
    when exists (select 1 from public.electronic_invoices i
                  where i.order_id = p_order.id and i.doc_type = '01'
                    and i.status in ('pendiente', 'firmada', 'recibida', 'devuelta')) then
      'La factura de este pedido todavía no está autorizada por el SRI: espera a que la autorice para quitar un plato.'
    -- P6b: con datos del cliente se pide la nota de crédito parcial; solo las
    -- facturas de antes de P6b no saben de qué plato es cada línea.
    when exists (select 1 from public.electronic_invoices i
                   join public.electronic_invoice_lines l on l.invoice_id = i.id
                  where i.order_id = p_order.id and i.doc_type = '01' and i.status = 'autorizada'
                    and i.buyer_id_type <> '07' and l.main_code <> 'ENVIO' and l.order_item_id is null) then
      'La factura de este pedido es anterior a la nota de crédito parcial: no se sabe qué línea es cada plato. Cancela el pedido con su devolución.'
  end;
$$;
revoke all on function public.order_removal_blocker(public.orders) from public, anon, authenticated;
comment on function public.order_removal_blocker(public.orders) is
  'P6a/P6b: por qué no se puede quitar un plato de un pedido por su factura (sin autorizar, o con datos del cliente y anterior a P6b); null si se puede. Con datos, al quitarlo se pide la nota de crédito parcial; a consumidor final, lo devuelto es pérdida (F-24).';
create or replace function public.order_remove_item(p_order public.orders, p_req public.refund_requests)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_line     public.order_items%rowtype;
  v_started  boolean := public.order_kitchen_started(p_order);
  v_needs    jsonb;
  v_consumed jsonb := p_order.stock_consumed;
  v_ids      uuid[];
  v_take     numeric;
  v_r        jsonb;
  v_waste    boolean := false;
  k          text;
  v          numeric;
  v_inv      public.electronic_invoices%rowtype;
begin
  select * into v_line from public.order_items where id = p_req.order_item_id for update;
  select coalesce(jsonb_object_agg(n.inventory_item_id, n.needed), '{}'::jsonb) into v_needs
    from public.order_line_stock_needs(v_line.id, p_req.quantity) n;
  if v_consumed is not null and p_order.stock_restored_at is null then
    select array_agg(e.key::uuid order by e.key::uuid) into v_ids from jsonb_each(v_needs) e;
    perform 1 from public.inventory_items where id = any(coalesce(v_ids, '{}'::uuid[])) order by id for update;
    for k, v in select e.key, (e.value #>> '{}')::numeric from jsonb_each(v_needs) e order by e.key::uuid loop
      -- Solo lo que el pedido de verdad descontó.
      v_take := least(v, coalesce((v_consumed->>k)::numeric, 0));
      continue when v_take <= 0;
      if v_started then
        v_r := public.inventory_apply(k::uuid, 'devolucion', v_take,
                                      (select i.avg_cost from public.inventory_items i where i.id = k::uuid),
                                      p_order.id, null, 'Plato quitado', now());
        if coalesce(v_r->>'ok', 'false') = 'true' then
          v_r := public.inventory_apply(k::uuid, 'merma', -v_take, null, p_order.id, null,
                                        'Merma: plato quitado ya preparado', now());
          v_waste := true;
        end if;
      else
        v_r := public.inventory_apply(k::uuid, 'devolucion', v_take, null, p_order.id, null, 'Plato quitado', now());
      end if;
      v_consumed := jsonb_set(v_consumed, array[k],
                              to_jsonb(round(coalesce((v_consumed->>k)::numeric, 0) - v_take, 3)));
    end loop;
  end if;

  if v_line.quantity - p_req.quantity > 0 then
    update public.order_items
       set quantity = quantity - p_req.quantity,
           subtotal = round(unit_price * (quantity - p_req.quantity), 2)
     where id = v_line.id;
  else
    update public.order_items set line_kind = 'quitada', subtotal = 0 where id = v_line.id;
  end if;
  update public.orders
     set subtotal = subtotal - p_req.amount, total = total - p_req.amount,
         stock_consumed = v_consumed
   where id = p_order.id;
  insert into public.order_adjustments (tenant_id, order_id, order_item_id, kind, item_snapshot, quantity, cost,
                                        amount, refund_request_id, reason_code, note, authorized_by, status,
                                        closed_at)
  values (p_req.tenant_id, p_order.id, v_line.id, 'removal',
          jsonb_build_object('menu_item_id', v_line.menu_item_id, 'name', v_line.name,
                             'variant_label', v_line.variant_label, 'modifiers_label', v_line.modifiers_label,
                             'unit_price', v_line.unit_price, 'quantity', v_line.quantity),
          p_req.quantity, 0, p_req.amount, p_req.id, p_req.reason_code, p_req.note, auth.uid(), 'aplicado', now());
  insert into public.order_events (order_id, event, actor, note, reason_code, total, payment_method)
  values (p_order.id, 'ajuste', auth.uid(),
          left(format('Quitado %s× %s (devolución de %s)', p_req.quantity, v_line.name, p_req.amount)
               || coalesce(': ' || p_req.note, ''), 300),
          p_req.reason_code, p_req.amount, p_order.payment_method::text);
  -- P6b: con factura con los datos del cliente, lo quitado pide su nota de
  -- crédito parcial (Gerencia → Facturación la emite).
  select * into v_inv from public.electronic_invoices
   where order_id = p_order.id and doc_type = '01' and status = 'autorizada' and buyer_id_type <> '07'
   order by created_at desc limit 1;
  if found then
    insert into public.credit_note_requests (tenant_id, invoice_id, order_id, cause, status, note, amount, lines,
                                             refund_request_id)
    values (v_inv.tenant_id, v_inv.id, p_order.id, 'item_removed', 'pendiente',
            left(format('Quitado %s× %s', p_req.quantity, v_line.name), 300), p_req.amount,
            jsonb_build_array(jsonb_build_object('order_item_id', v_line.id, 'quantity', p_req.quantity)),
            p_req.id);
  end if;
  return jsonb_build_object('ok', true, 'waste', v_waste, 'credit_note_requested', v_inv.id is not null);
end $$;
revoke all on function public.order_remove_item(public.orders, public.refund_requests) from public, anon, authenticated;

-- Cancelar o reembolsar después de una nota parcial pide una por lo que
-- queda; reactivar descarta solo esa (las de los platos quitados siguen).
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
     where order_id = new.id and status in ('pendiente', 'bloqueada') and lines is null;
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
     or (select coalesce(sum(n.total), 0) from public.electronic_invoices n
          where n.modifies_invoice_id = v_inv.id and n.doc_type = '04'
            and n.status not in ('no_autorizada', 'anulada')) >= v_inv.subtotal + v_inv.tax_total - 0.005
     or exists (select 1 from public.credit_note_requests
                 where invoice_id = v_inv.id and status in ('pendiente', 'bloqueada') and lines is null) then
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

-- ---------------------------------------------------------------------
-- 4. issue_credit_note v3: por solicitud, con sus líneas
-- ---------------------------------------------------------------------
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
  -- sin ella, por factura y por todo lo que quede.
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
  'H27/3.2/P6b: emite una nota de crédito de una factura autorizada con datos: por solicitud (request_id; un plato quitado acredita solo sus líneas) o por factura (invoice_id; todo lo que queda). Varias por factura, sin pasar su total (trg_credit_note_sum_guard). Sale al SRI en el acto.';

-- ---------------------------------------------------------------------
-- 5. Gerencia → Facturación: el monto y lo que acredita cada solicitud
-- ---------------------------------------------------------------------
create or replace function public.invoices_list(p jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  c_page      constant int := 50;
  c_q_max     constant int := 100;
  c_attempts  constant int := 10;
  c_tz        constant text := 'America/Guayaquil';
  v_tenant    uuid := public.current_tenant_id();
  v_group     text := coalesce(nullif(p->>'group', ''), 'por_enviar');
  v_from      date := public.try_date(p->>'from');
  v_to        date := public.try_date(p->>'to');
  v_q         text := nullif(btrim(coalesce(p->>'q', '')), '');
  v_like      text;
  v_env       int := public.try_int(p->>'environment');
  v_cursor    text := nullif(p->>'cursor', '');
  v_cur_at    timestamptz;
  v_cur_id    uuid;
  v_statuses  text[];
  v_rows      jsonb;
  v_counts    jsonb;
  v_next      text;
begin
  -- La pestaña la abren «ver facturas» y «enviar al SRI»: quien envía tiene
  -- que ver qué falta (invoice_send_allowed ya excluye a quien cobra).
  if not (public.is_admin() or public.has_tenant_permission('invoices.view')
          or public.invoice_send_allowed()) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para ver las facturas.');
  end if;
  -- Validar antes de usar (regla B12): lo que no se entiende se rechaza.
  if v_group not in ('por_enviar', 'enviadas', 'autorizadas', 'rechazadas', 'sin_comprobante', 'notas')
     or (nullif(p->>'from', '') is not null and v_from is null)
     or (nullif(p->>'to', '') is not null and v_to is null)
     or (v_from is not null and v_to is not null and v_from > v_to)
     or (nullif(p->>'environment', '') is not null and coalesce(v_env, 0) not in (1, 2))
     or char_length(coalesce(v_q, '')) > c_q_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa los filtros.');
  end if;
  if v_cursor is not null then
    v_cur_at := public.try_timestamptz(split_part(v_cursor, '_', 1));
    v_cur_id := public.try_uuid(split_part(v_cursor, '_', 2));
    if v_cur_at is null or v_cur_id is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa los filtros.');
    end if;
  end if;
  -- La búsqueda es literal: % y _ no son comodines.
  v_like := case when v_q is null then null
                 else '%' || replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_') || '%' end;
  v_statuses := case v_group
    when 'por_enviar' then array['pendiente', 'firmada']
    when 'enviadas' then array['recibida']
    when 'autorizadas' then array['autorizada', 'anulada']
    when 'rechazadas' then array['devuelta', 'no_autorizada']
  end;

  -- Conteos por grupo, con los mismos filtros (menos el grupo y el cursor).
  with inv as (
    select ei.status
      from public.electronic_invoices ei
     where ei.tenant_id = v_tenant
       and (v_from is null or ei.issue_date >= v_from)
       and (v_to is null or ei.issue_date <= v_to)
       and (v_env is null or ei.environment = v_env)
       and (v_like is null or ei.buyer_name ilike v_like
            or (ei.establishment_code || '-' || ei.emission_point_code || '-'
                || lpad(ei.sequential::text, 9, '0')) like v_like)
  )
  select jsonb_build_object(
    'por_enviar', (select count(*) from inv where status in ('pendiente', 'firmada')),
    'enviadas', (select count(*) from inv where status = 'recibida'),
    'autorizadas', (select count(*) from inv where status in ('autorizada', 'anulada')),
    'rechazadas', (select count(*) from inv where status in ('devuelta', 'no_autorizada')),
    'sin_comprobante', (
      select count(*) from public.uninvoiced_sales u join public.orders o on o.id = u.order_id
       where u.tenant_id = v_tenant and u.resolved_at is null
         and (v_from is null or (u.first_failed_at at time zone c_tz)::date >= v_from)
         and (v_to is null or (u.first_failed_at at time zone c_tz)::date <= v_to)
         and (v_like is null or o.customer_name ilike v_like or o.billing_name ilike v_like)),
    'notas', (
      select count(*) from public.credit_note_requests r
        join public.electronic_invoices ei on ei.id = r.invoice_id
       where r.tenant_id = v_tenant and r.status in ('pendiente', 'bloqueada')
         and (v_env is null or ei.environment = v_env)
         and (v_from is null or (r.created_at at time zone c_tz)::date >= v_from)
         and (v_to is null or (r.created_at at time zone c_tz)::date <= v_to)
         and (v_like is null or ei.buyer_name ilike v_like)))
  into v_counts;

  if v_statuses is not null then
    with page as (
      select ei.*
        from public.electronic_invoices ei
       where ei.tenant_id = v_tenant
         and ei.status = any (v_statuses)
         and (v_from is null or ei.issue_date >= v_from)
         and (v_to is null or ei.issue_date <= v_to)
         and (v_env is null or ei.environment = v_env)
         and (v_like is null or ei.buyer_name ilike v_like
              or (ei.establishment_code || '-' || ei.emission_point_code || '-'
                  || lpad(ei.sequential::text, 9, '0')) like v_like)
         and (v_cur_at is null or (ei.created_at, ei.id) < (v_cur_at, v_cur_id))
       order by ei.created_at desc, ei.id desc
       limit c_page + 1
    )
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', pg.id,
             'doc_type', pg.doc_type,
             'number', pg.establishment_code || '-' || pg.emission_point_code || '-' || lpad(pg.sequential::text, 9, '0'),
             'issue_date', pg.issue_date,
             'created_at', pg.created_at,
             'status', pg.status,
             'environment', pg.environment,
             'buyer_name', pg.buyer_name,
             'buyer_id_type', pg.buyer_id_type,
             'total', pg.total,
             'order_id', pg.order_id,
             'xml_path', pg.xml_path,
             'ride_path', pg.ride_path,
             'emailed_at', pg.emailed_at,
             'email_note', pg.email_note,
             'sri_messages', pg.sri_messages,
             'next_attempt_at', pg.next_attempt_at,
             'modified_number', pg.modified_number,
             'has_credit_note', exists (select 1 from public.electronic_invoices nc where nc.modifies_invoice_id = pg.id),
             'urgency', public.invoice_urgency('invoice', pg.status,
                          case when pg.status in ('devuelta', 'no_autorizada') then coalesce(pg.rejected_at, pg.created_at)
                               else pg.created_at end),
             'attempts', coalesce((
               select jsonb_agg(jsonb_build_object('at', a.at, 'service', a.service, 'outcome', a.outcome,
                                                   'origin', a.origin) order by a.at desc)
                 from (select * from public.electronic_invoice_attempts x
                        where x.invoice_id = pg.id order by x.at desc limit c_attempts) a), '[]'::jsonb)
           ) order by pg.created_at desc, pg.id desc) filter (where pg.rn <= c_page), '[]'::jsonb),
           max(case when pg.rn = c_page and pg.page_rows > c_page
                    then pg.created_at::text || '_' || pg.id::text end)
      into v_rows, v_next
      from (select page.*, row_number() over (order by page.created_at desc, page.id desc) as rn,
                   count(*) over () as page_rows
              from page) pg;
  elsif v_group = 'sin_comprobante' then
    with page as (
      select u.*, o.total, o.created_at as order_at, o.customer_name, o.billing_type, o.billing_id,
             o.billing_name, o.billing_email, o.billing_address, o.order_type, b.name as branch_name
        from public.uninvoiced_sales u
        join public.orders o on o.id = u.order_id
        left join public.branches b on b.id = u.branch_id
       where u.tenant_id = v_tenant and u.resolved_at is null
         and (v_from is null or (u.first_failed_at at time zone c_tz)::date >= v_from)
         and (v_to is null or (u.first_failed_at at time zone c_tz)::date <= v_to)
         and (v_like is null or o.customer_name ilike v_like or o.billing_name ilike v_like)
         and (v_cur_at is null or (u.first_failed_at, u.order_id) < (v_cur_at, v_cur_id))
       order by u.first_failed_at desc, u.order_id desc
       limit c_page + 1
    )
    select coalesce(jsonb_agg(jsonb_build_object(
             'order_id', pg.order_id,
             'order_at', pg.order_at,
             'first_failed_at', pg.first_failed_at,
             'last_attempt_at', pg.last_attempt_at,
             'attempts', pg.attempts,
             'error', pg.error,
             'message', pg.message,
             'total', pg.total,
             'order_type', pg.order_type,
             'customer_name', pg.customer_name,
             'branch_name', pg.branch_name,
             'billing', jsonb_build_object('type', pg.billing_type, 'id', pg.billing_id, 'name', pg.billing_name,
                                           'email', pg.billing_email, 'address', pg.billing_address),
             'urgency', public.invoice_urgency('uninvoiced', null, pg.first_failed_at)
           ) order by pg.first_failed_at desc, pg.order_id desc) filter (where pg.rn <= c_page), '[]'::jsonb),
           max(case when pg.rn = c_page and pg.page_rows > c_page
                    then pg.first_failed_at::text || '_' || pg.order_id::text end)
      into v_rows, v_next
      from (select page.*, row_number() over (order by page.first_failed_at desc, page.order_id desc) as rn,
                   count(*) over () as page_rows
              from page) pg;
  else
    with page as (
      select r.*, ei.establishment_code, ei.emission_point_code, ei.sequential, ei.buyer_name,
             ei.buyer_id_type, ei.total, ei.status as invoice_status, ei.environment
        from public.credit_note_requests r
        join public.electronic_invoices ei on ei.id = r.invoice_id
       where r.tenant_id = v_tenant and r.status in ('pendiente', 'bloqueada')
         and (v_env is null or ei.environment = v_env)
         and (v_from is null or (r.created_at at time zone c_tz)::date >= v_from)
         and (v_to is null or (r.created_at at time zone c_tz)::date <= v_to)
         and (v_like is null or ei.buyer_name ilike v_like)
         and (v_cur_at is null or (r.created_at, r.id) < (v_cur_at, v_cur_id))
       order by r.created_at desc, r.id desc
       limit c_page + 1
    )
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', pg.id,
             'cause', pg.cause,
             'status', pg.status,
             'note', pg.note,
             'amount', pg.amount,
             'created_at', pg.created_at,
             'invoice', jsonb_build_object(
               'id', pg.invoice_id,
               'number', pg.establishment_code || '-' || pg.emission_point_code || '-' || lpad(pg.sequential::text, 9, '0'),
               'buyer_name', pg.buyer_name,
               'buyer_id_type', pg.buyer_id_type,
               'total', pg.total,
               'status', pg.invoice_status,
               'environment', pg.environment),
             'urgency', public.invoice_urgency('request', pg.status, pg.created_at)
           ) order by pg.created_at desc, pg.id desc) filter (where pg.rn <= c_page), '[]'::jsonb),
           max(case when pg.rn = c_page and pg.page_rows > c_page
                    then pg.created_at::text || '_' || pg.id::text end)
      into v_rows, v_next
      from (select page.*, row_number() over (order by page.created_at desc, page.id desc) as rn,
                   count(*) over () as page_rows
              from page) pg;
  end if;

  return jsonb_build_object('ok', true, 'group', v_group, 'rows', v_rows, 'next_cursor', v_next,
    'counts', v_counts);
end $$;
comment on function public.invoices_list(jsonb) is
  '3.2: la lista de Gerencia → Facturación por grupo, con filtros (fechas, búsqueda, ambiente), de 50 en 50, conteos por grupo, la urgencia y los últimos intentos; P6b: el monto de cada solicitud de nota de crédito. El dueño, invoices.view o quien puede enviar al SRI (invoice_send_allowed).';
revoke all on function public.invoices_list(jsonb) from public, anon;
grant execute on function public.invoices_list(jsonb) to authenticated;
