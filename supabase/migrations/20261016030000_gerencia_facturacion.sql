-- =====================================================================
-- 3.2 (P3) · Gerencia → Facturación electrónica
-- =====================================================================
-- Qué cambia y por qué (docs/39 §3 P3; docs/22 §4):
--   1) invoice_urgency (interna): qué tan urgente es una fila por su estado y
--      sus fechas, con los plazos con nombre (gemelos en lib/invoicing-pure.ts,
--      tests/unit/facturacion-gerencia.test.ts compara los dos).
--   2) invoices_list(p): la lista de Gerencia → Facturación por grupo (por
--      enviar, enviadas, autorizadas, rechazadas, ventas sin comprobante y
--      notas de crédito por revisar), con filtros, de 50 en 50, conteos por
--      grupo, la urgencia y los últimos intentos de cada factura. El dueño,
--      quien tiene «Ver facturas» (invoices.view) o quien puede enviar al SRI.
--   3) order_invoice_badge(orders): la etiqueta de la tarjeta del pedido para
--      todo el personal que ve el pedido: número y estado, nunca los datos
--      del comprador. Reemplaza la lectura de las facturas por RLS (que solo
--      veían el dueño e invoices.view) y el botón «Facturar» de la tarjeta.
--   4) issue_credit_note, dismiss_credit_note_request y add_billing_to_order
--      v2: el dueño o quien puede enviar al SRI (invoice_send_allowed: tiene
--      invoices.send y no cobra en caja). La nota de crédito sale al SRI en
--      el acto, como la factura del cobro.
--   5) dismiss_uninvoiced_sale(p) y prepare_uninvoiced(p): descartar con
--      motivo una venta cobrada sin comprobante (facturada a mano en la
--      transición, docs/39 §5.1), o emitir su comprobante ahora.
-- Idempotente: create or replace y grants repetibles. No toca datos.

-- ---------------------------------------------------------------------
-- 1) invoice_urgency · interna
-- ---------------------------------------------------------------------
-- p_kind: 'invoice' (una factura o nota de crédito), 'uninvoiced' (venta
-- cobrada sin comprobante) o 'request' (solicitud de nota de crédito).
-- p_since: desde cuándo cuenta (created_at; en una devuelta, rejected_at).
-- Devuelve {level: ok|info|warn|danger, deadline_at}.
create or replace function public.invoice_urgency(
  p_kind text, p_status text, p_since timestamptz, p_now timestamptz default now())
returns jsonb
language plpgsql
stable
set search_path = public
as $$
declare
  -- Por enviar o sin respuesta final: normal los primeros minutos (el envío
  -- inmediato tarda segundos), ámbar hasta la hora y rojo después.
  c_fresh_min      constant int := 5;
  c_late_min       constant int := 60;
  -- Devuelta o no autorizada: se corrige y se reenvía en 24 h (docs/22 §3.8,
  -- [R18] art. 9); rojo cuando faltan menos de 6.
  c_fix_hours      constant int := 24;
  c_fix_alert_h    constant int := 6;
  -- Una solicitud de nota de crédito sin decidir: ámbar, y rojo al día.
  c_request_hours  constant int := 24;
  v_age      interval := p_now - coalesce(p_since, p_now);
  v_deadline timestamptz;
begin
  if p_kind = 'uninvoiced' then
    return jsonb_build_object('level', 'danger', 'deadline_at', null);
  end if;
  if p_kind = 'request' then
    if p_status = 'bloqueada' then
      return jsonb_build_object('level', 'info', 'deadline_at', null);
    end if;
    return jsonb_build_object('level',
      case when v_age >= make_interval(hours => c_request_hours) then 'danger' else 'warn' end,
      'deadline_at', null);
  end if;
  if p_status in ('pendiente', 'firmada', 'recibida') then
    return jsonb_build_object('level',
      case when v_age < make_interval(mins => c_fresh_min) then 'info'
           when v_age < make_interval(mins => c_late_min) then 'warn'
           else 'danger' end,
      'deadline_at', null);
  end if;
  if p_status in ('devuelta', 'no_autorizada') then
    v_deadline := coalesce(p_since, p_now) + make_interval(hours => c_fix_hours);
    return jsonb_build_object('level',
      case when v_deadline - p_now < make_interval(hours => c_fix_alert_h) then 'danger' else 'warn' end,
      'deadline_at', v_deadline);
  end if;
  return jsonb_build_object('level', 'ok', 'deadline_at', null);
end $$;

comment on function public.invoice_urgency(text, text, timestamptz, timestamptz) is
  '3.2: la urgencia de una fila de Gerencia → Facturación (ok, info, warn o danger) y, en una devuelta o no autorizada, hasta cuándo se corrige (24 h). Interna; sus plazos tienen gemelos en lib/invoicing-pure.ts.';
revoke all on function public.invoice_urgency(text, text, timestamptz, timestamptz) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) invoices_list · la lista de Gerencia → Facturación
-- ---------------------------------------------------------------------
-- p: {group, from, to, q, environment, cursor}
--   group: por_enviar | enviadas | autorizadas | rechazadas | sin_comprobante | notas
--   from, to: AAAA-MM-DD (fecha de Ecuador); q: número o comprador;
--   environment: 1 (pruebas) o 2 (producción); cursor: el next_cursor anterior.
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
  '3.2: la lista de Gerencia → Facturación por grupo, con filtros (fechas, búsqueda, ambiente), de 50 en 50, conteos por grupo, la urgencia y los últimos intentos. El dueño, invoices.view o quien puede enviar al SRI (invoice_send_allowed).';
revoke all on function public.invoices_list(jsonb) from public, anon;
grant execute on function public.invoices_list(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 3) order_invoice_badge · la etiqueta del pedido para todo el personal
-- ---------------------------------------------------------------------
-- Columna calculada de PostgREST (`invoice_badge:order_invoice_badge`): solo
-- la pide quien ya ve el pedido por RLS. Devuelve el número y el estado de su
-- factura, o «sin comprobante», y nunca los datos del comprador. Llamada
-- sola con un pedido inventado no revela nada sin su uuid (como
-- track_orders_v2) y se limita al negocio de quien llama.
create or replace function public.order_invoice_badge(o public.orders)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    (select jsonb_build_object(
              'number', ei.establishment_code || '-' || ei.emission_point_code || '-'
                        || lpad(ei.sequential::text, 9, '0'),
              'status', ei.status,
              'doc', ei.doc_type)
       from public.electronic_invoices ei
      where ei.order_id = o.id and ei.doc_type = '01' and ei.tenant_id = public.current_tenant_id()
      order by ei.created_at desc
      limit 1),
    (select jsonb_build_object('status', 'sin_comprobante')
       from public.uninvoiced_sales u
      where u.order_id = o.id and u.resolved_at is null and u.tenant_id = public.current_tenant_id()));
$$;

comment on function public.order_invoice_badge(public.orders) is
  '3.2: la etiqueta de la factura en la tarjeta del pedido ({number, status, doc} o {status: sin_comprobante}), sin datos del comprador. Columna calculada para el personal que ve el pedido.';
revoke all on function public.order_invoice_badge(public.orders) from public, anon;
grant execute on function public.order_invoice_badge(public.orders) to authenticated;

-- ---------------------------------------------------------------------
-- 4) issue_credit_note v2 · el dueño o quien envía al SRI; sale en el acto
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
  -- 3.2: sale al SRI en el acto, como la factura del cobro; si pg_net o Vault
  -- fallan, el reloj de respaldo la manda en menos de un minuto.
  begin
    perform public.sri_dispatch_now(v_id);
  exception when others then
    raise warning 'envío inmediato de la nota de crédito % falló: % / %', v_id, sqlstate, sqlerrm;
  end;
  return jsonb_build_object('ok', true, 'invoice_id', v_id, 'access_key', v_key, 'number', v_number,
    'total', v_inv.subtotal + v_inv.tax_total);
exception when unique_violation then
  return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Esa factura ya tiene nota de crédito.');
end $$;

revoke all on function public.issue_credit_note(jsonb) from public, anon;
grant execute on function public.issue_credit_note(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 4b) dismiss_credit_note_request v2
-- ---------------------------------------------------------------------
create or replace function public.dismiss_credit_note_request(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
begin
  -- 3.2: también quien puede enviar al SRI.
  if not public.invoice_send_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño o quien envía facturas al SRI revisa las notas de crédito.');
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
-- 4c) add_billing_to_order v2 · los datos del comprador antes de emitir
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
  -- 3.2: también quien puede enviar al SRI (emite las ventas sin comprobante).
  if not public.invoice_send_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño o quien envía facturas al SRI cambia los datos de factura.');
  end if;
  -- Un pedido del negocio de quien llama (la función salta la RLS).
  if not exists (select 1 from public.orders o left join public.branches b on b.id = o.branch_id
                  where o.id = v_order
                    and coalesce(b.tenant_id, public.current_tenant_id()) = public.current_tenant_id()) then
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
-- 5) dismiss_uninvoiced_sale · descartar con motivo
-- ---------------------------------------------------------------------
-- p: {order_id, note}. Para una venta que se facturó a mano mientras dure la
-- transición (docs/39 §5.1): queda la constancia de quién, cuándo y por qué.
create or replace function public.dismiss_uninvoiced_sale(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_min constant int := 3;
  c_note_max constant int := 300;
  v_order uuid := public.try_uuid(p->>'order_id');
  v_note  text := nullif(btrim(regexp_replace(coalesce(p->>'note', ''), '\s+', ' ', 'g')), '');
begin
  if not public.invoice_send_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño o quien envía facturas al SRI descarta ventas sin comprobante.');
  end if;
  if v_order is null or v_note is null or char_length(v_note) not between c_note_min and c_note_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe por qué se descarta (de 3 a 300 caracteres); por ejemplo, el número de la factura hecha a mano.');
  end if;
  update public.uninvoiced_sales
     set resolved_at = now(), resolution = 'descartada', resolved_by = auth.uid(), note = v_note
   where order_id = v_order and resolved_at is null and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa venta ya no está pendiente.');
  end if;
  perform public.log_audit('sri.uninvoiced_dismissed', 'order', v_order::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;

comment on function public.dismiss_uninvoiced_sale(jsonb) is
  '3.2: descarta con motivo una venta cobrada sin comprobante (resolution = descartada). El dueño o quien envía al SRI.';
revoke all on function public.dismiss_uninvoiced_sale(jsonb) from public, anon;
grant execute on function public.dismiss_uninvoiced_sale(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 5b) prepare_uninvoiced · emitir el comprobante de ventas sin comprobante
-- ---------------------------------------------------------------------
-- p: {order_ids: [uuid, …]} (hasta 50). Cada una pasa por prepare_invoice,
-- la misma regla del cobro (el tope de consumidor final, el emisor, la caja):
-- lo que falle sigue pendiente con el mensaje nuevo. La primera sale al SRI
-- en el acto y la tanda arrastra a las demás (el reloj, en un minuto).
create or replace function public.prepare_uninvoiced(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max       constant int := 50;
  c_error_max constant int := 40;
  c_msg_max   constant int := 300;
  v_ids     uuid[];
  v_id      uuid;
  v_result  jsonb;
  v_results jsonb := '[]'::jsonb;
  v_issued  int := 0;
begin
  if not public.invoice_send_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño o quien envía facturas al SRI emite comprobantes.');
  end if;
  if not public.is_module_enabled('module_facturacion') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'La facturación electrónica está apagada (Configuración → Módulos).');
  end if;
  if jsonb_typeof(p->'order_ids') is distinct from 'array'
     or jsonb_array_length(p->'order_ids') not between 1 and c_max
     or exists (select 1 from jsonb_array_elements(p->'order_ids') e
                 where jsonb_typeof(e) <> 'string' or public.try_uuid(e #>> '{}') is null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige de 1 a 50 ventas sin comprobante.');
  end if;
  select array_agg(distinct public.try_uuid(e #>> '{}')) into v_ids
    from jsonb_array_elements(p->'order_ids') e;

  foreach v_id in array v_ids loop
    if not exists (select 1 from public.uninvoiced_sales
                    where order_id = v_id and resolved_at is null
                      and tenant_id = public.current_tenant_id()) then
      v_results := v_results || jsonb_build_object('order_id', v_id, 'ok', false, 'error', 'not_found',
        'message', 'Esa venta ya no está pendiente.');
      continue;
    end if;
    -- prepare_invoice vuelve a mirar el permiso (dueño o invoice_send_allowed).
    begin
      v_result := public.prepare_invoice(v_id);
    exception when others then
      raise warning 'emitir la venta sin comprobante % falló: % / %', v_id, sqlstate, sqlerrm;
      v_result := jsonb_build_object('ok', false, 'error', 'internal_error',
        'message', 'La base no pudo preparar la factura: el detalle quedó en su registro.');
    end;
    if coalesce((v_result->>'ok')::boolean, false) then
      v_issued := v_issued + 1;
      begin
        perform public.sri_dispatch_now(public.try_uuid(v_result->>'invoice_id'));
      exception when others then
        raise warning 'envío inmediato de la venta % falló: % / %', v_id, sqlstate, sqlerrm;
      end;
      v_results := v_results || jsonb_build_object('order_id', v_id, 'ok', true,
        'invoice_id', v_result->'invoice_id', 'number', v_result->'number');
    else
      update public.uninvoiced_sales
         set attempts = attempts + 1, last_attempt_at = now(),
             error = left(coalesce(nullif(v_result->>'error', ''), 'internal_error'), c_error_max),
             message = left(coalesce(nullif(btrim(v_result->>'message'), ''), 'No se pudo preparar la factura.'), c_msg_max)
       where order_id = v_id and resolved_at is null;
      v_results := v_results || jsonb_build_object('order_id', v_id, 'ok', false,
        'message', v_result->'message', 'error', v_result->'error');
    end if;
  end loop;
  perform public.log_audit('sri.uninvoiced_prepared', 'order', null,
    jsonb_build_object('requested', cardinality(v_ids), 'issued', v_issued));
  return jsonb_build_object('ok', true, 'issued', v_issued, 'results', v_results);
end $$;

comment on function public.prepare_uninvoiced(jsonb) is
  '3.2: emite el comprobante de hasta 50 ventas cobradas sin comprobante, con la regla de prepare_invoice; lo que falla sigue pendiente con su mensaje. El dueño o quien envía al SRI.';
revoke all on function public.prepare_uninvoiced(jsonb) from public, anon;
grant execute on function public.prepare_uninvoiced(jsonb) to authenticated;
