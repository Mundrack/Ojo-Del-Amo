-- =====================================================================
-- Gerencia → Facturación: las fechas y la respuesta del SRI, a la vista
--
-- Pedido del dueño del 28-oct («es algo necesario visualmente»): en cada
-- comprobante, cuándo lo autorizó el SRI y con qué número, o la primera vez
-- que lo devolvió o no lo autorizó; en cada nota de crédito por revisar,
-- además, cuándo se emitió la factura y sus intentos con el SRI.
--
-- invoices_list v3 es la de P6b (20261016120000) con solo esto de más:
--
-- - Cada factura o nota de crédito de la lista: authorized_at y
--   authorization_number (en el esquema offline del SRI, la misma clave de
--   acceso de 49 dígitos) y rejected_at (la primera vez que quedó devuelta
--   o no autorizada; desde ahí corren las 24 horas y no se borra al
--   reenviarla).
-- - Cada solicitud de nota de crédito, en `invoice`: issue_date,
--   authorized_at, authorization_number, rejected_at y los últimos 10
--   intentos de su factura (attempts), con la forma y el límite de las
--   filas de facturas. Cuándo se canceló o se reembolsó el pedido, o se
--   quitó el plato, ya llegaba: es el created_at de la solicitud, que la
--   base crea en ese mismo momento (orders_credit_note_request al cambiar
--   el pedido; order_remove_item al aprobar que se quite el plato).
--
-- Mismos grupos, filtros, conteos, orden, cursor, permisos y firma.
-- Idempotente (create or replace) y no destructiva: no cambia tablas ni
-- datos.
-- =====================================================================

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
             'authorized_at', pg.authorized_at,
             'authorization_number', pg.authorization_number,
             'rejected_at', pg.rejected_at,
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
             ei.buyer_id_type, ei.total, ei.status as invoice_status, ei.environment,
             ei.issue_date, ei.authorized_at, ei.authorization_number, ei.rejected_at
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
               'environment', pg.environment,
               'issue_date', pg.issue_date,
               'authorized_at', pg.authorized_at,
               'authorization_number', pg.authorization_number,
               'rejected_at', pg.rejected_at,
               'attempts', coalesce((
                 select jsonb_agg(jsonb_build_object('at', a.at, 'service', a.service, 'outcome', a.outcome,
                                                     'origin', a.origin) order by a.at desc)
                   from (select * from public.electronic_invoice_attempts x
                          where x.invoice_id = pg.invoice_id order by x.at desc limit c_attempts) a), '[]'::jsonb)),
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
  '3.2: la lista de Gerencia → Facturación por grupo, con filtros (fechas, búsqueda, ambiente), de 50 en 50, conteos por grupo, la urgencia y los últimos intentos; P6b: el monto de cada solicitud de nota de crédito. Desde el 28-oct, cuándo autorizó el SRI cada comprobante y con qué número, y la primera vez que lo devolvió o no lo autorizó; en cada solicitud, la emisión, la autorización y los intentos de su factura. El dueño, invoices.view o quien puede enviar al SRI (invoice_send_allowed).';
revoke all on function public.invoices_list(jsonb) from public, anon;
grant execute on function public.invoices_list(jsonb) to authenticated;
