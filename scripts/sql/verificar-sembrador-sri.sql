-- =====================================================================
-- Sembrador · SRI (B5 del plan de cierre; docs/43 §6, docs/22) · pruebas
-- como postgres. Siembra el rango corto (del 24-feb al 8-abr de 2025, sin
-- libros ni activos) con sembrar-operacion.sql en una transacción que se
-- deshace, y comprueba las facturas del cobro:
-- 1) una factura 01 por cada venta cobrada, salvo la prevista «sin
--    comprobante» (sobre el tope de consumidor final, sin datos), que deja
--    su fila en uninvoiced_sales con el mensaje real de la base;
-- 2) emitida el día del cobro, con la clave de acceso de ese día y su
--    dígito verificador (sri_access_key_check_digit), y su número;
-- 3) los totales: la suma de sus líneas y de su tabla por tarifa, el total
--    del pedido (o el de antes de quitar un plato) y, en una reserva, el
--    anticipo como otra forma de pago;
-- 4) los estados del SRI simulado con sus intentos (autorizada, devuelta
--    con su mensaje), y ninguna en la cola del SRI (sri_due_invoices);
-- 5) las devoluciones: nota de crédito completa si la factura llevó datos,
--    solicitud bloqueada si fue a consumidor final;
-- 6) Gerencia → Facturación (invoices_list) cuenta lo mismo, y la
--    numeración de cada punto no tiene huecos.
-- =====================================================================
\set ON_ERROR_STOP on
\ir sembrar-operacion.sql

begin;
select pg_temp.sem_suite_preparar() as actor \gset
select pg_temp.sembrar(jsonb_build_object('desde', '2025-02-24', 'hasta', '2025-04-08', 'semilla', 'suite-sri',
  'actor', :'actor', 'escala', 0.35, 'libros', false, 'activos', false)) is not null as sembrado;

-- 1) Una factura por venta cobrada
do $$
begin
  if exists (select 1 from public.orders o join sem_order s on s.id = o.id
              where o.paid_at is not null and s.fate <> 'sin_comprobante'
                and (select count(*) from public.electronic_invoices e where e.order_id = o.id and e.doc_type = '01') <> 1)
     or exists (select 1 from public.electronic_invoices e join public.orders o on o.id = e.order_id
                  join sem_order s on s.id = o.id where o.paid_at is null) then
    raise exception 'FALLA §1a: cada venta cobrada tiene una factura y lo que no se cobró no tiene ninguna';
  end if;
  if (select count(*) from public.uninvoiced_sales u join sem_order s on s.id = u.order_id)
       <> (select count(*) from sem_order where fate = 'sin_comprobante')
     or exists (select 1 from public.uninvoiced_sales u join sem_order s on s.id = u.order_id
                 where s.fate <> 'sin_comprobante' or u.message not like '%consumidor final%' or u.resolved_at is not null)
     or exists (select 1 from public.electronic_invoices e join sem_order s on s.id = e.order_id
                 where s.fate = 'sin_comprobante') then
    raise exception 'FALLA §1b: «Ventas sin comprobante» tiene solo lo previsto, con el mensaje del tope de consumidor final';
  end if;
  raise notice 'OK §1: % facturas, % sin comprobante',
    (select count(*) from public.electronic_invoices e join sem_order s on s.id = e.order_id where e.doc_type = '01'),
    (select count(*) from sem_order where fate = 'sin_comprobante');
end $$;

-- 2) Fecha, clave de acceso y número
do $$
begin
  if exists (select 1 from public.electronic_invoices e join public.orders o on o.id = e.order_id
               join sem_order s on s.id = o.id
              where e.doc_type = '01' and (e.issue_date <> pg_temp.sem_local(o.paid_at) or e.created_at <> o.paid_at)) then
    raise exception 'FALLA §2a: la factura se emite el día del cobro';
  end if;
  if exists (select 1 from public.electronic_invoices e join sem_order s on s.id = e.order_id
              where substr(e.access_key, 1, 8) <> to_char(e.issue_date, 'DDMMYYYY')
                 or substr(e.access_key, 9, 2) <> e.doc_type
                 or substr(e.access_key, 25, 3) <> e.establishment_code
                 or substr(e.access_key, 28, 3) <> e.emission_point_code
                 or substr(e.access_key, 31, 9) <> lpad(e.sequential::text, 9, '0')
                 or right(e.access_key, 1)::int <> public.sri_access_key_check_digit(left(e.access_key, 48))) then
    raise exception 'FALLA §2b: la clave de acceso lleva la fecha, el tipo, el número y el dígito verificador correctos';
  end if;
  if exists (select e.emission_point_id from public.electronic_invoices e join sem_order s on s.id = e.order_id
              group by e.emission_point_id having max(e.sequential) - min(e.sequential) + 1 <> count(*)) then
    raise exception 'FALLA §2c: la numeración de cada punto de emisión no tiene huecos';
  end if;
  raise notice 'OK §2: fechas, claves y números';
end $$;

-- 3) Totales
do $$
begin
  if exists (select 1 from public.electronic_invoices e join sem_order s on s.id = e.order_id
              where e.total <> e.subtotal + e.tax_total + coalesce(e.tip, 0)
                 or e.subtotal <> (select sum(l.subtotal) from public.electronic_invoice_lines l where l.invoice_id = e.id)
                 or e.tax_total <> (select sum(l.tax_value) from public.electronic_invoice_lines l where l.invoice_id = e.id)
                 or e.subtotal <> (select sum((r->>'base')::numeric) from jsonb_array_elements(e.totals_by_rate) r)
                 or e.tax_total <> (select sum((r->>'value')::numeric) from jsonb_array_elements(e.totals_by_rate) r)) then
    raise exception 'FALLA §3a: cada comprobante suma sus líneas y su tabla por tarifa';
  end if;
  -- Con IVA, el IVA se redondea por línea (F-139, riesgo aceptado; docs/22
  -- §3.9): la factura puede diferir del total del pedido hasta un centavo por
  -- línea. Sin IVA (RIMPE), es el mismo monto.
  if exists (select 1 from public.electronic_invoices e join public.orders o on o.id = e.order_id
               join sem_order s on s.id = o.id
              where e.doc_type = '01'
                and abs(e.total - (o.total + coalesce((select sum(r.amount) from public.order_refunds r
                                                        where r.order_id = o.id and r.kind = 'partial'), 0)))
                    > 0.01 * (select count(*) from public.electronic_invoice_lines l where l.invoice_id = e.id)) then
    raise exception 'FALLA §3b: la factura es por el total del pedido (antes de quitar un plato), con el redondeo del IVA por línea';
  end if;
  if exists (select 1 from public.electronic_invoices e join public.orders o on o.id = e.order_id
              where o.id in (select id from sem_order where reservation_id is not null)
                and public.order_advance_applied(o.id) > 0 and public.order_advance_applied(o.id) < o.total
                and (e.payments is null
                     or (select sum((x->>'total')::numeric) from jsonb_array_elements(e.payments) x) <> e.total
                     or (select (x->>'total')::numeric from jsonb_array_elements(e.payments) x where x->>'code' = '20')
                        < public.order_advance_applied(o.id))) then
    raise exception 'FALLA §3c: la factura de una cuenta con anticipo lleva el anticipo (20) y lo de ahora, y suman su total';
  end if;
  raise notice 'OK §3: totales';
end $$;

-- 4) Estados del SRI simulado
do $$
declare
  v_fin date := pg_temp.sem_date('fin');
begin
  if exists (select 1 from public.electronic_invoices e join sem_order s on s.id = e.order_id
              where e.status = 'autorizada'
                and (e.attempts <> 3 or e.authorization_number <> e.access_key or e.authorized_at <= e.created_at
                     or (select string_agg(a.service || ':' || a.outcome, ',' order by a.at)
                           from public.electronic_invoice_attempts a where a.invoice_id = e.id)
                        <> 'firma:firmada,recepcion:RECIBIDA,autorizacion:AUTORIZADO')) then
    raise exception 'FALLA §4a: una autorizada se firmó, se recibió y se autorizó, con su número de autorización';
  end if;
  if not exists (select 1 from public.electronic_invoices e join sem_order s on s.id = e.order_id where e.status = 'devuelta')
     or exists (select 1 from public.electronic_invoices e join sem_order s on s.id = e.order_id
                 where e.status = 'devuelta'
                   and (e.issue_date < v_fin - 6 or e.attempts <> 2
                        or e.sri_messages->0->>'identificador' not in ('35', '39', '52')
                        or (select a.messages from public.electronic_invoice_attempts a
                             where a.invoice_id = e.id and a.outcome = 'DEVUELTA') <> e.sri_messages)) then
    raise exception 'FALLA §4b: hay devueltas en la última semana, con el mensaje del SRI (35, 39 o 52) en su intento';
  end if;
  if exists (select 1 from public.electronic_invoices e join sem_order s on s.id = e.order_id
              where e.status not in ('autorizada', 'devuelta')) then
    raise exception 'FALLA §4c: lo sembrado queda autorizado o devuelto, nunca a medio camino';
  end if;
  -- El reloj sri-dispatch manda cada minuto lo que da sri_due_invoices: una
  -- copia local puede tener la firma real y el SRI de pruebas de verdad.
  perform pg_temp.sem_modules_on();
  if exists (select 1 from unnest(public.sri_due_invoices(50)) d(id) join public.electronic_invoices e on e.id = d.id
               join sem_order s on s.id = e.order_id) then
    raise exception 'FALLA §4d: ninguna factura sembrada queda en la cola del SRI (sri_due_invoices)';
  end if;
  raise notice 'OK §4: estados %', (select jsonb_object_agg(status, n) from (select e.status, count(*) as n
    from public.electronic_invoices e join sem_order s on s.id = e.order_id group by 1) x);
end $$;

-- 5) Devoluciones y notas de crédito
do $$
begin
  if not exists (select 1 from public.electronic_invoices e join sem_order s on s.id = e.order_id where e.doc_type = '04') then
    raise exception 'FALLA §5a: una devolución con datos lleva su nota de crédito';
  end if;
  if exists (select 1 from public.electronic_invoices n join public.electronic_invoices f on f.id = n.modifies_invoice_id
               join sem_order s on s.id = f.order_id
              where n.doc_type = '04'
                and (n.status <> 'autorizada' or n.total <> f.total or f.buyer_id_type = '07'
                     or n.modified_number <> f.establishment_code || '-' || f.emission_point_code || '-' || lpad(f.sequential::text, 9, '0')
                     or n.modified_issue_date <> f.issue_date
                     or (select count(*) from public.electronic_invoice_lines l where l.invoice_id = n.id)
                        <> (select count(*) from public.electronic_invoice_lines l where l.invoice_id = f.id)
                     or not exists (select 1 from public.credit_note_requests r where r.invoice_id = f.id
                                      and r.status = 'emitida' and r.credit_note_id = n.id))) then
    raise exception 'FALLA §5b: la nota de crédito copia la factura con datos, la nombra y cierra su solicitud';
  end if;
  if exists (select 1 from public.orders o join sem_order s on s.id = o.id
               join public.electronic_invoices f on f.order_id = o.id and f.doc_type = '01'
              where s.fate = 'devuelta' and f.buyer_id_type = '07'
                and (exists (select 1 from public.electronic_invoices n where n.modifies_invoice_id = f.id)
                     or not exists (select 1 from public.credit_note_requests r where r.invoice_id = f.id
                                      and r.status = 'bloqueada' and r.note like '%consumidor final%'))) then
    raise exception 'FALLA §5c: la devolución a consumidor final no lleva nota de crédito: su solicitud queda bloqueada';
  end if;
  raise notice 'OK §5: % notas de crédito', (select count(*) from public.electronic_invoices e join sem_order s
                                               on s.id = e.order_id where e.doc_type = '04');
end $$;

-- 6) Gerencia → Facturación cuenta lo mismo
do $$
declare
  v_r jsonb;
begin
  perform pg_temp.sem_modules_on();
  perform pg_temp.sem_as(pg_temp.sem_uuid('actor'));
  v_r := public.invoices_list(jsonb_build_object('from', '2025-02-24', 'to', '2025-04-08'));
  if v_r->>'ok' is distinct from 'true'
     -- «Autorizadas» cuenta las facturas y las notas de crédito autorizadas.
     or (v_r->'counts'->>'autorizadas')::int <> (select count(*) from public.electronic_invoices e join sem_order s
                                                    on s.id = e.order_id where e.status = 'autorizada')
     or (v_r->'counts'->>'rechazadas')::int <> (select count(*) from public.electronic_invoices e join sem_order s
                                                   on s.id = e.order_id where e.status = 'devuelta')
     or (v_r->'counts'->>'notas')::int < (select count(*) from public.electronic_invoices e join sem_order s
                                             on s.id = e.order_id where e.doc_type = '04') then
    raise exception 'FALLA §6: Gerencia → Facturación cuenta las autorizadas, las devueltas y las notas de lo sembrado: %', v_r->'counts';
  end if;
  raise notice 'OK §6: Facturación por fechas %', v_r->'counts';
end $$;
rollback;
