-- =====================================================================
-- G16b · Contabilidad, los asientos automáticos (DR35, D41; docs/36).
--
-- Lo que pasó en el negocio se vuelve asiento en BORRADOR, que contabilidad
-- aprueba (G16a): las ventas cobradas, la caja (movimientos y diferencias
-- del cierre), las compras del restaurante, los gastos fijos del mes, el
-- costo de los motorizados, la nómina cerrada (G12) y las salidas y las
-- utilidades (G13).
--   · Un solo motor para todos los orígenes: lo que debería haber menos lo
--     ya aprobado. Lo pendiente (en borrador) se recalcula siempre; un
--     cambio después de aprobar (un reembolso, otra forma de pago, un pedido
--     borrado) nace como asiento nuevo el día del cambio, y lo aprobado
--     nunca se toca (B14).
--   · Los asientos usan roles, no códigos (cada negocio asigna su cuenta).
--   · El IVA de una venta sale de la misma función que la factura
--     (order_tax_lines, regla C2); con una factura autorizada, de la factura.
--   · La caja sigue la misma regla que cash_expected: con todo aprobado, la
--     cuenta Caja es lo contado.
--   · El hogar nunca entra (E5); los datos personales tampoco.
--   · Simular un mes no escribe nada (acct_preview).
--   · Estados financieros, conciliaciones y el cierre del ejercicio.
-- Sin fecha de inicio de los libros, no se genera nada. Idempotente.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) El IVA por línea de un pedido: una sola regla (C2) para la factura y
--    para la contabilidad (docs/22 §3.9, DR26). Precio sin IVA con 6
--    decimales, base e IVA por línea a 2; el envío es una línea con la
--    tarifa general.
-- ---------------------------------------------------------------------
create or replace function public.order_tax_lines(p_order uuid, p_on date)
returns table (line_no int, kind text, main_code text, description text, quantity numeric, unit_price numeric,
               rate_code text, rate numeric, base numeric, tax numeric)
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
    select oi.quantity::numeric as qty, oi.subtotal, oi.name, oi.variant_label,
           coalesce(mi.sri_code, left(replace(mi.id::text, '-', ''), 25), 'ITEM') as code,
           coalesce(mi.tax_category, 'general') as category
      from public.order_items oi left join public.menu_items mi on mi.id = oi.menu_item_id
     where oi.order_id = p_order
     order by oi.created_at, oi.id
  loop
    select * into v_tax from public.sri_tax_rate(v_item.category, p_on, v_entity.regime, v_tourism);
    v_n := v_n + 1;
    line_no := v_n;
    kind := 'item';
    main_code := v_item.code;
    description := left(v_item.name || coalesce(' · ' || nullif(v_item.variant_label, ''), ''), 300);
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

-- prepare_invoice · versión H25 + H26 + G16b: las líneas salen de
-- order_tax_lines (la misma regla que los libros). Sin una tarifa vigente
-- para la fecha, no se factura (antes fallaba con un error de la base).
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

  -- Líneas (docs/22 §3.9): las de order_tax_lines; los totales son la suma
  -- exacta de las líneas.
  for v_l in select * from public.order_tax_lines(p_order, v_today) loop
    if v_l.rate is null then
      raise exception 'No hay una tarifa de IVA vigente el %: revísala en Configuración → Facturación.',
        to_char(v_today, 'DD/MM/YYYY') using errcode = 'P0001';
    end if;
    insert into public.electronic_invoice_lines (invoice_id, line_no, main_code, description, quantity,
      unit_price, subtotal, rate_code, rate, tax_base, tax_value)
    values (v_id, v_l.line_no, v_l.main_code, v_l.description, v_l.quantity, v_l.unit_price, v_l.base,
            v_l.rate_code, v_l.rate, v_l.base, v_l.tax);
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
-- 2) El gasto de un rango de días (el gemelo SQL de amountOnDay de
--    lib/finance-pure.ts, sumado y redondeado a 2; la prueba gemela de
--    Vitest los mantiene iguales).
-- ---------------------------------------------------------------------
create or replace function public.expense_amount_between(p_expense uuid, p_from date, p_to date)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select coalesce(round(sum(
    case
      when d.day < e.start_date or (e.end_date is not null and d.day > e.end_date) then 0
      when e.frequency = 'unico' then case when d.day = e.start_date then e.amount else 0 end
      -- Con día de cobro (mensual o anual): todo ese día (o el último del mes
      -- si es más corto); el anual, además, en el mes de su inicio.
      when e.bill_day is not null and e.bill_day > 0 and e.frequency in ('mensual', 'anual') then
        case when extract(day from d.day)::int
                    = least(e.bill_day::int,
                            extract(day from (date_trunc('month', d.day) + interval '1 month - 1 day'))::int)
                  and (e.frequency = 'mensual' or extract(month from d.day) = extract(month from e.start_date))
             then e.amount else 0 end
      -- Sin día de cobro: prorrateo por los días reales del periodo.
      when e.frequency = 'semanal' then e.amount / 7
      when e.frequency = 'mensual'
        then e.amount / extract(day from (date_trunc('month', d.day) + interval '1 month - 1 day'))
      when e.frequency = 'anual'
        then e.amount / case when (extract(year from d.day)::int % 4 = 0 and extract(year from d.day)::int % 100 <> 0)
                                  or extract(year from d.day)::int % 400 = 0 then 366 else 365 end
      else 0
    end), 2), 0)
    from public.expenses e
    cross join lateral (select g::date as day from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g) d
   where e.id = p_expense and p_from <= p_to;
$$;
revoke all on function public.expense_amount_between(uuid, date, date) from public, anon, authenticated;
-- ---------------------------------------------------------------------
-- 3) El motor: de un origen (un pedido, un movimiento de caja, una
--    nómina…) a su asiento en borrador
-- ---------------------------------------------------------------------
-- Un origen describe lo que DEBERÍA haber en los libros (su «objetivo"):
--   {entity, branch, family, group, memo, date, change_date, state, lines}
-- con líneas {key, branch_id, register_id, amt} (amt > 0 al debe, < 0 al
-- haber). key es el rol del sistema o «account:<id>» si contabilidad lo
-- clasificó. El motor compara con lo ya APROBADO de ese origen y deja la
-- diferencia en un borrador; lo pendiente se recalcula siempre.

-- El primer día abierto desde una fecha (y desde el inicio de los libros):
-- un cambio de un mes ya cerrado va al primer mes abierto.
create or replace function public.acct_first_open_day(p_entity uuid, p_day date)
returns date
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_day  date := greatest(p_day, coalesce((select start_date from public.accounting_settings
                                            where tenant_id = public.current_tenant_id()), p_day));
  v_last date;
begin
  select max(period) into v_last from public.accounting_periods
   where legal_entity_id = p_entity and status = 'closed';
  if v_last is not null and v_day < (v_last + interval '1 month')::date then
    v_day := (v_last + interval '1 month')::date;
  end if;
  return v_day;
end $$;
revoke all on function public.acct_first_open_day(uuid, date) from public, anon, authenticated;

-- El borrador automático de una clave (por ejemplo, las ventas de un día y
-- una sucursal), bloqueado; si no hay, uno nuevo. Uno aprobado no se toca:
-- lo que llegue después va a otro borrador con la misma clave.
create or replace function public.acct_upsert_auto_entry(p_entity uuid, p_family text, p_key text, p_date date,
                                                         p_branch uuid, p_memo text)
returns uuid
language plpgsql security definer
set search_path = public
as $$
declare
  v_id uuid;
begin
  select id into v_id from public.journal_entries
   where legal_entity_id = p_entity and family = p_family and auto_key = p_key and status = 'draft'
   for update;
  if v_id is null then
    insert into public.journal_entries (tenant_id, legal_entity_id, entry_date, family, origin, auto_key, branch_id,
                                        memo, created_by)
    values (public.current_tenant_id(), p_entity, p_date, p_family, 'auto', left(p_key, 120), p_branch,
            left(p_memo, 300), null)
    returning id into v_id;
  end if;
  return v_id;
end $$;
revoke all on function public.acct_upsert_auto_entry(uuid, text, text, date, uuid, text) from public, anon, authenticated;

-- Las líneas de un borrador automático: la suma de sus orígenes, por clave,
-- sucursal, caja y lado (debe y haber aparte: una devolución no se esconde
-- dentro de las ventas del día). Sin orígenes, el borrador se borra.
create or replace function public.acct_rebuild_entry_lines(p_entry uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_e public.journal_entries%rowtype;
begin
  select * into v_e from public.journal_entries where id = p_entry for update;
  if v_e.id is null or v_e.status <> 'draft' or v_e.origin <> 'auto' then
    return;
  end if;
  if not exists (select 1 from public.journal_source_postings where entry_id = p_entry) then
    delete from public.journal_entries where id = p_entry;
    return;
  end if;
  delete from public.journal_lines where entry_id = p_entry;
  insert into public.journal_lines (tenant_id, entry_id, line_no, account_id, role, debit, credit, branch_id,
                                    cash_register_id)
  select v_e.tenant_id, p_entry,
         row_number() over (order by case x.side when 'D' then 0 else 1 end, coalesce(r.sort_order, 999), a.code,
                                     x.branch_id, x.register_id)::smallint,
         a.id, case when x.key like 'account:%' then null else x.key end,
         case when x.side = 'D' then x.amount else 0 end, case when x.side = 'C' then x.amount else 0 end,
         x.branch_id, x.register_id
    from (select l->>'key' as key, public.try_uuid(nullif(l->>'branch_id', '')) as branch_id,
                 public.try_uuid(nullif(l->>'register_id', '')) as register_id,
                 case when coalesce((l->>'debit')::numeric, 0) > 0 then 'D' else 'C' end as side,
                 sum(coalesce((l->>'debit')::numeric, 0) + coalesce((l->>'credit')::numeric, 0)) as amount
            from public.journal_source_postings sp cross join jsonb_array_elements(sp.lines) l
           where sp.entry_id = p_entry
           group by 1, 2, 3, 4) x
    left join public.ledger_roles r on r.key = x.key
    join public.ledger_accounts a
      on a.id = case when x.key like 'account:%' then public.try_uuid(substr(x.key, 9))
                     else (select m.account_id from public.ledger_role_accounts m
                            where m.tenant_id = v_e.tenant_id and m.role = x.key) end
   where x.amount > 0;
  -- Los avisos de sus orígenes (sin datos personales), sin repetir.
  update public.journal_entries set warnings = coalesce((
           select jsonb_agg(w) from (select distinct w from public.journal_source_postings sp
                                       cross join jsonb_array_elements(coalesce(sp.state->'warnings', '[]'::jsonb)) w
                                      where sp.entry_id = p_entry limit 20) x), '[]'::jsonb)
   where id = p_entry;
end $$;
revoke all on function public.acct_rebuild_entry_lines(uuid) from public, anon, authenticated;

-- La diferencia entre lo que debería haber y lo ya aprobado de un origen en
-- un RUC, y su revisión en el borrador que toca: el día del origen si nunca
-- se aprobó nada; si no, el día del cambio (o el primero abierto). Si lo
-- pendiente ya es igual, no se toca (mismos ids). Devuelve el resultado
-- ('synced' o 'unchanged') y los borradores tocados: sus líneas las arma
-- quien llama (acct_sync_one al momento; acct_generate_core una sola vez
-- por borrador al final de la corrida, no por cada origen).
drop function if exists public.acct_sync_source(uuid, text, text, jsonb, jsonb);
create or replace function public.acct_sync_source(p_entity uuid, p_type text, p_id text, p_t jsonb, p_lines jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_today   date := (now() at time zone 'America/Guayaquil')::date;
  v_delta   jsonb;
  v_posted  boolean;
  v_date    date;
  v_entry   uuid;
  v_branch  uuid;
  v_same    boolean;
  v_rev     int;
  v_touched uuid[] := '{}';
  v_p       record;
begin
  with tgt as (
    select l->>'key' as key, coalesce(l->>'branch_id', '') as branch_id, coalesce(l->>'register_id', '') as register_id,
           sum((l->>'amt')::numeric) as amt
      from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) l
     group by 1, 2, 3),
  pst as (
    select l->>'key' as key, coalesce(l->>'branch_id', '') as branch_id, coalesce(l->>'register_id', '') as register_id,
           sum(coalesce((l->>'debit')::numeric, 0) - coalesce((l->>'credit')::numeric, 0)) as amt
      from public.journal_source_postings sp
      join public.journal_entries e on e.id = sp.entry_id and e.status = 'posted'
      cross join jsonb_array_elements(sp.lines) l
     where sp.legal_entity_id = p_entity and sp.source_type = p_type and sp.source_id = p_id
     group by 1, 2, 3),
  d as (
    select coalesce(t.key, p.key) as key, coalesce(t.branch_id, p.branch_id) as branch_id,
           coalesce(t.register_id, p.register_id) as register_id,
           coalesce(t.amt, 0) - coalesce(p.amt, 0) as amt
      from tgt t full join pst p
        on p.key = t.key and p.branch_id = t.branch_id and p.register_id = t.register_id)
  select coalesce(jsonb_agg(jsonb_build_object('key', d.key, 'branch_id', nullif(d.branch_id, ''),
                                               'register_id', nullif(d.register_id, ''),
                                               'debit', greatest(d.amt, 0), 'credit', greatest(-d.amt, 0))
                            order by d.key, d.branch_id, d.register_id), '[]'::jsonb)
    into v_delta
    from d where d.amt <> 0;

  if v_delta <> '[]'::jsonb then
    select exists (select 1 from public.journal_source_postings sp
                    join public.journal_entries e on e.id = sp.entry_id and e.status = 'posted'
                   where sp.legal_entity_id = p_entity and sp.source_type = p_type and sp.source_id = p_id)
      into v_posted;
    -- Un cambio después de aprobar lleva la fecha del cambio (un reembolso es
    -- otro hecho); una reclasificación, la del hecho original (si su mes
    -- sigue abierto): corrige cómo se registró, no cuándo pasó.
    v_date := public.acct_first_open_day(p_entity,
                case when v_posted then coalesce(public.try_date(p_t->>'change_date'), public.try_date(p_t->>'date'), v_today)
                     else coalesce(public.try_date(p_t->>'date'), v_today) end);
    v_branch := case when exists (select 1 from public.branches b
                                   where b.id = public.try_uuid(p_t->>'branch') and b.legal_entity_id = p_entity)
                     then public.try_uuid(p_t->>'branch') end;
    v_entry := public.acct_upsert_auto_entry(p_entity, p_t->>'family', (p_t->>'group') || ':' || v_date, v_date,
                 v_branch, replace(coalesce(p_t->>'memo', 'Asiento automático del {date}'), '{date}',
                                   to_char(v_date, 'DD/MM/YYYY')));
    -- ¿Lo pendiente ya es esto mismo? Entonces no se toca nada.
    select count(*) = 1 and bool_and(sp.entry_id = v_entry and sp.lines = v_delta and sp.effective_date = v_date)
      into v_same
      from public.journal_source_postings sp join public.journal_entries e on e.id = sp.entry_id
     where sp.legal_entity_id = p_entity and sp.source_type = p_type and sp.source_id = p_id and e.status = 'draft';
    if coalesce(v_same, false) then
      -- Solo cambió lo que se dice del origen (sus avisos): se actualiza sin rehacer cifras.
      update public.journal_source_postings sp
         set state = coalesce(p_t->'state', '{}'::jsonb)
                     || jsonb_build_object('family', p_t->>'family', 'group', p_t->>'group', 'memo', p_t->>'memo',
                                           'branch', p_t->>'branch')
       where sp.legal_entity_id = p_entity and sp.source_type = p_type and sp.source_id = p_id
         and sp.entry_id = v_entry
         and coalesce(sp.state->'warnings', '[]'::jsonb) is distinct from coalesce(p_t->'state'->'warnings', '[]'::jsonb);
      if found then
        v_touched := v_touched || v_entry;
      end if;
      return jsonb_build_object('result', 'unchanged', 'touched', to_jsonb(v_touched));
    end if;
  end if;
  -- Lo pendiente se rehace siempre.
  for v_p in select sp.id, sp.entry_id from public.journal_source_postings sp
               join public.journal_entries e on e.id = sp.entry_id and e.status = 'draft'
              where sp.legal_entity_id = p_entity and sp.source_type = p_type and sp.source_id = p_id
              for update of e loop
    v_touched := v_touched || v_p.entry_id;
    delete from public.journal_source_postings where id = v_p.id;
  end loop;
  if v_delta = '[]'::jsonb then
    return jsonb_build_object('result', case when cardinality(v_touched) = 0 then 'unchanged' else 'synced' end,
                              'touched', to_jsonb(v_touched));
  end if;
  select coalesce(max(revision), 0) + 1 into v_rev from public.journal_source_postings
   where legal_entity_id = p_entity and source_type = p_type and source_id = p_id;
  insert into public.journal_source_postings (tenant_id, legal_entity_id, source_type, source_id, revision, entry_id,
                                              effective_date, lines, state)
  values (public.current_tenant_id(), p_entity, p_type, p_id, v_rev, v_entry, v_date, v_delta,
          coalesce(p_t->'state', '{}'::jsonb)
            || jsonb_build_object('family', p_t->>'family', 'group', p_t->>'group', 'memo', p_t->>'memo',
                                  'branch', p_t->>'branch'));
  return jsonb_build_object('result', 'synced', 'touched', to_jsonb(v_touched || v_entry));
end $$;
revoke all on function public.acct_sync_source(uuid, text, text, jsonb, jsonb) from public, anon, authenticated;
-- ---------------------------------------------------------------------
-- 4) Lo que debería haber en los libros, por origen
-- ---------------------------------------------------------------------
-- El rol de los ingresos de una línea de venta: el envío, la tarifa 0 %, no
-- objeto o exenta, y lo demás con tarifa.
create or replace function public.acct_revenue_role(p_kind text, p_rate_code text)
returns text
language sql immutable
set search_path = ''
as $$
  select case when p_kind = 'delivery' then 'delivery_revenue'
              when p_rate_code = '0' then 'sales_revenue_zero'
              when p_rate_code in ('6', '7') then 'sales_revenue_exempt'
              else 'sales_revenue_taxed' end;
$$;
revoke all on function public.acct_revenue_role(text, text) from public, anon, authenticated;

-- Una venta (docs/36 §6). Fecha: el día (Ecuador) del cobro.
--   · Cobrada: al debe lo cobrado en su forma de pago (la caja si el turno
--     la espera, como cash_expected); al haber las ventas por tarifa, el
--     envío y el IVA de order_tax_lines (o de su factura autorizada), y el
--     centavo de redondeo.
--   · Cobrada y cancelada: lo cobrado se debe al cliente.
--   · Reembolsada después de cerrar su turno: la caja ya la contó; la
--     devolución sale por un movimiento de caja (contra «valores por
--     devolver»). Reembolsada antes, o sin turno: nada (la reversión sale
--     de la diferencia con lo aprobado).
create or replace function public.acct_order_target(p_order uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_tolerance constant numeric := 0.05;
  v_o      public.orders%rowtype;
  v_inv    public.electronic_invoices%rowtype;
  v_branch uuid;
  v_bname  text;
  v_entity uuid;
  v_date   date;
  v_code   text;
  v_money  text;
  v_reg    uuid;
  v_lines  jsonb := '[]'::jsonb;
  v_warn   jsonb := '[]'::jsonb;
  v_l      record;
  v_ref    record;
  v_sum    numeric := 0;
  v_tax    numeric := 0;
  v_diff   numeric;
begin
  select * into v_o from public.orders where id = p_order;
  if not found then
    return null;
  end if;
  v_branch := coalesce(v_o.branch_id, public.default_branch_id());
  select b.legal_entity_id, b.name into v_entity, v_bname from public.branches b where b.id = v_branch;
  v_date := (coalesce(v_o.paid_at, v_o.created_at) at time zone 'America/Guayaquil')::date;
  v_code := upper(left(v_o.id::text, 8));
  if v_o.payment_status = 'pagada' then
    v_money := case when v_o.cash_session_id is not null or v_o.payment_method = 'efectivo' then 'cash_on_hand'
                    when v_o.payment_method = 'transferencia' then 'bank'
                    when v_o.payment_method = 'tarjeta' then 'card_receivables'
                    else 'unidentified_receipts' end;
    v_reg := case when v_money = 'cash_on_hand'
                  then (select s.cash_register_id from public.cash_sessions s where s.id = v_o.cash_session_id) end;
    if v_o.cash_session_id is not null and v_o.payment_method <> 'efectivo' then
      v_warn := v_warn || to_jsonb(format(
        'El pedido %s se cobró en efectivo en un turno y después cambió a %s: la caja lo sigue esperando; si el dinero llegó por otro medio, reclasifica la diferencia del cierre.',
        v_code, v_o.payment_method));
    elsif v_money = 'unidentified_receipts' then
      v_warn := v_warn || to_jsonb(format('El pedido %s está cobrado sin forma de pago: queda en «cobros por identificar».', v_code));
    end if;
    v_lines := v_lines || jsonb_build_object('key', v_money, 'branch_id', v_branch, 'register_id', v_reg, 'amt', v_o.total);
    if v_o.status = 'cancelada' then
      v_lines := v_lines || jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_branch, 'amt', -v_o.total);
    else
      -- Con una factura autorizada en producción, sus cifras (los libros = lo declarado).
      select * into v_inv from public.electronic_invoices i
       where i.order_id = p_order and i.doc_type = '01' and i.environment = 2 and i.status = 'autorizada'
       order by i.created_at desc limit 1;
      if v_inv.id is not null then
        for v_l in select l.main_code, l.rate_code, l.tax_base, l.tax_value
                     from public.electronic_invoice_lines l where l.invoice_id = v_inv.id loop
          v_lines := v_lines || jsonb_build_object(
            'key', public.acct_revenue_role(case when v_l.main_code = 'ENVIO' then 'delivery' else 'item' end, v_l.rate_code),
            'branch_id', v_branch, 'amt', -v_l.tax_base);
          v_sum := v_sum + v_l.tax_base;
          v_tax := v_tax + v_l.tax_value;
        end loop;
        if v_inv.tip > 0 then
          v_warn := v_warn || to_jsonb(format(
            'La factura del pedido %s lleva %s de servicio que no está en el total del pedido: revísalo con el contador.',
            v_code, v_inv.tip));
        end if;
      else
        for v_l in select * from public.order_tax_lines(p_order, v_date) loop
          if v_l.rate is null then
            raise exception 'No hay una tarifa de IVA vigente el % para el pedido %.', to_char(v_date, 'DD/MM/YYYY'), v_code
              using errcode = 'P0001';
          end if;
          v_lines := v_lines || jsonb_build_object('key', public.acct_revenue_role(v_l.kind, v_l.rate_code),
                                                   'branch_id', v_branch, 'amt', -v_l.base);
          v_sum := v_sum + v_l.base;
          v_tax := v_tax + v_l.tax;
        end loop;
      end if;
      if v_tax <> 0 then
        v_lines := v_lines || jsonb_build_object('key', 'vat_payable', 'branch_id', v_branch, 'amt', -v_tax);
      end if;
      -- El centavo: lo cobrado menos la suma de las líneas (docs/22 §3.9).
      v_diff := v_o.total - v_sum - v_tax;
      if v_diff <> 0 then
        v_lines := v_lines || jsonb_build_object('key', 'rounding_differences', 'branch_id', v_branch, 'amt', -v_diff);
        if abs(v_diff) > c_tolerance then
          v_warn := v_warn || to_jsonb(format('El pedido %s no cuadra con sus platos por %s: revísalo.', v_code, v_diff));
        end if;
      end if;
    end if;
  elsif v_o.payment_status = 'reembolsada' and v_o.payment_method = 'efectivo' then
    select e.cash_session_id, e.at into v_ref from public.order_events e
     where e.order_id = p_order and e.event = 'pago' and e.to_payment = 'reembolsada'
     order by e.at desc limit 1;
    if v_ref.cash_session_id is not null
       and exists (select 1 from public.cash_sessions s
                    where s.id = v_ref.cash_session_id and s.status = 'closed' and s.closed_at <= v_ref.at) then
      v_reg := (select s.cash_register_id from public.cash_sessions s where s.id = v_ref.cash_session_id);
      v_lines := jsonb_build_array(
        jsonb_build_object('key', 'cash_on_hand', 'branch_id', v_branch, 'register_id', v_reg, 'amt', v_o.total),
        jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_branch, 'amt', -v_o.total));
    end if;
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'sales', 'group', 'sales:' || v_branch,
    'memo', 'Ventas cobradas y cambios del {date} · ' || coalesce(v_bname, ''), 'date', v_date,
    'change_date', (select (max(e.at) at time zone 'America/Guayaquil')::date from public.order_events e
                     where e.order_id = p_order),
    'lines', v_lines,
    'state', jsonb_build_object('code', v_code, 'total', v_o.total, 'method', v_o.payment_method,
                                'payment_status', v_o.payment_status, 'status', v_o.status,
                                'paid_at', v_o.paid_at, 'warnings', v_warn));
end $$;
revoke all on function public.acct_order_target(uuid) from public, anon, authenticated;

-- El costo de un motorizado despachado: gasto contra «motorizados por
-- pagar». Pagarle no es otro asiento: sale por la caja o el banco.
create or replace function public.acct_driver_cost_target(p_order uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_d      public.order_delivery%rowtype;
  v_branch uuid;
  v_bname  text;
  v_entity uuid;
  v_lines  jsonb := '[]'::jsonb;
begin
  select * into v_d from public.order_delivery where order_id = p_order;
  if not found then
    return null;
  end if;
  v_branch := coalesce((select o.branch_id from public.orders o where o.id = p_order), public.default_branch_id());
  select b.legal_entity_id, b.name into v_entity, v_bname from public.branches b where b.id = v_branch;
  if v_d.dispatched_at is not null and coalesce(v_d.driver_cost, 0) > 0 then
    v_lines := jsonb_build_array(
      jsonb_build_object('key', 'delivery_expense', 'branch_id', v_branch, 'amt', v_d.driver_cost),
      jsonb_build_object('key', 'drivers_payable', 'branch_id', v_branch, 'amt', -v_d.driver_cost));
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'delivery', 'group', 'delivery:' || v_branch,
    'memo', 'Envíos a domicilio del {date} · ' || coalesce(v_bname, ''),
    'date', (coalesce(v_d.dispatched_at, v_d.created_at) at time zone 'America/Guayaquil')::date,
    'change_date', (select (max(e.at) at time zone 'America/Guayaquil')::date from public.order_events e
                     where e.order_id = p_order),
    'lines', v_lines,
    'state', jsonb_build_object('code', upper(left(p_order::text, 8)), 'driver_cost', v_d.driver_cost));
end $$;
revoke all on function public.acct_driver_cost_target(uuid) from public, anon, authenticated;
-- La cuenta que contabilidad eligió para un gasto, un movimiento de caja o
-- una compra (o null: va a su rol «por clasificar» o al de siempre).
create or replace function public.acct_source_account(p_type text, p_id uuid)
returns uuid
language sql stable security definer
set search_path = public
as $$
  select account_id from public.journal_source_accounts
   where tenant_id = public.current_tenant_id() and source_type = p_type and source_id = p_id;
$$;
revoke all on function public.acct_source_account(text, uuid) from public, anon, authenticated;

-- Un movimiento de caja (como cash_expected: cuenta si no se rechazó y, si
-- pedía autorización, ya la tiene). La otra cuenta la elige contabilidad;
-- sin elegir, una entrada o una salida van a «movimientos por clasificar»
-- (que impide cerrar el mes) y una devolución a «valores por devolver».
create or replace function public.acct_cash_movement_target(p_id uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_m      public.cash_movements%rowtype;
  v_s      public.cash_sessions%rowtype;
  v_bname  text;
  v_entity uuid;
  v_class  uuid;
  v_other  text;
  v_lines  jsonb := '[]'::jsonb;
  v_warn   jsonb := '[]'::jsonb;
begin
  select * into v_m from public.cash_movements where id = p_id and tenant_id = public.current_tenant_id();
  if not found then
    return null;
  end if;
  select * into v_s from public.cash_sessions where id = v_m.session_id;
  select b.legal_entity_id, b.name into v_entity, v_bname from public.branches b where b.id = v_s.branch_id;
  v_class := public.acct_source_account('cash_movement', p_id);
  v_other := case when v_class is not null then 'account:' || v_class
                  when v_m.kind = 'refund' then 'customer_refunds_payable'
                  else 'cash_unclassified' end;
  if v_m.rejected_at is null and (not v_m.needs_approval or v_m.approved_at is not null) then
    v_lines := case v_m.kind
      when 'in' then jsonb_build_array(
        jsonb_build_object('key', 'cash_on_hand', 'branch_id', v_s.branch_id, 'register_id', v_s.cash_register_id,
                           'amt', v_m.amount),
        jsonb_build_object('key', v_other, 'branch_id', v_s.branch_id, 'amt', -v_m.amount))
      when 'withdrawal' then jsonb_build_array(
        jsonb_build_object('key', 'cash_in_transit', 'branch_id', v_s.branch_id, 'register_id', v_s.cash_register_id,
                           'amt', v_m.amount),
        jsonb_build_object('key', 'cash_on_hand', 'branch_id', v_s.branch_id, 'register_id', v_s.cash_register_id,
                           'amt', -v_m.amount))
      else jsonb_build_array(
        jsonb_build_object('key', v_other, 'branch_id', v_s.branch_id, 'amt', v_m.amount),
        jsonb_build_object('key', 'cash_on_hand', 'branch_id', v_s.branch_id, 'register_id', v_s.cash_register_id,
                           'amt', -v_m.amount)) end;
    if v_class is null and v_m.kind in ('in', 'out') then
      v_warn := to_jsonb(array[format(
        'Un movimiento de caja (%s de %s) está sin clasificar: clasifícalo en Contabilidad → Plan de cuentas.',
        case v_m.kind when 'in' then 'entrada' else 'salida' end, v_m.amount)]);
    end if;
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_s.branch_id, 'family', 'cash', 'group', 'cash:' || v_s.branch_id,
    'memo', 'Caja del {date} · ' || coalesce(v_bname, ''),
    'date', (v_m.created_at at time zone 'America/Guayaquil')::date, 'change_date', null,
    'lines', v_lines,
    'state', jsonb_build_object('kind', v_m.kind, 'amount', v_m.amount, 'session_id', v_m.session_id,
                                'warnings', v_warn));
end $$;
revoke all on function public.acct_cash_movement_target(uuid) from public, anon, authenticated;

-- La diferencia del cierre de un turno (contado menos esperado, cash_close):
-- un faltante es gasto y un sobrante, ingreso. Nunca se cobra a la persona
-- sola (CT art. 44): eso es un descuento de la nómina con reglamento.
create or replace function public.acct_cash_close_target(p_session uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_s      public.cash_sessions%rowtype;
  v_bname  text;
  v_entity uuid;
  v_diff   numeric;
  v_lines  jsonb := '[]'::jsonb;
begin
  select * into v_s from public.cash_sessions where id = p_session and tenant_id = public.current_tenant_id();
  if not found then
    return null;
  end if;
  select b.legal_entity_id, b.name into v_entity, v_bname from public.branches b where b.id = v_s.branch_id;
  v_diff := coalesce(v_s.difference, 0);
  if v_s.status = 'closed' and v_diff < 0 then
    v_lines := jsonb_build_array(
      jsonb_build_object('key', 'cash_shortage', 'branch_id', v_s.branch_id, 'amt', -v_diff),
      jsonb_build_object('key', 'cash_on_hand', 'branch_id', v_s.branch_id, 'register_id', v_s.cash_register_id,
                         'amt', v_diff));
  elsif v_s.status = 'closed' and v_diff > 0 then
    v_lines := jsonb_build_array(
      jsonb_build_object('key', 'cash_on_hand', 'branch_id', v_s.branch_id, 'register_id', v_s.cash_register_id,
                         'amt', v_diff),
      jsonb_build_object('key', 'cash_overage', 'branch_id', v_s.branch_id, 'amt', -v_diff));
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_s.branch_id, 'family', 'cash', 'group', 'cash:' || v_s.branch_id,
    'memo', 'Caja del {date} · ' || coalesce(v_bname, ''),
    'date', (coalesce(v_s.closed_at, v_s.opened_at) at time zone 'America/Guayaquil')::date, 'change_date', null,
    'lines', v_lines,
    'state', jsonb_build_object('expected', v_s.expected_cash, 'counted', v_s.counted_cash, 'difference', v_s.difference));
end $$;
revoke all on function public.acct_cash_close_target(uuid) from public, anon, authenticated;

-- Una compra del restaurante (el hogar nunca entra): al costo (inventario
-- periódico, por defecto) o al inventario (perpetuo, si es de un insumo),
-- contra «compras por conciliar» (el pago sale por la caja o el banco). El
-- método con que se aprobó la primera vez no cambia después.
create or replace function public.acct_purchase_target(p_id uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_p      public.purchases%rowtype;
  v_branch uuid := public.default_branch_id();
  v_entity uuid := (select b.legal_entity_id from public.branches b where b.id = public.default_branch_id());
  v_method text;
  v_class  uuid;
  v_key    text;
  v_lines  jsonb := '[]'::jsonb;
begin
  select * into v_p from public.purchases where id = p_id;
  if not found then
    return null;
  end if;
  v_method := coalesce(
    (select sp.state->>'method' from public.journal_source_postings sp
       join public.journal_entries e on e.id = sp.entry_id and e.status = 'posted'
      where sp.source_type = 'purchase' and sp.source_id = p_id::text order by sp.revision limit 1),
    (select inventory_method from public.accounting_settings where tenant_id = public.current_tenant_id()),
    'periodic');
  v_class := public.acct_source_account('purchase', p_id);
  v_key := case when v_class is not null then 'account:' || v_class
                when v_method = 'perpetual' and v_p.inventory_item_id is not null then 'food_inventory'
                else 'cost_of_sales_food' end;
  if v_p.scope = 'restaurante' and coalesce(v_p.total, 0) > 0 then
    v_lines := jsonb_build_array(
      jsonb_build_object('key', v_key, 'branch_id', v_branch, 'amt', v_p.total),
      jsonb_build_object('key', 'purchases_clearing', 'branch_id', v_branch, 'amt', -v_p.total));
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'purchases', 'group', 'purchases:' || v_branch,
    'memo', 'Compras del restaurante del {date}',
    'date', (v_p.purchased_at at time zone 'America/Guayaquil')::date, 'change_date', null,
    'lines', v_lines,
    'state', jsonb_build_object('item', left(v_p.item_name, 140), 'total', v_p.total, 'method', v_method));
end $$;
revoke all on function public.acct_purchase_target(uuid) from public, anon, authenticated;

-- Un gasto fijo del restaurante en un mes («<id>:AAAA-MM»): lo que le toca
-- del mes desde el inicio de los libros (expense_amount_between), el último
-- día del mes, contra «gastos por pagar». Aprobado, el monto queda
-- congelado (la plantilla es un estimado): solo cambia si se reclasifica.
create or replace function public.acct_expense_target(p_id text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_eid    uuid := public.try_uuid(split_part(p_id, ':', 1));
  v_month  date := public.try_date(split_part(p_id, ':', 2) || '-01');
  v_end    date;
  v_start  date := (select start_date from public.accounting_settings where tenant_id = public.current_tenant_id());
  v_branch uuid := public.default_branch_id();
  v_entity uuid := (select b.legal_entity_id from public.branches b where b.id = public.default_branch_id());
  v_e      public.expenses%rowtype;
  v_posted numeric;
  v_amt    numeric;
  v_class  uuid;
  v_key    text;
  v_lines  jsonb := '[]'::jsonb;
  v_warn   jsonb := '[]'::jsonb;
begin
  if v_eid is null or v_month is null then
    return null;
  end if;
  v_end := (v_month + interval '1 month')::date - 1;
  select * into v_e from public.expenses where id = v_eid;
  select sum(coalesce((l->>'credit')::numeric, 0) - coalesce((l->>'debit')::numeric, 0)) into v_posted
    from public.journal_source_postings sp
    join public.journal_entries e on e.id = sp.entry_id and e.status = 'posted'
    cross join jsonb_array_elements(sp.lines) l
   where sp.source_type = 'expense' and sp.source_id = p_id and l->>'key' = 'expenses_payable';
  if v_e.id is null and v_posted is null then
    return null;
  end if;
  v_amt := case when coalesce(v_posted, 0) <> 0 then v_posted
                when v_e.id is not null and v_e.scope = 'restaurante'
                  then public.expense_amount_between(v_eid, greatest(v_month, coalesce(v_start, v_month)), v_end)
                else 0 end;
  v_class := public.acct_source_account('expense', v_eid);
  v_key := case when v_class is not null then 'account:' || v_class else 'expense_unclassified' end;
  if v_amt > 0 then
    v_lines := jsonb_build_array(
      jsonb_build_object('key', v_key, 'branch_id', v_branch, 'amt', v_amt),
      jsonb_build_object('key', 'expenses_payable', 'branch_id', v_branch, 'amt', -v_amt));
    if v_class is null then
      v_warn := to_jsonb(array['Hay gastos fijos sin clasificar: clasifícalos en Contabilidad → Plan de cuentas.']);
    end if;
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'expenses', 'group', 'expenses:' || v_branch,
    'memo', 'Gastos fijos del restaurante al {date}', 'date', v_end, 'change_date', null,
    'lines', v_lines,
    'state', jsonb_build_object('month', to_char(v_month, 'YYYY-MM'), 'amount', v_amt,
                                'frequency', v_e.frequency, 'warnings', v_warn));
end $$;
revoke all on function public.acct_expense_target(text) from public, anon, authenticated;
-- Una nómina cerrada (G12) de un RUC («<nómina>:<RUC>»), el último día del
-- mes, con líneas por sucursal. El gasto es el costo del empleador de cada
-- rol (employer_cost); lo que se debe va a sus pasivos. El décimo del mes
-- es gasto siempre: si se acumula, va a su provisión; si se paga el
-- acumulado, sale de la provisión lo ya provisionado. Cada rol tiene que
-- cuadrar al centavo: si no, G12 cambió y el asiento no se arma.
create or replace function public.acct_payroll_target(p_id text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_year_months constant int := 12;
  v_run    public.payroll_runs%rowtype;
  v_entity uuid := public.try_uuid(split_part(p_id, ':', 2));
  v_date   date;
  v_s      record;
  v_d13    numeric;
  v_d14    numeric;
  v_fr     numeric;
  v_emp    numeric;
  v_check  numeric;
  v_slips  int := 0;
  v_cost   numeric := 0;
  v_lines  jsonb := '[]'::jsonb;
  v_warn   jsonb := '[]'::jsonb;
  v_prior  boolean := false;
begin
  select * into v_run from public.payroll_runs
   where id = public.try_uuid(split_part(p_id, ':', 1)) and tenant_id = public.current_tenant_id();
  if v_run.id is null or v_entity is null then
    return null;
  end if;
  v_date := (v_run.period + interval '1 month')::date - 1;
  if v_run.status = 'closed' then
    for v_s in
      select s.id, s.branch_id, s.gross, s.net, s.employer_cost,
             coalesce(sum(l.amount) filter (where l.concept = 'iess_employer'), 0) as iess_e,
             coalesce(sum(l.amount) filter (where l.concept = 'iece'), 0) as iece,
             coalesce(sum(l.amount) filter (where l.concept = 'secap'), 0) as secap,
             coalesce(sum(l.amount) filter (where l.concept = 'vacation_provision'), 0) as vac,
             coalesce(sum(l.amount) filter (where l.concept = 'reserve_fund_monthly'), 0) as rf_m,
             coalesce(sum(l.amount) filter (where l.concept = 'reserve_fund_iess'), 0) as rf_iess,
             coalesce(sum(l.amount) filter (where l.concept = 'd13_monthly'), 0) as d13_m,
             coalesce(sum(l.amount) filter (where l.concept = 'd13_provision'), 0) as d13_prov,
             coalesce(sum(l.amount) filter (where l.concept = 'd13_accumulated'), 0) as d13_acc,
             coalesce(sum(l.amount) filter (where l.concept = 'd14_monthly'), 0) as d14_m,
             coalesce(sum(l.amount) filter (where l.concept = 'd14_provision'), 0) as d14_prov,
             coalesce(sum(l.amount) filter (where l.concept = 'd14_accumulated'), 0) as d14_acc,
             coalesce(sum(l.amount) filter (where l.concept = 'decimos_prior'), 0) as prior,
             coalesce(sum(l.amount) filter (where l.concept = 'iess_personal'), 0) as iess_p,
             coalesce(sum(l.amount) filter (where l.concept = 'income_tax'), 0) as ir,
             coalesce(sum(l.amount) filter (where l.concept = 'advance'), 0) as adv,
             coalesce(sum(l.amount) filter (where l.concept = 'discount'), 0) as disc,
             coalesce(sum(l.amount) filter (where l.concept = 'fine'), 0) as fine,
             coalesce(sum(l.amount) filter (where l.concept = 'shortfall'), 0) as short
        from public.payroll_slips s
        left join public.payroll_lines l on l.slip_id = s.id
       where s.run_id = v_run.id
         and coalesce(public.try_uuid(s.snapshot->>'legal_entity_id'),
                      (select b.legal_entity_id from public.branches b where b.id = s.branch_id)) = v_entity
       group by s.id, s.branch_id, s.gross, s.net, s.employer_cost
    loop
      v_slips := v_slips + 1;
      v_cost := v_cost + v_s.employer_cost;
      -- El décimo tercero del mes: el pagado o provisionado, o (el mes del
      -- pago del acumulado) la doceava parte de lo ganado, como en G12.
      v_d13 := case when v_s.d13_m > 0 then v_s.d13_m when v_s.d13_prov > 0 then v_s.d13_prov
                    else round(v_s.gross / c_year_months, 2) end;
      v_fr := v_s.rf_m + v_s.rf_iess;
      v_emp := v_s.iess_e + v_s.iece + v_s.secap + v_s.vac;
      -- El décimo cuarto del mes: lo que queda del costo del empleador; si
      -- G12 lo escribió (mensual o provisionado), tiene que ser ese mismo.
      v_d14 := v_s.employer_cost - v_s.gross - v_emp - v_d13 - v_fr;
      if (v_s.d14_m > 0 and v_d14 <> v_s.d14_m) or (v_s.d14_prov > 0 and v_d14 <> v_s.d14_prov) then
        raise exception 'La nómina de % no cuadra con su costo del empleador en un rol: revisa G12 antes de pasarla a los libros.',
          to_char(v_run.period, 'MM/YYYY') using errcode = 'P0001';
      end if;
      v_check := (v_s.gross + v_s.iess_e + v_s.iece + v_s.secap + v_d13 + v_d14 + v_fr + v_s.vac)
               - (v_s.net + v_s.iess_p + v_s.iess_e + v_s.iece + v_s.secap + v_s.rf_iess + v_s.ir + v_s.adv
                  + v_s.disc + v_s.fine + v_s.short + v_s.vac)
               + (v_s.d13_m + v_s.d13_acc - v_d13 + v_s.prior) + (v_s.d14_m + v_s.d14_acc - v_d14);
      if v_d14 < 0 or v_check <> 0 then
        raise exception 'La nómina de % no cuadra en un rol (diferencia %): revisa G12 antes de pasarla a los libros.',
          to_char(v_run.period, 'MM/YYYY'), v_check using errcode = 'P0001';
      end if;
      v_lines := v_lines || jsonb_build_array(
        jsonb_build_object('key', 'payroll_salaries', 'branch_id', v_s.branch_id, 'amt', v_s.gross),
        jsonb_build_object('key', 'payroll_employer_iess', 'branch_id', v_s.branch_id, 'amt', v_s.iess_e),
        jsonb_build_object('key', 'payroll_iece_secap', 'branch_id', v_s.branch_id, 'amt', v_s.iece + v_s.secap),
        jsonb_build_object('key', 'payroll_d13', 'branch_id', v_s.branch_id, 'amt', v_d13),
        jsonb_build_object('key', 'payroll_d14', 'branch_id', v_s.branch_id, 'amt', v_d14),
        jsonb_build_object('key', 'payroll_reserve_fund', 'branch_id', v_s.branch_id, 'amt', v_fr),
        jsonb_build_object('key', 'payroll_vacation', 'branch_id', v_s.branch_id, 'amt', v_s.vac),
        jsonb_build_object('key', 'salaries_payable', 'branch_id', v_s.branch_id, 'amt', -v_s.net),
        jsonb_build_object('key', 'iess_payable', 'branch_id', v_s.branch_id,
                           'amt', -(v_s.iess_p + v_s.iess_e + v_s.iece + v_s.secap + v_s.rf_iess)),
        jsonb_build_object('key', 'ir_withholding_payable', 'branch_id', v_s.branch_id, 'amt', -v_s.ir),
        jsonb_build_object('key', 'employee_advances', 'branch_id', v_s.branch_id, 'amt', -v_s.adv),
        jsonb_build_object('key', 'payroll_other_payable', 'branch_id', v_s.branch_id, 'amt', -v_s.disc),
        jsonb_build_object('key', 'other_income_fines', 'branch_id', v_s.branch_id, 'amt', -v_s.fine),
        jsonb_build_object('key', 'cash_shortage', 'branch_id', v_s.branch_id, 'amt', -v_s.short),
        jsonb_build_object('key', 'vacation_provision', 'branch_id', v_s.branch_id, 'amt', -v_s.vac),
        jsonb_build_object('key', 'd13_payable', 'branch_id', v_s.branch_id,
                           'amt', v_s.d13_m + v_s.d13_acc - v_d13 + v_s.prior),
        jsonb_build_object('key', 'd14_payable', 'branch_id', v_s.branch_id, 'amt', v_s.d14_m + v_s.d14_acc - v_d14));
      if v_s.prior > 0 and not v_prior then
        v_prior := true;
        v_warn := v_warn || to_jsonb(
          'Incluye décimos de meses previos al sistema: van contra la provisión del décimo tercero; el contador decide si corresponden al décimo cuarto o al gasto.'::text);
      end if;
    end loop;
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', null, 'family', 'payroll', 'group', 'payroll:' || v_run.id,
    'memo', format('Nómina de %s', to_char(v_run.period, 'MM/YYYY')), 'date', v_date, 'change_date', null,
    'lines', (select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements(v_lines) x
               where (x->>'amt')::numeric <> 0),
    'state', jsonb_build_object('period', to_char(v_run.period, 'YYYY-MM'), 'slips', v_slips, 'employer_cost', v_cost,
                                'warnings', v_warn));
end $$;
revoke all on function public.acct_payroll_target(text) from public, anon, authenticated;

-- Una salida aprobada o pagada (G13), el día de la salida: lo provisionado
-- (décimos acumulados y vacaciones) sale de sus provisiones; el desahucio y
-- las indemnizaciones son gasto; lo neto se debe a la persona. Sin nombres.
create or replace function public.acct_termination_target(p_id uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_t      public.employee_terminations%rowtype;
  v_entity uuid;
  v_branch uuid;
  v_sum    record;
  v_lines  jsonb := '[]'::jsonb;
begin
  select * into v_t from public.employee_terminations where id = p_id and tenant_id = public.current_tenant_id();
  if not found then
    return null;
  end if;
  v_branch := public.employee_branch_on(v_t.employee_id, v_t.terminated_on);
  v_entity := coalesce(public.try_uuid(v_t.snapshot->>'legal_entity_id'),
                       public.employee_entity_on(v_t.employee_id, v_t.terminated_on));
  if v_t.status in ('approved', 'paid') then
    select coalesce(sum(amount) filter (where concept in ('d13_previous', 'd13_proportional')), 0) as d13,
           coalesce(sum(amount) filter (where concept in ('d14_previous', 'd14_proportional')), 0) as d14,
           coalesce(sum(amount) filter (where concept in ('vacation_unused', 'vacation_proportional')), 0) as vac,
           coalesce(sum(amount) filter (where concept in ('desahucio', 'dismissal_indemnity',
                                                          'ineffective_dismissal_indemnity', 'disability_indemnity',
                                                          'vacation_art74_surcharge')), 0) as sev,
           coalesce(sum(amount) filter (where side = 'income' and concept not in (
             'd13_previous', 'd13_proportional', 'd14_previous', 'd14_proportional', 'vacation_unused',
             'vacation_proportional', 'desahucio', 'dismissal_indemnity', 'ineffective_dismissal_indemnity',
             'disability_indemnity', 'vacation_art74_surcharge')), 0) as other,
           coalesce(sum(amount) filter (where side = 'deduction'), 0) as disc
      into v_sum
      from public.employee_termination_lines where termination_id = p_id;
    if v_sum.d13 + v_sum.d14 + v_sum.vac + v_sum.sev + v_sum.other - v_sum.disc <> v_t.net then
      raise exception 'La liquidación del % no cuadra con su neto: revísala en RRHH antes de pasarla a los libros.',
        to_char(v_t.terminated_on, 'DD/MM/YYYY') using errcode = 'P0001';
    end if;
    v_lines := jsonb_build_array(
      jsonb_build_object('key', 'd13_payable', 'branch_id', v_branch, 'amt', v_sum.d13),
      jsonb_build_object('key', 'd14_payable', 'branch_id', v_branch, 'amt', v_sum.d14),
      jsonb_build_object('key', 'vacation_provision', 'branch_id', v_branch, 'amt', v_sum.vac),
      jsonb_build_object('key', 'severance_expense', 'branch_id', v_branch, 'amt', v_sum.sev),
      jsonb_build_object('key', 'payroll_salaries', 'branch_id', v_branch, 'amt', v_sum.other),
      jsonb_build_object('key', 'payroll_other_payable', 'branch_id', v_branch, 'amt', -v_sum.disc),
      jsonb_build_object('key', 'salaries_payable', 'branch_id', v_branch, 'amt', -v_t.net));
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'payroll', 'group', 'termination:' || p_id,
    'memo', 'Liquidación de una salida del {date}', 'date', v_t.terminated_on, 'change_date', null,
    'lines', (select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements(v_lines) x
               where (x->>'amt')::numeric <> 0),
    'state', jsonb_build_object('terminated_on', v_t.terminated_on, 'cause', v_t.cause, 'net', v_t.net,
                                'warnings', to_jsonb(array[
                                  'Lo provisionado (décimos y vacaciones) sale de sus provisiones: si la provisión no alcanza, el contador ajusta la diferencia.'])));
end $$;
revoke all on function public.acct_termination_target(uuid) from public, anon, authenticated;

-- Las utilidades aprobadas o pagadas de un RUC y un ejercicio (G13): el 15 %
-- y la compensación del salario digno son gasto del ejercicio (al 31 de
-- diciembre) y se deben a las personas.
create or replace function public.acct_profit_sharing_target(p_id uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_r     public.profit_sharing_runs%rowtype;
  v_lines jsonb := '[]'::jsonb;
begin
  select * into v_r from public.profit_sharing_runs where id = p_id and tenant_id = public.current_tenant_id();
  if not found then
    return null;
  end if;
  if v_r.status in ('approved', 'paid') then
    v_lines := jsonb_build_array(
      jsonb_build_object('key', 'profit_sharing_expense', 'amt', v_r.participation_total),
      jsonb_build_object('key', 'dignified_wage_expense', 'amt', v_r.dignified_total),
      jsonb_build_object('key', 'profit_sharing_payable', 'amt', -(v_r.participation_total + v_r.dignified_total)));
  end if;
  return jsonb_build_object('entity', v_r.legal_entity_id, 'branch', null, 'family', 'payroll',
    'group', 'profit_sharing:' || p_id,
    'memo', format('Participación de trabajadores en las utilidades de %s', v_r.fiscal_year),
    'date', make_date(v_r.fiscal_year, 12, 31), 'change_date', null,
    'lines', (select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements(v_lines) x
               where (x->>'amt')::numeric <> 0),
    'state', jsonb_build_object('fiscal_year', v_r.fiscal_year, 'participation', v_r.participation_total,
                                'dignified', v_r.dignified_total));
end $$;
revoke all on function public.acct_profit_sharing_target(uuid) from public, anon, authenticated;

-- El origen que toca, o la reversión de uno borrado con lo guardado (sin FK
-- a los orígenes, D16). Antes del inicio de los libros, nada.
create or replace function public.acct_source_target(p_type text, p_id text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_t     jsonb;
  v_state jsonb;
  v_start date := (select start_date from public.accounting_settings where tenant_id = public.current_tenant_id());
  v_any   boolean := exists (select 1 from public.journal_source_postings sp
                              where sp.tenant_id = public.current_tenant_id() and sp.source_type = p_type
                                and sp.source_id = p_id);
begin
  v_t := case p_type
    when 'order' then public.acct_order_target(public.try_uuid(p_id))
    when 'driver_cost' then public.acct_driver_cost_target(public.try_uuid(p_id))
    when 'cash_movement' then public.acct_cash_movement_target(public.try_uuid(p_id))
    when 'cash_close' then public.acct_cash_close_target(public.try_uuid(p_id))
    when 'purchase' then public.acct_purchase_target(public.try_uuid(p_id))
    when 'expense' then public.acct_expense_target(p_id)
    when 'payroll_run' then public.acct_payroll_target(p_id)
    when 'termination' then public.acct_termination_target(public.try_uuid(p_id))
    when 'profit_sharing' then public.acct_profit_sharing_target(public.try_uuid(p_id))
  end;
  if v_t is null then
    if not v_any then
      return null;
    end if;
    select sp.state into v_state from public.journal_source_postings sp
     where sp.tenant_id = public.current_tenant_id() and sp.source_type = p_type and sp.source_id = p_id
     order by sp.created_at desc limit 1;
    return jsonb_build_object('entity', null, 'branch', v_state->>'branch', 'family', v_state->>'family',
      'group', v_state->>'group', 'memo', v_state->>'memo',
      'change_date', case when p_type in ('order', 'driver_cost')
                          then (select (max(e.at) at time zone 'America/Guayaquil')::date from public.order_events e
                                 where e.order_id = public.try_uuid(p_id)) end,
      'lines', '[]'::jsonb, 'state', jsonb_build_object('deleted', true));
  end if;
  if v_start is null or (public.try_date(v_t->>'date') < v_start and not v_any) then
    return null;
  end if;
  return v_t;
end $$;
revoke all on function public.acct_source_target(text, text) from public, anon, authenticated;

-- Un origen en los libros: en su RUC, y la reversión en cualquier otro RUC
-- donde quedó algo (si cambió de sucursal y de RUC).
-- Devuelve {result: skipped|unchanged|synced, touched: [borradores]}; arma
-- las líneas de los borradores tocados al momento, salvo que quien llama
-- las difiera al final de su corrida (p_defer).
drop function if exists public.acct_sync_one(text, text);
create or replace function public.acct_sync_one(p_type text, p_id text, p_defer boolean default false)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_t       jsonb := public.acct_source_target(p_type, p_id);
  v_target  uuid;
  v_entity  uuid;
  v_res     text := 'unchanged';
  v_j       jsonb;
  v_touched uuid[] := '{}';
begin
  if v_t is null then
    return jsonb_build_object('result', 'skipped', 'touched', '[]'::jsonb);
  end if;
  v_target := public.try_uuid(v_t->>'entity');
  for v_entity in
    select x from (select v_target as x where v_target is not null
                   union
                   select sp.legal_entity_id from public.journal_source_postings sp
                    where sp.tenant_id = public.current_tenant_id() and sp.source_type = p_type
                      and sp.source_id = p_id) u
  loop
    v_j := public.acct_sync_source(v_entity, p_type, p_id, v_t,
                                   case when v_entity = v_target then v_t->'lines' else '[]'::jsonb end);
    if v_j->>'result' = 'synced' then
      v_res := 'synced';
    end if;
    v_touched := v_touched || array(select (x #>> '{}')::uuid from jsonb_array_elements(coalesce(v_j->'touched', '[]'::jsonb)) x);
  end loop;
  if not p_defer then
    perform public.acct_rebuild_entry_lines(x) from (select distinct unnest(v_touched) as x) u;
    v_touched := '{}';
  end if;
  return jsonb_build_object('result', v_res, 'touched', to_jsonb(v_touched));
end $$;
revoke all on function public.acct_sync_one(text, text, boolean) from public, anon, authenticated;
-- ---------------------------------------------------------------------
-- 5) Generar: los orígenes de un rango, uno por uno
-- ---------------------------------------------------------------------
-- Lo que dejó la última corrida automática (los errores, para la pantalla).
alter table public.accounting_settings add column if not exists last_sync_result jsonb;

-- Los orígenes de un rango (lo cobrado, cambiado, despachado, movido,
-- cerrado, comprado, devengado, pagado o clasificado en esos días), lo
-- pendiente (siempre se recalcula) y lo borrado que quedó en los libros.
-- No mira los eventos de un pedido borrado que nunca estuvo en los libros
-- ni un pedido cuyo asiento se aprobó después de su último cambio (eventos
-- y facturas): no cambió. Un origen que falla no tumba la corrida: queda
-- en la lista de errores.
-- Por tandas: con p_limit procesa hasta esa cantidad de orígenes (en orden)
-- después del cursor p_after («tipo:id») y devuelve «next» (el último
-- procesado) si queda más; el panel vuelve a llamar hasta que no quede,
-- porque en producción cada consulta se corta a 8 s. El cron va sin tope.
drop function if exists public.acct_generate_core(date, date);
create or replace function public.acct_generate_core(p_from date, p_to date, p_after text default null,
                                                     p_limit int default null)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_errors constant int := 50;
  v_s         public.accounting_settings%rowtype;
  v_after_t   text := split_part(p_after, ':', 1);
  v_after_id  text := substr(p_after, strpos(p_after, ':') + 1);
  v_last      text;
  v_more      boolean := false;
  v_done      int := 0;
  v_today     date := (now() at time zone 'America/Guayaquil')::date;
  v_tenant    uuid := public.current_tenant_id();
  v_from      date;
  v_to        date;
  v_tf        timestamptz;
  v_tt        timestamptz;
  v_missing   text;
  v_src       record;
  v_r         text;
  v_j         jsonb;
  v_touched   uuid[] := '{}';
  v_synced    int := 0;
  v_unchanged int := 0;
  v_skipped   int := 0;
  v_nerr      int := 0;
  v_errors    jsonb := '[]'::jsonb;
begin
  select * into v_s from public.accounting_settings where tenant_id = v_tenant;
  if v_s.start_date is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Primero el dueño pone la fecha de inicio de los libros (Contabilidad → Periodos).');
  end if;
  select string_agg(r.key, ', ' order by r.sort_order) into v_missing from public.ledger_roles r
   where not exists (select 1 from public.ledger_role_accounts m where m.tenant_id = v_tenant and m.role = r.key);
  if v_missing is not null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', format('Asigna una cuenta a cada rol del sistema (Contabilidad → Plan de cuentas): falta %s.', v_missing));
  end if;
  -- Una corrida a la vez (la del cron, la del botón y la del cierre).
  perform pg_advisory_xact_lock(hashtext('ojo.acct_generate:' || v_tenant::text));
  v_from := greatest(p_from, v_s.start_date);
  v_to := least(p_to, v_today);
  if v_to >= v_from then
    v_tf := v_from::timestamp at time zone 'America/Guayaquil';
    v_tt := (v_to + 1)::timestamp at time zone 'America/Guayaquil';
    for v_src in
      with months as (
        select g::date as m from generate_series(date_trunc('month', v_from::timestamp),
                                                 date_trunc('month', v_to::timestamp), interval '1 month') g
         where (g + interval '1 month')::date - 1 <= v_to)
      select x.t, x.id from (
        select 'order'::text as t, o.id::text as id from public.orders o
         where o.payment_status <> 'pendiente'
           and coalesce(o.paid_at, o.created_at) >= v_tf and coalesce(o.paid_at, o.created_at) < v_tt
        union select 'order', e.order_id::text from public.order_events e
         where e.at >= v_tf and e.at < v_tt
           and (exists (select 1 from public.orders o where o.id = e.order_id)
                or exists (select 1 from public.journal_source_postings sp
                            where sp.tenant_id = v_tenant and sp.source_type = 'order'
                              and sp.source_id = e.order_id::text))
        union select 'driver_cost', d.order_id::text from public.order_delivery d
         where d.tenant_id = v_tenant and d.dispatched_at >= v_tf and d.dispatched_at < v_tt
        union select 'driver_cost', e.order_id::text from public.order_events e
         where e.at >= v_tf and e.at < v_tt and e.event in ('estado', 'eliminado')
           and (exists (select 1 from public.order_delivery d
                         where d.order_id = e.order_id and d.dispatched_at is not null)
                or exists (select 1 from public.journal_source_postings sp
                            where sp.tenant_id = v_tenant and sp.source_type = 'driver_cost'
                              and sp.source_id = e.order_id::text))) x
       -- Un pedido aprobado después de su último cambio (eventos y facturas) no cambió
       -- (estrictamente después: en una misma transacción now() no avanza).
       where x.t <> 'order'
          or not exists (select 1 from public.journal_source_postings sp
                           join public.journal_entries je on je.id = sp.entry_id and je.status = 'posted'
                          where sp.tenant_id = v_tenant and sp.source_type = 'order' and sp.source_id = x.id
                            and sp.created_at > greatest(
                                  coalesce((select max(ev.at) from public.order_events ev
                                             where ev.order_id = public.try_uuid(x.id)), sp.created_at),
                                  coalesce((select max(greatest(i.created_at, i.authorized_at))
                                              from public.electronic_invoices i
                                             where i.order_id = public.try_uuid(x.id)), sp.created_at)))
      union select 'cash_movement', m.id::text from public.cash_movements m
       where m.tenant_id = v_tenant
         and ((m.created_at >= v_tf and m.created_at < v_tt) or (m.approved_at >= v_tf and m.approved_at < v_tt)
              or (m.rejected_at >= v_tf and m.rejected_at < v_tt))
      union select 'cash_close', s.id::text from public.cash_sessions s
       where s.tenant_id = v_tenant and s.status = 'closed' and s.closed_at >= v_tf and s.closed_at < v_tt
      union select 'purchase', p.id::text from public.purchases p
       where (p.purchased_at >= v_tf and p.purchased_at < v_tt) or (p.created_at >= v_tf and p.created_at < v_tt)
      union select 'expense', e.id::text || ':' || to_char(mo.m, 'YYYY-MM') from public.expenses e cross join months mo
       where e.scope = 'restaurante' and e.start_date <= (mo.m + interval '1 month')::date - 1
         and (e.end_date is null or e.end_date >= mo.m)
      union select 'expense', sp.source_id from public.journal_source_postings sp cross join months mo
       where sp.tenant_id = v_tenant and sp.source_type = 'expense' and split_part(sp.source_id, ':', 2) = to_char(mo.m, 'YYYY-MM')
      union select 'payroll_run', r.id::text || ':' || coalesce(sl.snapshot->>'legal_entity_id', b.legal_entity_id::text)
        from public.payroll_runs r join public.payroll_slips sl on sl.run_id = r.id
        join public.branches b on b.id = sl.branch_id
       where r.tenant_id = v_tenant and r.status = 'closed'
         and ((r.period + interval '1 month')::date - 1 between v_from and v_to
              or (r.closed_at >= v_tf and r.closed_at < v_tt))
      union select 'termination', t.id::text from public.employee_terminations t
       where t.tenant_id = v_tenant and t.status in ('approved', 'paid', 'cancelled')
         and (t.terminated_on between v_from and v_to or (t.approved_at >= v_tf and t.approved_at < v_tt)
              or (t.paid_at >= v_tf and t.paid_at < v_tt) or (t.cancelled_at >= v_tf and t.cancelled_at < v_tt))
      union select 'profit_sharing', r.id::text from public.profit_sharing_runs r
       where r.tenant_id = v_tenant and r.status in ('approved', 'paid')
         and (make_date(r.fiscal_year, 12, 31) between v_from and v_to
              or (r.approved_at >= v_tf and r.approved_at < v_tt))
      -- Lo pendiente se recalcula siempre (una cuenta reasignada, un cambio).
      union select sp.source_type, sp.source_id from public.journal_source_postings sp
        join public.journal_entries e on e.id = sp.entry_id
       where e.tenant_id = v_tenant and e.status = 'draft'
      -- Lo que contabilidad clasificó en el rango (de un gasto, cada mes que tenga).
      union select x.source_type, x.source_id::text from public.journal_source_accounts x
       where x.tenant_id = v_tenant and x.source_type <> 'expense' and x.set_at >= v_tf and x.set_at < v_tt
      union select 'expense', sp.source_id from public.journal_source_postings sp
        join public.journal_source_accounts x on x.tenant_id = sp.tenant_id and x.source_type = 'expense'
                                             and split_part(sp.source_id, ':', 1) = x.source_id::text
       where sp.tenant_id = v_tenant and sp.source_type = 'expense' and x.set_at >= v_tf and x.set_at < v_tt
      -- Lo borrado que quedó en los libros se revierte con lo guardado.
      union select sp.source_type, sp.source_id from public.journal_source_postings sp
       where sp.tenant_id = v_tenant
         and ((sp.source_type = 'order' and not exists (select 1 from public.orders o where o.id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'driver_cost'
                  and not exists (select 1 from public.order_delivery d where d.order_id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'purchase'
                  and not exists (select 1 from public.purchases p where p.id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'cash_movement'
                  and not exists (select 1 from public.cash_movements m where m.id = public.try_uuid(sp.source_id))))
      order by 1, 2
    loop
      continue when p_after is not null and (v_src.t, v_src.id) <= (v_after_t, v_after_id);
      if p_limit is not null and v_done >= p_limit then
        v_more := true;
        exit;
      end if;
      v_done := v_done + 1;
      v_last := v_src.t || ':' || v_src.id;
      begin
        v_j := public.acct_sync_one(v_src.t, v_src.id, true);
        v_r := v_j->>'result';
        v_touched := v_touched || array(select (x #>> '{}')::uuid
                                          from jsonb_array_elements(coalesce(v_j->'touched', '[]'::jsonb)) x);
        if v_r = 'synced' then v_synced := v_synced + 1;
        elsif v_r = 'unchanged' then v_unchanged := v_unchanged + 1;
        else v_skipped := v_skipped + 1; end if;
      exception when others then
        v_nerr := v_nerr + 1;
        if v_nerr <= c_max_errors then
          v_errors := v_errors || jsonb_build_object('source_type', v_src.t, 'source_id', v_src.id, 'message', sqlerrm);
        end if;
      end;
    end loop;
    -- Las líneas de cada borrador tocado, una sola vez (no por cada origen).
    perform public.acct_rebuild_entry_lines(x) from (select distinct unnest(v_touched) as x) u;
  end if;
  return jsonb_build_object('ok', true, 'from', v_from, 'to', v_to, 'synced', v_synced, 'unchanged', v_unchanged,
    'skipped', v_skipped, 'error_count', v_nerr, 'errors', v_errors,
    'next', case when v_more then v_last end,
    'drafts', (select count(*) from public.journal_entries
                where tenant_id = v_tenant and origin = 'auto' and status = 'draft'));
end $$;
revoke all on function public.acct_generate_core(date, date, text, int) from public, anon, authenticated;

-- Generar los borradores de un rango (contabilidad), por tandas: el panel
-- vuelve a llamar con «after» = «next» mientras quede más; la auditoría
-- queda al terminar.
create or replace function public.acct_generate(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_days constant int := 366;
  c_chunk    constant int := 150;
  v_guard jsonb := public.acct_guard('accounting.manage');
  v_from  date := public.try_date(p->>'from');
  v_to    date := public.try_date(p->>'to');
  v_after text := nullif(p->>'after', '');
  v_res   jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if v_from is null or v_to is null or v_to < v_from or v_to - v_from > c_max_days then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige un rango de hasta un año.');
  end if;
  if v_after is not null and v_after !~ '^[a-z_]+:[A-Za-z0-9:_-]{1,80}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El cursor de la tanda no es válido.');
  end if;
  v_res := public.acct_generate_core(v_from, v_to, v_after, c_chunk);
  if v_res->>'ok' = 'true' and v_res->>'next' is null then
    perform public.log_audit('accounting.generated', 'accounting_settings', public.current_tenant_id()::text,
      (v_res - 'errors') || jsonb_build_object('manual', true, 'after', v_after));
  end if;
  return v_res;
end $$;
revoke all on function public.acct_generate(jsonb) from public, anon;
grant execute on function public.acct_generate(jsonb) to authenticated;

-- Simular un rango sin escribir nada: se genera dentro de un bloque que se
-- deshace al final (las variables sobreviven). Sin fecha de inicio, usa el
-- primer día del mes del rango. Muestra los borradores como quedarían.
create or replace function public.acct_preview(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- Hasta un mes y una tanda: simular recorre los orígenes en una sola llamada.
  c_max_days    constant int := 31;
  c_chunk       constant int := 150;
  c_max_entries constant int := 60;
  v_guard jsonb := public.acct_guard('accounting.manage');
  v_from  date := public.try_date(p->>'from');
  v_to    date := public.try_date(p->>'to');
  v_res   jsonb;
  v_out   jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if v_from is null or v_to is null or v_to < v_from or v_to - v_from > c_max_days then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige un rango de hasta un mes.');
  end if;
  begin
    insert into public.accounting_settings (tenant_id, start_date)
    values (public.current_tenant_id(), date_trunc('month', v_from::timestamp)::date)
    on conflict (tenant_id) do update
      set start_date = coalesce(public.accounting_settings.start_date, excluded.start_date);
    v_res := public.acct_generate_core(v_from, v_to, null, c_chunk);
    v_out := case when v_res->>'ok' = 'true' then jsonb_build_object('ok', true, 'simulated', true, 'result', v_res,
      'partial', v_res->>'next' is not null,
      'entries', coalesce((select jsonb_agg(x.j order by x.entry_date, x.family, x.memo) from (
        select e.entry_date, e.family, e.memo,
               jsonb_build_object('family', e.family, 'entry_date', e.entry_date, 'memo', e.memo, 'warnings', e.warnings,
                 'lines', (select jsonb_agg(jsonb_build_object('code', a.code, 'name', a.name, 'debit', l.debit,
                                                               'credit', l.credit, 'branch', b.name) order by l.line_no)
                             from public.journal_lines l join public.ledger_accounts a on a.id = l.account_id
                             left join public.branches b on b.id = l.branch_id
                            where l.entry_id = e.id)) as j
          from public.journal_entries e
         where e.tenant_id = public.current_tenant_id() and e.origin = 'auto' and e.status = 'draft'
           and e.entry_date between v_from and v_to
         order by e.entry_date, e.family, e.memo
         limit c_max_entries) x), '[]'::jsonb))
      else v_res end;
    raise exception using errcode = 'OJ001', message = 'simulación: se deshace';
  exception when sqlstate 'OJ001' then
    null;
  end;
  return v_out;
end $$;
revoke all on function public.acct_preview(jsonb) from public, anon;
grant execute on function public.acct_preview(jsonb) to authenticated;

-- A qué cuenta va un gasto fijo, un movimiento de caja o una compra (o, sin
-- cuenta, a su rol de siempre). Se vuelve a pasar a los libros al momento:
-- lo aprobado no cambia; nace la reclasificación.
create or replace function public.acct_classify_source(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard   jsonb := public.acct_guard('accounting.manage');
  v_type    text := p->>'source_type';
  v_id      uuid := public.try_uuid(p->>'source_id');
  v_account uuid := public.try_uuid(nullif(p->>'account_id', ''));
  v_ok      boolean;
  v_src     record;
  v_n       int := 0;
begin
  if v_guard is not null then return v_guard; end if;
  v_ok := case v_type
    when 'expense' then exists (select 1 from public.expenses where id = v_id and scope = 'restaurante')
    when 'cash_movement' then exists (select 1 from public.cash_movements
                                       where id = v_id and tenant_id = public.current_tenant_id()
                                         and kind in ('in', 'out', 'refund'))
    when 'purchase' then exists (select 1 from public.purchases where id = v_id and scope = 'restaurante')
    else false end;
  if not coalesce(v_ok, false) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese gasto, movimiento o compra no existe.');
  end if;
  if nullif(p->>'account_id', '') is not null
     and not exists (select 1 from public.ledger_accounts
                      where id = v_account and tenant_id = public.current_tenant_id() and is_postable and active) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Esa cuenta no existe, no recibe movimientos o está desactivada.');
  end if;
  if v_account is null then
    delete from public.journal_source_accounts
     where tenant_id = public.current_tenant_id() and source_type = v_type and source_id = v_id;
  else
    insert into public.journal_source_accounts (source_type, source_id, account_id, set_by)
    values (v_type, v_id, v_account, auth.uid())
    on conflict (tenant_id, source_type, source_id) do update
      set account_id = excluded.account_id, set_by = excluded.set_by, set_at = now();
  end if;
  perform public.log_audit('accounting.source_classified', v_type, v_id::text, jsonb_build_object('account_id', v_account));
  -- Al momento, si ya hay libros: lo pendiente se rehace y lo aprobado se reclasifica.
  if exists (select 1 from public.accounting_settings where tenant_id = public.current_tenant_id()
                and start_date is not null) then
    perform pg_advisory_xact_lock(hashtext('ojo.acct_generate:' || public.current_tenant_id()::text));
    for v_src in
      select distinct sp.source_id as id from public.journal_source_postings sp
       where sp.tenant_id = public.current_tenant_id() and sp.source_type = v_type
         and (sp.source_id = v_id::text or (v_type = 'expense' and split_part(sp.source_id, ':', 1) = v_id::text))
      union select v_id::text where v_type <> 'expense'
    loop
      if public.acct_sync_one(v_type, v_src.id)->>'result' = 'synced' then v_n := v_n + 1; end if;
    end loop;
  end if;
  return jsonb_build_object('ok', true, 'synced', v_n);
end $$;
revoke all on function public.acct_classify_source(jsonb) from public, anon;
grant execute on function public.acct_classify_source(jsonb) to authenticated;

-- La corrida de cada madrugada (pg_cron): desde el día anterior a la
-- última, hasta ayer. Con el módulo apagado o sin fecha de inicio, nada.
create or replace function public.acct_generate_scheduled()
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_s     public.accounting_settings%rowtype;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_res   jsonb;
begin
  if not public.is_module_enabled('module_contabilidad') then
    return;
  end if;
  select * into v_s from public.accounting_settings where tenant_id = public.current_tenant_id();
  if v_s.start_date is null then
    return;
  end if;
  v_res := public.acct_generate_core(
    greatest(v_s.start_date, coalesce((v_s.last_synced_at at time zone 'America/Guayaquil')::date - 1, v_s.start_date)),
    v_today - 1);
  update public.accounting_settings set last_synced_at = now(), last_sync_result = v_res
   where tenant_id = public.current_tenant_id();
  perform public.log_audit('accounting.generated', 'accounting_settings', public.current_tenant_id()::text,
    (v_res - 'errors') || jsonb_build_object('scheduled', true));
end $$;
revoke all on function public.acct_generate_scheduled() from public, anon, authenticated;

-- Antes de cerrar un mes: se pasa a borradores lo que falte de ese mes (una
-- tanda; el trabajo pesado es de «Generar»); si un origen no se pudo pasar
-- o quedó más por pasar, el mes no se cierra (docs/36 §3, invariante 4).
create or replace function public.acct_before_close(p_entity uuid, p_period date, p_end date)
returns text
language plpgsql security definer
set search_path = public
as $$
declare
  c_chunk constant int := 150;
  v_res jsonb := public.acct_generate_core(p_period, p_end, null, c_chunk);
begin
  if v_res->>'ok' is distinct from 'true' then
    return v_res->>'message';
  end if;
  if coalesce((v_res->>'error_count')::int, 0) > 0 then
    return format('Hay %s orígenes de ese mes que no se pudieron pasar a los libros (el primero: %s): corrígelos antes de cerrar.',
                  v_res->>'error_count', v_res->'errors'->0->>'message');
  end if;
  if v_res->>'next' is not null then
    return 'Quedan orígenes de ese mes por pasar a borradores: pulsa «Generar borradores» para ese mes y vuelve a cerrar.';
  end if;
  return null;
end $$;
revoke all on function public.acct_before_close(uuid, date, date) from public, anon, authenticated;

do $$
begin
  if exists (select 1 from cron.job where jobname = 'accounting-daily') then
    perform cron.unschedule('accounting-daily');
  end if;
  -- 04:15 de Quito, después de la limpieza de comprobantes (09:10 UTC).
  perform cron.schedule('accounting-daily', '15 9 * * *', $c$select public.acct_generate_scheduled()$c$);
end $$;
-- ---------------------------------------------------------------------
-- 6) Los estados financieros: situación financiera a una fecha y
--    resultados de un rango, por sección del plan; Activo = Pasivo +
--    Patrimonio + resultado del ejercicio (y de los anteriores sin cerrar).
-- ---------------------------------------------------------------------
create or replace function public.acct_statements(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.acct_guard('accounting.view');
  v_from   date := public.try_date(p->>'from');
  v_to     date := public.try_date(p->>'to');
  v_entity uuid := public.acct_entity(public.try_uuid(p->>'legal_entity_id'));
  v_ytd    date;
  v_rows   jsonb;
  v_pos    jsonb;
  v_sum    record;
begin
  if v_guard is not null then return v_guard; end if;
  if v_from is null or v_to is null or v_to < v_from then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el rango de fechas.');
  end if;
  v_ytd := date_trunc('year', v_to::timestamp)::date;
  -- Los resultados del rango, por cuenta (el saldo en el sentido de la cuenta).
  select coalesce(jsonb_agg(jsonb_build_object('account_id', x.id, 'code', x.code, 'name', x.name, 'type', x.type,
                                               'section', x.section, 'amount', x.amount)
                            order by string_to_array(x.code, '.')::int[]), '[]'::jsonb)
    into v_rows
    from (select a.id, a.code, a.name, a.type, a.section,
                 sum(case when a.type = 'income' then l.credit - l.debit else l.debit - l.credit end) as amount
            from public.ledger_accounts a
            join public.journal_lines l on l.account_id = a.id
            join public.journal_entries e on e.id = l.entry_id
           where a.tenant_id = public.current_tenant_id() and a.type in ('income', 'expense')
             and e.status = 'posted' and e.legal_entity_id = v_entity and e.entry_date between v_from and v_to
             and e.family <> 'closing'
           group by a.id, a.code, a.name, a.type, a.section
          having sum(l.debit - l.credit) <> 0) x;
  -- La situación financiera al cierre del rango: los saldos de activo,
  -- pasivo y patrimonio, más el resultado que todavía no pasó al patrimonio.
  select coalesce(jsonb_agg(jsonb_build_object('account_id', x.id, 'code', x.code, 'name', x.name, 'type', x.type,
                                               'section', x.section, 'amount', x.amount)
                            order by string_to_array(x.code, '.')::int[]), '[]'::jsonb)
    into v_pos
    from (select a.id, a.code, a.name, a.type, a.section,
                 sum(case when a.type = 'asset' then l.debit - l.credit else l.credit - l.debit end) as amount
            from public.ledger_accounts a
            join public.journal_lines l on l.account_id = a.id
            join public.journal_entries e on e.id = l.entry_id
           where a.tenant_id = public.current_tenant_id() and a.type in ('asset', 'liability', 'equity')
             and e.status = 'posted' and e.legal_entity_id = v_entity and e.entry_date <= v_to
           group by a.id, a.code, a.name, a.type, a.section
          having sum(l.debit - l.credit) <> 0) x;
  select coalesce(sum(case when a.type = 'asset' then l.debit - l.credit end), 0) as assets,
         coalesce(sum(case when a.type = 'liability' then l.credit - l.debit end), 0) as liabilities,
         coalesce(sum(case when a.type = 'equity' then l.credit - l.debit end), 0) as equity,
         -- Lo ganado o perdido que sigue en las cuentas de resultados (todo lo que no cerró).
         coalesce(sum(case when a.type in ('income', 'expense') then l.credit - l.debit end), 0) as open_result,
         coalesce(sum(case when a.type in ('income', 'expense') and e.entry_date between v_from and v_to
                                and e.family <> 'closing' then l.credit - l.debit end), 0) as period_result,
         coalesce(sum(case when a.type in ('income', 'expense') and e.entry_date between v_ytd and v_to
                                and e.family <> 'closing' then l.credit - l.debit end), 0) as ytd_result
    into v_sum
    from public.ledger_accounts a
    join public.journal_lines l on l.account_id = a.id
    join public.journal_entries e on e.id = l.entry_id
   where a.tenant_id = public.current_tenant_id() and e.status = 'posted' and e.legal_entity_id = v_entity
     and e.entry_date <= v_to;
  return jsonb_build_object('ok', true, 'legal_entity_id', v_entity, 'from', v_from, 'to', v_to,
    'income_statement', jsonb_build_object('rows', v_rows,
      'income', coalesce((select sum((r->>'amount')::numeric) from jsonb_array_elements(v_rows) r
                           where r->>'type' = 'income'), 0),
      'expenses', coalesce((select sum((r->>'amount')::numeric) from jsonb_array_elements(v_rows) r
                             where r->>'type' = 'expense'), 0),
      'result', v_sum.period_result, 'ytd_result', v_sum.ytd_result),
    'financial_position', jsonb_build_object('rows', v_pos,
      'assets', v_sum.assets, 'liabilities', v_sum.liabilities, 'equity', v_sum.equity,
      'open_result', v_sum.open_result,
      'balanced', v_sum.assets = v_sum.liabilities + v_sum.equity + v_sum.open_result));
end $$;
revoke all on function public.acct_statements(jsonb) from public, anon;
grant execute on function public.acct_statements(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 7) Las conciliaciones de un mes: los libros frente a lo que pasó
--    (ventas, caja, IVA, nómina, motorizados y Finanzas).
-- ---------------------------------------------------------------------
-- El saldo aprobado de un rol en un RUC hasta un día (en el sentido de su cuenta).
create or replace function public.acct_role_balance(p_entity uuid, p_role text, p_to date)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select coalesce(sum(case when a.type in ('asset', 'expense') then l.debit - l.credit else l.credit - l.debit end), 0)
    from public.journal_lines l
    join public.journal_entries e on e.id = l.entry_id
    join public.ledger_accounts a on a.id = l.account_id
    join public.ledger_role_accounts m on m.account_id = a.id and m.tenant_id = a.tenant_id
   where m.role = p_role and e.status = 'posted' and e.legal_entity_id = p_entity and e.entry_date <= p_to;
$$;
revoke all on function public.acct_role_balance(uuid, text, date) from public, anon, authenticated;

-- El movimiento aprobado de un rol en un RUC en un rango (debe menos haber).
create or replace function public.acct_role_movement(p_entity uuid, p_role text, p_from date, p_to date)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select coalesce(sum(l.debit - l.credit), 0)
    from public.journal_lines l
    join public.journal_entries e on e.id = l.entry_id
    join public.ledger_accounts a on a.id = l.account_id
    join public.ledger_role_accounts m on m.account_id = a.id and m.tenant_id = a.tenant_id
   where m.role = p_role and e.status = 'posted' and e.legal_entity_id = p_entity
     and e.entry_date between p_from and p_to;
$$;
revoke all on function public.acct_role_movement(uuid, text, date, date) from public, anon, authenticated;

create or replace function public.acct_reconciliation(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.acct_guard('accounting.view');
  v_month  date := public.try_date(coalesce(p->>'month', '') || '-01');
  v_entity uuid := public.acct_entity(public.try_uuid(p->>'legal_entity_id'));
  v_end    date;
  v_tf     timestamptz;
  v_tt     timestamptz;
  v_sales  record;
  v_cash   jsonb;
  v_vat    record;
  v_pay    record;
  v_drv    record;
  v_fin    record;
  v_pending int;
  v_drafts  int;
begin
  if v_guard is not null then return v_guard; end if;
  if v_month is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el mes (AAAA-MM).');
  end if;
  v_end := (v_month + interval '1 month')::date - 1;
  v_tf := v_month::timestamp at time zone 'America/Guayaquil';
  v_tt := (v_end + 1)::timestamp at time zone 'America/Guayaquil';
  -- Ventas: lo cobrado en el mes (pedidos de las sucursales del RUC) frente
  -- a lo que entró a caja, banco y tarjetas por ventas.
  select coalesce(sum(o.total), 0) as paid, count(*) as orders,
         coalesce(sum(o.total) filter (where o.status = 'cancelada'), 0) as cancelled
    into v_sales
    from public.orders o join public.branches b on b.id = coalesce(o.branch_id, public.default_branch_id())
   where b.legal_entity_id = v_entity and o.payment_status = 'pagada'
     and coalesce(o.paid_at, o.created_at) >= v_tf and coalesce(o.paid_at, o.created_at) < v_tt;
  -- Caja: la cuenta Caja del RUC según los libros frente a la suma del
  -- último conteo de cada caja registradora; por caja, lo que lleva su
  -- marca (la apertura y los asientos manuales no la llevan).
  select jsonb_build_object(
           'books', public.acct_role_balance(v_entity, 'cash_on_hand', v_end),
           'counted_total', coalesce(sum(x.counted), 0),
           'registers', coalesce(jsonb_agg(jsonb_build_object('register_id', x.id, 'register', x.name, 'branch', x.branch,
                                                              'books', x.books, 'counted', x.counted,
                                                              'counted_at', x.counted_at)
                                           order by x.branch, x.name), '[]'::jsonb))
    into v_cash
    from (select r.id, r.name, b.name as branch,
                 coalesce((select sum(l.debit - l.credit) from public.journal_lines l
                             join public.journal_entries e on e.id = l.entry_id
                             join public.ledger_role_accounts m on m.account_id = l.account_id and m.tenant_id = e.tenant_id
                            where m.role = 'cash_on_hand' and l.cash_register_id = r.id and e.status = 'posted'
                              and e.legal_entity_id = v_entity and e.entry_date <= v_end), 0) as books,
                 (select s.counted_cash from public.cash_sessions s
                   where s.cash_register_id = r.id and s.status = 'closed' and s.closed_at < v_tt
                   order by s.closed_at desc limit 1) as counted,
                 (select s.closed_at from public.cash_sessions s
                   where s.cash_register_id = r.id and s.status = 'closed' and s.closed_at < v_tt
                   order by s.closed_at desc limit 1) as counted_at
            from public.cash_registers r join public.branches b on b.id = r.branch_id
           where b.legal_entity_id = v_entity and r.kind = 'pos') x;
  -- IVA: lo que dicen los libros frente a las facturas autorizadas menos las notas de crédito.
  select coalesce(sum(case when i.doc_type = '01' then i.tax_total else -i.tax_total end), 0) as invoiced,
         count(*) filter (where i.doc_type = '01') as invoices,
         count(*) filter (where i.doc_type = '04') as credit_notes
    into v_vat
    from public.electronic_invoices i
   where i.legal_entity_id = v_entity and i.environment = 2 and i.status = 'autorizada'
     and i.issue_date between v_month and v_end;
  -- Nómina: el gasto de personal de los libros frente al costo del empleador de las nóminas cerradas.
  select coalesce(sum(s.employer_cost), 0) as employer_cost, count(distinct r.id) as runs
    into v_pay
    from public.payroll_runs r join public.payroll_slips s on s.run_id = r.id join public.branches b on b.id = s.branch_id
   where r.tenant_id = public.current_tenant_id() and r.status = 'closed' and r.period = v_month
     and coalesce(public.try_uuid(s.snapshot->>'legal_entity_id'), b.legal_entity_id) = v_entity;
  -- Motorizados: lo que se les debe según los libros frente a lo despachado y no pagado.
  select coalesce(sum(d.driver_cost), 0) as unpaid
    into v_drv
    from public.order_delivery d join public.orders o on o.id = d.order_id
    join public.branches b on b.id = coalesce(o.branch_id, public.default_branch_id())
   where b.legal_entity_id = v_entity and d.dispatched_at is not null and d.dispatched_at < v_tt
     and d.driver_paid_at is null and coalesce(d.driver_cost, 0) > 0;
  -- Finanzas (gestión): ingresos por fecha del pedido, con lo no cobrado, con IVA.
  select coalesce(sum(o.total), 0) as revenue,
         coalesce(sum(o.total) filter (where o.payment_status <> 'pagada'), 0) as unpaid,
         coalesce(sum(o.delivery_fee), 0) as delivery_fees
    into v_fin
    from public.orders o join public.branches b on b.id = coalesce(o.branch_id, public.default_branch_id())
   where b.legal_entity_id = v_entity and o.status <> 'cancelada' and o.created_at >= v_tf and o.created_at < v_tt;
  select count(*) into v_drafts from public.journal_entries
   where legal_entity_id = v_entity and status = 'draft' and entry_date between v_month and v_end;
  v_pending := coalesce((select (last_sync_result->>'error_count')::int from public.accounting_settings
                          where tenant_id = public.current_tenant_id()), 0);
  return jsonb_build_object('ok', true, 'legal_entity_id', v_entity, 'month', to_char(v_month, 'YYYY-MM'),
    'drafts', v_drafts, 'sync_errors', v_pending,
    'sales', jsonb_build_object('paid', v_sales.paid, 'orders', v_sales.orders, 'cancelled_paid', v_sales.cancelled,
      'books', public.acct_role_movement(v_entity, 'cash_on_hand', v_month, v_end)
             + public.acct_role_movement(v_entity, 'bank', v_month, v_end)
             + public.acct_role_movement(v_entity, 'card_receivables', v_month, v_end)
             + public.acct_role_movement(v_entity, 'unidentified_receipts', v_month, v_end),
      'revenue', -(public.acct_role_movement(v_entity, 'sales_revenue_taxed', v_month, v_end)
                   + public.acct_role_movement(v_entity, 'sales_revenue_zero', v_month, v_end)
                   + public.acct_role_movement(v_entity, 'sales_revenue_exempt', v_month, v_end)
                   + public.acct_role_movement(v_entity, 'delivery_revenue', v_month, v_end)),
      'vat', -public.acct_role_movement(v_entity, 'vat_payable', v_month, v_end)),
    'cash', v_cash,
    'vat', jsonb_build_object('books', -public.acct_role_movement(v_entity, 'vat_payable', v_month, v_end),
      'invoiced', v_vat.invoiced, 'invoices', v_vat.invoices, 'credit_notes', v_vat.credit_notes),
    'payroll', jsonb_build_object('employer_cost', v_pay.employer_cost, 'runs', v_pay.runs,
      'books', (select coalesce(sum(public.acct_role_movement(v_entity, r.key, v_month, v_end)), 0)
                  from public.ledger_roles r where r.family = 'payroll' and r.expected_type = 'expense')),
    'drivers', jsonb_build_object('unpaid', v_drv.unpaid,
      'payable', public.acct_role_balance(v_entity, 'drivers_payable', v_end)),
    'finance', jsonb_build_object('revenue', v_fin.revenue, 'unpaid', v_fin.unpaid, 'delivery_fees', v_fin.delivery_fees,
      'books_revenue', -(public.acct_role_movement(v_entity, 'sales_revenue_taxed', v_month, v_end)
                         + public.acct_role_movement(v_entity, 'sales_revenue_zero', v_month, v_end)
                         + public.acct_role_movement(v_entity, 'sales_revenue_exempt', v_month, v_end)
                         + public.acct_role_movement(v_entity, 'delivery_revenue', v_month, v_end)),
      'books_vat', -public.acct_role_movement(v_entity, 'vat_payable', v_month, v_end),
      'books_returns', public.acct_role_movement(v_entity, 'sales_returns', v_month, v_end)),
    'suspense', jsonb_build_object(
      'cash_unclassified', public.acct_role_balance(v_entity, 'cash_unclassified', v_end),
      'expense_unclassified', public.acct_role_balance(v_entity, 'expense_unclassified', v_end),
      'unidentified_receipts', public.acct_role_balance(v_entity, 'unidentified_receipts', v_end)));
end $$;
revoke all on function public.acct_reconciliation(jsonb) from public, anon;
grant execute on function public.acct_reconciliation(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 8) El cierre del ejercicio: un borrador al 31 de diciembre que lleva las
--    cuentas de resultados al resultado del ejercicio. Se arma con enero a
--    noviembre cerrados y diciembre todavía abierto y sin borradores, se
--    aprueba como cualquier asiento manual y al cerrar diciembre recibe el
--    último número del ejercicio.
-- ---------------------------------------------------------------------
create or replace function public.acct_close_year(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.acct_guard('accounting.close');
  v_year   int := public.try_int(p->>'year');
  v_entity uuid := public.acct_entity(public.try_uuid(p->>'legal_entity_id'));
  v_start  date := (select start_date from public.accounting_settings where tenant_id = public.current_tenant_id());
  v_from   date;
  v_to     date;
  v_result uuid;
  v_id     uuid;
  v_n      int;
  v_total  numeric;
begin
  if v_guard is not null then return v_guard; end if;
  if v_entity is null or v_start is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Primero el dueño pone la fecha de inicio de los libros.');
  end if;
  if v_year is null or v_year < extract(year from v_start) or v_year > extract(year from now() at time zone 'America/Guayaquil') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige un ejercicio con libros.');
  end if;
  v_from := greatest(make_date(v_year, 1, 1), v_start);
  v_to := make_date(v_year, 12, 31);
  if exists (select 1 from generate_series(v_from::timestamp, (v_to - interval '1 month')::timestamp, interval '1 month') g
              where not public.acct_period_closed(v_entity, g::date)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Cierra primero los meses de enero a noviembre del ejercicio.');
  end if;
  if public.acct_period_closed(v_entity, v_to) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Diciembre ya está cerrado: reábrelo para armar el cierre del ejercicio.');
  end if;
  if exists (select 1 from public.journal_entries where legal_entity_id = v_entity and status = 'draft'
                and entry_date between v_from and v_to and family <> 'closing') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Aprueba o borra los borradores del ejercicio antes de armar el cierre.');
  end if;
  if exists (select 1 from public.journal_entries where legal_entity_id = v_entity and family = 'closing'
                and entry_date = v_to and status <> 'draft') then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Ese ejercicio ya tiene su asiento de cierre.');
  end if;
  select m.account_id into v_result from public.ledger_role_accounts m
   where m.tenant_id = public.current_tenant_id() and m.role = 'current_year_result';
  if v_result is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Asigna una cuenta al rol «resultado del ejercicio» (Contabilidad → Plan de cuentas).');
  end if;
  delete from public.journal_entries where legal_entity_id = v_entity and family = 'closing' and entry_date = v_to
    and status = 'draft';
  insert into public.journal_entries (legal_entity_id, entry_date, family, origin, memo, created_by)
  values (v_entity, v_to, 'closing', 'manual', format('Cierre del ejercicio %s', v_year), auth.uid())
  returning id into v_id;
  -- Cada cuenta de resultados al revés de su saldo; la diferencia, al resultado.
  insert into public.journal_lines (tenant_id, entry_id, line_no, account_id, debit, credit)
  select public.current_tenant_id(), v_id, row_number() over (order by a.code)::smallint, a.id,
         greatest(x.bal, 0), greatest(-x.bal, 0)
    from (select l.account_id, sum(l.credit - l.debit) as bal
            from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
            join public.ledger_accounts a on a.id = l.account_id
           where e.legal_entity_id = v_entity and e.status = 'posted' and a.type in ('income', 'expense')
             and e.entry_date between make_date(v_year, 1, 1) and v_to and e.family <> 'closing'
           group by l.account_id having sum(l.credit - l.debit) <> 0) x
    join public.ledger_accounts a on a.id = x.account_id;
  get diagnostics v_n = row_count;
  if v_n = 0 then
    delete from public.journal_entries where id = v_id;
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'No hay resultados que cerrar en ese ejercicio.');
  end if;
  select sum(debit - credit) into v_total from public.journal_lines where entry_id = v_id;
  insert into public.journal_lines (tenant_id, entry_id, line_no, account_id, debit, credit)
  values (public.current_tenant_id(), v_id, (v_n + 1)::smallint, v_result, greatest(-v_total, 0), greatest(v_total, 0));
  perform public.log_audit('accounting.year_closed', 'journal_entry', v_id::text,
    jsonb_build_object('year', v_year, 'result', v_total));
  return jsonb_build_object('ok', true, 'id', v_id, 'result', v_total);
end $$;
revoke all on function public.acct_close_year(jsonb) from public, anon;
grant execute on function public.acct_close_year(jsonb) to authenticated;
-- ---------------------------------------------------------------------
-- 9) Lo que la consola necesita de los automáticos: el origen de un
--    asiento, lo que falta clasificar y el estado de la generación
-- ---------------------------------------------------------------------
-- Un asiento con sus líneas y, si es automático, sus orígenes (lo guardado
-- en el puente: el código corto del pedido, su total y forma de pago; el
-- mes de la nómina; el nombre de la compra; el mes del gasto; el tipo y el
-- monto del movimiento de caja). Nunca datos personales.
create or replace function public.acct_entry_detail(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_sources constant int := 200;
  v_guard jsonb := public.acct_guard('accounting.view');
  v_e     public.journal_entries%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_e from public.journal_entries
   where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id();
  if v_e.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese asiento no existe.');
  end if;
  return jsonb_build_object('ok', true,
    'entry', to_jsonb(v_e) - array['tenant_id', 'created_by', 'edited_by', 'approved_by'] || jsonb_build_object(
      'legal_name', (select legal_name from public.legal_entities where id = v_e.legal_entity_id),
      'mine', auth.uid() in (coalesce(v_e.created_by, '00000000-0000-0000-0000-000000000000'::uuid),
                             coalesce(v_e.edited_by, '00000000-0000-0000-0000-000000000000'::uuid)),
      'period_closed', public.acct_period_closed(v_e.legal_entity_id, v_e.entry_date)),
    'lines', coalesce((select jsonb_agg(jsonb_build_object('line_no', l.line_no, 'account_id', l.account_id,
                                                           'code', a.code, 'name', a.name, 'role', l.role,
                                                           'debit', l.debit, 'credit', l.credit, 'branch_id', l.branch_id,
                                                           'branch', b.name, 'cost_center', l.cost_center, 'memo', l.memo)
                                        order by l.line_no)
                         from public.journal_lines l
                         join public.ledger_accounts a on a.id = l.account_id
                         left join public.branches b on b.id = l.branch_id
                        where l.entry_id = v_e.id), '[]'::jsonb),
    'sources', coalesce((select jsonb_agg(jsonb_build_object('source_type', x.source_type, 'source_id', x.source_id,
                                                             'revision', x.revision, 'effective_date', x.effective_date,
                                                             'debit', x.debit, 'credit', x.credit,
                                                             'state', x.state - 'warnings')
                                          order by x.source_type, x.effective_date, x.source_id)
                           from (select sp.source_type, sp.source_id, sp.revision, sp.effective_date, sp.state,
                                        (select coalesce(sum((l->>'debit')::numeric), 0) from jsonb_array_elements(sp.lines) l) as debit,
                                        (select coalesce(sum((l->>'credit')::numeric), 0) from jsonb_array_elements(sp.lines) l) as credit
                                   from public.journal_source_postings sp
                                  where sp.entry_id = v_e.id
                                  limit c_max_sources) x), '[]'::jsonb),
    'source_count', (select count(*) from public.journal_source_postings sp where sp.entry_id = v_e.id),
    'can_approve', public.has_tenant_permission('accounting.approve')
                   and (v_e.origin = 'auto' or public.is_admin()
                        or auth.uid() not in (coalesce(v_e.created_by, '00000000-0000-0000-0000-000000000000'::uuid),
                                              coalesce(v_e.edited_by, '00000000-0000-0000-0000-000000000000'::uuid))),
    'can_manage', public.has_tenant_permission('accounting.manage'));
end $$;
revoke all on function public.acct_entry_detail(jsonb) from public, anon;
grant execute on function public.acct_entry_detail(jsonb) to authenticated;

-- Lo que contabilidad clasifica (Contabilidad → Plan de cuentas → Clasificar):
-- los gastos fijos del restaurante, los movimientos de caja (entradas,
-- salidas y devoluciones) de los últimos 120 días y las compras del
-- restaurante de los últimos 120 días, cada uno con su cuenta elegida.
create or replace function public.acct_classification_list()
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_days  constant int := 120;
  c_max   constant int := 300;
  v_guard jsonb := public.acct_guard('accounting.view');
  v_since timestamptz := now() - make_interval(days => c_days);
begin
  if v_guard is not null then return v_guard; end if;
  return jsonb_build_object('ok', true, 'days', c_days,
    'can_manage', public.has_tenant_permission('accounting.manage'),
    'expenses', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'name', e.name, 'amount', e.amount,
                                                              'frequency', e.frequency, 'start_date', e.start_date,
                                                              'end_date', e.end_date,
                                                              'account_id', public.acct_source_account('expense', e.id))
                                           order by (public.acct_source_account('expense', e.id) is null) desc, e.name)
                            from public.expenses e where e.scope = 'restaurante'
                             and (e.end_date is null or e.end_date >= current_date - c_days)), '[]'::jsonb),
    'cash_movements', coalesce((select jsonb_agg(x.j order by x.k, x.at desc) from (
        select (public.acct_source_account('cash_movement', m.id) is null) as k, m.created_at as at,
               jsonb_build_object('id', m.id, 'kind', m.kind, 'amount', m.amount, 'reason', m.reason,
                                  'at', m.created_at, 'branch', b.name, 'register', r.name,
                                  'account_id', public.acct_source_account('cash_movement', m.id)) as j
          from public.cash_movements m
          join public.cash_sessions s on s.id = m.session_id
          join public.branches b on b.id = s.branch_id
          join public.cash_registers r on r.id = s.cash_register_id
         where m.tenant_id = public.current_tenant_id() and m.kind in ('in', 'out', 'refund') and m.rejected_at is null
           and m.created_at >= v_since
         order by 1 desc, 2 desc limit c_max) x), '[]'::jsonb),
    'purchases', coalesce((select jsonb_agg(x.j order by x.k, x.at desc) from (
        select (public.acct_source_account('purchase', p.id) is null) as k, p.purchased_at as at,
               jsonb_build_object('id', p.id, 'item', p.item_name, 'total', p.total, 'at', p.purchased_at,
                                  'inventory_item_id', p.inventory_item_id,
                                  'account_id', public.acct_source_account('purchase', p.id)) as j
          from public.purchases p
         where p.scope = 'restaurante' and p.purchased_at >= v_since
         order by 1 desc, 2 desc limit c_max) x), '[]'::jsonb));
end $$;
revoke all on function public.acct_classification_list() from public, anon;
grant execute on function public.acct_classification_list() to authenticated;

-- El resumen (G16a) con lo de G16b: cuándo corrió la generación y qué dejó,
-- los borradores automáticos y lo que espera clasificación.
create or replace function public.acct_overview()
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_months constant int := 12;
  v_guard jsonb := public.acct_guard('accounting.view');
  v_s     public.accounting_settings%rowtype;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_s from public.accounting_settings where tenant_id = public.current_tenant_id();
  return jsonb_build_object('ok', true,
    'today', v_today,
    'is_owner', public.is_admin(),
    'can_manage', public.has_tenant_permission('accounting.manage'),
    'can_approve', public.has_tenant_permission('accounting.approve'),
    'can_close', public.has_tenant_permission('accounting.close'),
    'settings', jsonb_build_object('start_date', v_s.start_date, 'inventory_method', coalesce(v_s.inventory_method, 'periodic'),
                                   'chart_validated_at', v_s.chart_validated_at),
    'has_posted', exists (select 1 from public.journal_entries e
                           where e.tenant_id = public.current_tenant_id() and e.status = 'posted'),
    'sync', jsonb_build_object('last_synced_at', v_s.last_synced_at,
                               'result', coalesce(v_s.last_sync_result - 'errors', '{}'::jsonb),
                               'errors', coalesce(v_s.last_sync_result->'errors', '[]'::jsonb)),
    'unclassified', jsonb_build_object(
      'expenses', (select count(*) from public.expenses e where e.scope = 'restaurante'
                    and (e.end_date is null or e.end_date >= v_today)
                    and public.acct_source_account('expense', e.id) is null),
      'cash_movements', (select count(*) from public.cash_movements m
                          where m.tenant_id = public.current_tenant_id() and m.kind in ('in', 'out')
                            and m.rejected_at is null and m.created_at >= coalesce(v_s.start_date, v_today)::timestamp
                            and public.acct_source_account('cash_movement', m.id) is null)),
    'entities', coalesce((select jsonb_agg(jsonb_build_object('id', le.id, 'legal_name', le.legal_name, 'ruc', le.ruc,
                                                              'keeps_books', le.keeps_books, 'is_default', le.is_default)
                                           order by le.is_default desc, le.legal_name)
                            from public.legal_entities le where le.tenant_id = public.current_tenant_id()), '[]'::jsonb),
    'branches', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'legal_entity_id', b.legal_entity_id)
                                           order by b.is_default desc, b.name)
                            from public.branches b where b.tenant_id = public.current_tenant_id()), '[]'::jsonb),
    'drafts', coalesce((select jsonb_agg(jsonb_build_object('family', x.family, 'origin', x.origin, 'count', x.n,
                                                            'debit', x.debit) order by x.family)
                          from (select e.family, e.origin, count(*) as n,
                                       coalesce(sum((select sum(l.debit) from public.journal_lines l where l.entry_id = e.id)), 0) as debit
                                  from public.journal_entries e
                                 where e.tenant_id = public.current_tenant_id() and e.status = 'draft'
                                 group by e.family, e.origin) x), '[]'::jsonb),
    'suspense', coalesce((select jsonb_agg(jsonb_build_object('account_id', a.id, 'code', a.code, 'name', a.name,
                                                              'legal_entity_id', le.id, 'balance', b.balance) order by a.code)
                            from public.ledger_accounts a
                            cross join public.legal_entities le
                            cross join lateral (select public.acct_account_balance(a.id, le.id, v_today) as balance) b
                           where a.tenant_id = public.current_tenant_id() and le.tenant_id = a.tenant_id and a.is_suspense
                             and b.balance <> 0), '[]'::jsonb),
    'unmapped_roles', coalesce((select jsonb_agg(r.key order by r.sort_order) from public.ledger_roles r
                                 where not exists (select 1 from public.ledger_role_accounts m
                                                    where m.tenant_id = public.current_tenant_id() and m.role = r.key)),
                               '[]'::jsonb),
    'periods', coalesce((select jsonb_agg(jsonb_build_object('legal_entity_id', p.legal_entity_id, 'period', p.period,
                                                             'status', p.status, 'closed_at', p.closed_at,
                                                             'reopened_at', p.reopened_at, 'reopen_reason', p.reopen_reason)
                                          order by p.legal_entity_id, p.period desc)
                           from public.accounting_periods p
                          where p.tenant_id = public.current_tenant_id()
                            and p.period >= (date_trunc('month', v_today) - make_interval(months => c_months))::date),
                         '[]'::jsonb));
end $$;
revoke all on function public.acct_overview() from public, anon;
grant execute on function public.acct_overview() to authenticated;
