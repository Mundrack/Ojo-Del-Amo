-- =====================================================================
-- Las facturas del ambiente de pruebas se conservan lo que el contacto de
-- un pedido (D101; F-372) y los requerimientos de una autoridad encuentran
-- también por la cédula o el RUC de la factura (F-371).
--
-- A) D101 (F-372). Una factura de pruebas nacía con `keep_until` nulo y la
--    limpieza diaria (`receipt-cleanup`: `invoices_expired` y
--    `purge_invoice`) solo miraba el ambiente 2: los datos del comprador de
--    una factura de prueba (nombre, cédula o RUC, correo, dirección, también
--    en su XML y su RIDE, F-182) se quedaban para siempre; en la base del
--    dueño, 1 263 (3-nov). Lo emitido en el ambiente de pruebas no tiene
--    valor tributario (ficha técnica; docs/22 §2.10): los 7 años del
--    Reglamento de Comprobantes (arts. 41 y 50) son de los comprobantes
--    reales. Desde aquí:
--    1) `invoice_test_keep_until(p_issue)` (interna): la fecha de emisión más
--       el plazo del contacto de un pedido (Configuración → Datos,
--       `contact_retention_days`, 90 días por omisión).
--    2) `trg_electronic_invoices_test_keep`: toda factura o nota de crédito
--       de pruebas nace con esa fecha (`prepare_invoice`, `issue_credit_note`,
--       el sembrador o una prueba). Las de producción siguen con sus 7 años
--       y su trigger de conservación (`electronic_invoices_keep`), sin
--       cambios.
--    3) `invoices_expired` v2 y `purge_invoice` v2: las dos miran
--       `keep_until` en los dos ambientes; la bitácora de la purga dice de
--       qué ambiente era.
--    4) El relleno: las facturas de pruebas que ya existen sin fecha toman
--       la suya. No borra nada: la limpieza diaria borra primero sus
--       archivos y después la fila, de a 50 por corrida.
-- B) F-371. `authority_request_export` buscaba una cédula solo en
--    `profiles.cedula` y `authority_subjects_error` no aceptaba un RUC: un
--    comprador del local sin cuenta, con factura, no aparecía, y pasada la
--    conservación del contacto tampoco por su teléfono.
--    5) `authority_subject_data` v2 (firma nueva, con `p_identification`; la
--       vieja se borra: es interna y solo la llamaba la exportación): sus
--       pedidos también por `orders.billing_id` y sus comprobantes por
--       `electronic_invoices.buyer_id` en el periodo (y la factura que se
--       reemplazó al corregir la forma de pago de uno de sus pedidos, D100),
--       con el tipo de documento y `invoices_count`.
--    6) `authority_subjects_error` v2: la clase `ruc` (13 dígitos).
--    7) `authority_request_export` v2: la cédula y el RUC buscan por esa
--       identificación; sin cuenta, el titular se halla solo si aparece en
--       un pedido o un comprobante del periodo.
--
-- Idempotente (create or replace, drop … if exists, drop trigger if exists,
-- un update que solo llena lo vacío) y no destructiva: no borra filas.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) y 2) El plazo de una factura de pruebas, al nacer
-- ---------------------------------------------------------------------
create or replace function public.invoice_test_keep_until(p_issue date)
returns date
language plpgsql stable security definer
set search_path = public
as $$
declare
  -- El de run_scheduled_retention si Configuración → Datos no lo tiene.
  c_default_days constant int := 90;
begin
  return p_issue + coalesce(
    (select public.try_int(value #>> '{}') from public.app_settings where key = 'contact_retention_days'),
    c_default_days);
end $$;
revoke all on function public.invoice_test_keep_until(date) from public, anon, authenticated;
comment on function public.invoice_test_keep_until(date) is
  'D101 (F-372): hasta cuándo se guarda una factura o nota de crédito del ambiente de pruebas: su emisión más el plazo del contacto de un pedido (contact_retention_days, 90 días por omisión). Interna.';

create or replace function public.electronic_invoices_test_keep()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if new.environment = 1 and new.keep_until is null then
    new.keep_until := public.invoice_test_keep_until(new.issue_date);
  end if;
  return new;
end $$;
revoke all on function public.electronic_invoices_test_keep() from public, anon, authenticated;
comment on function public.electronic_invoices_test_keep() is
  'D101 (F-372): una factura o nota de crédito del ambiente de pruebas nace con su plazo (invoice_test_keep_until); las de producción traen sus 7 años. Trigger de electronic_invoices.';
drop trigger if exists trg_electronic_invoices_test_keep on public.electronic_invoices;
create trigger trg_electronic_invoices_test_keep
  before insert on public.electronic_invoices
  for each row execute function public.electronic_invoices_test_keep();

-- ---------------------------------------------------------------------
-- 3) La limpieza diaria, en los dos ambientes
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
           -- D101 (F-372): también las de pruebas, a su plazo (el del contacto).
           where keep_until is not null
             and keep_until <= (now() at time zone 'America/Guayaquil')::date
           order by keep_until
           limit greatest(least(coalesce(p_limit, 50), 200), 1)) q;
$$;
revoke all on function public.invoices_expired(int) from public, anon, authenticated;
grant execute on function public.invoices_expired(int) to service_role;
comment on function public.invoices_expired(int) is
  'H27: las facturas vencidas (keep_until de hoy o antes) con sus archivos, de a 50 (hasta 200); desde D101 (F-372) también las del ambiente de pruebas. Las borra receipt-cleanup: primero los archivos y después purge_invoice. Solo service_role.';

create or replace function public.purge_invoice(p_invoice uuid)
returns boolean
language plpgsql security definer
set search_path = public
as $$
declare
  v_count int;
  -- D101: de qué ambiente era (va en la bitácora).
  v_env   int;
begin
  perform set_config('ojo.invoice_purge', '1', true);
  delete from public.electronic_invoices
   -- D101 (F-372): también una de pruebas, a su plazo (el del contacto).
   where id = p_invoice and keep_until is not null
     and keep_until <= (now() at time zone 'America/Guayaquil')::date
  returning environment into v_env;
  get diagnostics v_count = row_count;
  perform set_config('ojo.invoice_purge', '', true);
  if v_count > 0 then
    insert into public.audit_log (actor, action, target_type, target_id, detail)
    values (null, 'sri.invoice_purged', 'electronic_invoice', p_invoice::text,
            jsonb_build_object('environment', v_env));
  end if;
  return v_count > 0;
end $$;
revoke all on function public.purge_invoice(uuid) from public, anon, authenticated;
grant execute on function public.purge_invoice(uuid) to service_role;
comment on function public.purge_invoice(uuid) is
  'H27: borra una factura vencida (su keep_until llegó), con sus líneas e intentos; la bitácora sri.invoice_purged dice el ambiente. Desde D101 (F-372) también las de pruebas; las de producción, solo cumplidos sus 7 años (electronic_invoices_keep). Solo service_role.';

-- ---------------------------------------------------------------------
-- 4) El relleno: las de pruebas que ya existen toman su plazo
-- ---------------------------------------------------------------------
update public.electronic_invoices
   set keep_until = public.invoice_test_keep_until(issue_date)
 where environment = 1 and keep_until is null;

-- ---------------------------------------------------------------------
-- 5) a 7) Los requerimientos de autoridad, también por cédula o RUC
-- ---------------------------------------------------------------------
drop function if exists public.authority_subject_data(uuid, text, date, date);
create or replace function public.authority_subject_data(p_profile uuid, p_phone text, p_identification text,
                                                         p_from date, p_to date)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  with o as (
    select o.* from public.orders o
     where ((p_profile is not null and o.customer_id = p_profile)
            or (p_phone is not null and public.digits_only(o.customer_phone) = p_phone)
            -- F-371: el comprador de un pedido por su cédula o RUC, aunque no tenga cuenta.
            or (p_identification is not null and public.digits_only(o.billing_id) = p_identification))
       and (p_from is null or o.created_at >= (p_from::timestamp at time zone 'America/Guayaquil'))
       and (p_to is null or o.created_at < ((p_to + 1)::timestamp at time zone 'America/Guayaquil'))),
  -- F-371: sus comprobantes: los de sus pedidos (también la factura que se
  -- reemplazó al corregir la forma de pago, D100) y, con su cédula o RUC, los
  -- emitidos a su nombre en el periodo, aunque el pedido ya no tenga sus datos.
  inv as (
    select i.* from public.electronic_invoices i
     where i.tenant_id = public.current_tenant_id()
       and (i.order_id in (select o.id from o)
            or i.replaced_order_id in (select o.id from o)
            or (p_identification is not null and i.buyer_id = p_identification
                and (p_from is null or i.issue_date >= p_from)
                and (p_to is null or i.issue_date <= p_to))))
  select jsonb_build_object(
    'profile', (select jsonb_build_object('id', pr.id, 'full_name', pr.full_name, 'email', pr.email, 'phone', pr.phone,
                  'cedula', pr.cedula, 'created_at', pr.created_at)
                  from public.profiles pr where pr.id = p_profile),
    'orders', coalesce((select jsonb_agg((to_jsonb(o) - 'stock_consumed' - 'stock_restored_at' - 'created_by' - 'paid_by'
                   - 'cash_session_id' - 'loyalty_member_id' - 'client_ref' - 'payment_receipt_url')
                 || jsonb_build_object(
                      'items', (select coalesce(jsonb_agg(to_jsonb(i) - 'id' - 'order_id' order by i.created_at), '[]'::jsonb)
                                  from public.order_items i where i.order_id = o.id),
                      'delivery', (select to_jsonb(d) - 'tenant_id' - 'order_id' - 'driver_id' - 'driver_cost' - 'driver_paid_at'
                                     from public.order_delivery d where d.order_id = o.id))
                 order by o.created_at) from o), '[]'::jsonb),
    'invoices', coalesce((select jsonb_agg(jsonb_build_object(
                  'number', i.establishment_code || '-' || i.emission_point_code || '-' || lpad(i.sequential::text, 9, '0'),
                  'access_key', i.access_key, 'issue_date', i.issue_date, 'status', i.status, 'total', i.total,
                  'doc_type', i.doc_type, 'buyer_id_type', i.buyer_id_type,
                  'buyer_id', i.buyer_id, 'buyer_name', i.buyer_name) order by i.issue_date)
                  from inv i), '[]'::jsonb),
    'orders_count', (select count(*) from o),
    'invoices_count', (select count(*) from inv));
$$;
revoke all on function public.authority_subject_data(uuid, text, text, date, date) from public, anon, authenticated;
comment on function public.authority_subject_data(uuid, text, text, date, date) is
  'G06: lo que existe de un titular dentro del periodo pedido: su cuenta, sus pedidos (por la cuenta, el teléfono o, desde F-371, la cédula o el RUC de su factura) y sus comprobantes (los de sus pedidos, la factura reemplazada al corregir la forma de pago y, con su cédula o RUC, los emitidos a su nombre), con orders_count e invoices_count. Interna: la llama authority_request_export.';

create or replace function public.authority_subjects_error(p jsonb)
returns text
language plpgsql immutable
as $$
declare
  c_max constant int := 50;
  s jsonb; k text; v text;
begin
  if p is null or jsonb_typeof(p) <> 'array' or jsonb_array_length(p) = 0 then
    return 'Escribe al menos un titular (correo, cédula, RUC, teléfono o cuenta).';
  end if;
  if jsonb_array_length(p) > c_max then
    return 'Como mucho 50 titulares por requerimiento.';
  end if;
  for s in select e from jsonb_array_elements(p) e loop
    k := s->>'kind'; v := btrim(coalesce(s->>'value', ''));
    if k not in ('email', 'cedula', 'ruc', 'phone', 'account') or char_length(v) not between 3 and 120 then
      return 'Cada titular lleva su clase (correo, cédula, RUC, teléfono o cuenta) y su valor.';
    end if;
    if k = 'email' and v !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then return 'Un correo no es válido.'; end if;
    if k = 'cedula' and regexp_replace(v, '[^0-9]', '', 'g') !~ '^[0-9]{10}$' then return 'Una cédula no tiene 10 dígitos.'; end if;
    -- F-371: el RUC de una factura (13 dígitos; el de una sociedad no se valida por algoritmo).
    if k = 'ruc' and regexp_replace(v, '[^0-9]', '', 'g') !~ '^[0-9]{13}$' then return 'Un RUC no tiene 13 dígitos.'; end if;
    if k = 'phone' and char_length(regexp_replace(v, '[^0-9]', '', 'g')) not between 7 and 15 then return 'Un teléfono no es válido.'; end if;
    if k = 'account' and public.try_uuid(v) is null then return 'Una cuenta no es válida.'; end if;
  end loop;
  return null;
end $$;
revoke all on function public.authority_subjects_error(jsonb) from public, anon, authenticated;
comment on function public.authority_subjects_error(jsonb) is
  'G06: valida los titulares de un requerimiento (de 1 a 50: correo, cédula de 10 dígitos, desde F-371 RUC de 13, teléfono o cuenta). Interna.';

create or replace function public.authority_request_export(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.customers_guard('customers.export', true);
  v_req    public.authority_requests%rowtype;
  v_s      jsonb;
  v_pr     uuid;
  v_phone  text;
  -- F-371: la cédula o el RUC con que se buscan sus pedidos y facturas.
  v_ident  text;
  v_data   jsonb;
  v_out    jsonb := '[]'::jsonb;
  v_orders int := 0;
  v_found  int := 0;
  v_text   text;
  v_hash   text;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_req from public.authority_requests where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id() for update;
  if v_req.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese requerimiento no existe.');
  end if;
  if v_req.status not in ('approved', 'delivered') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Primero hay que aprobar el requerimiento.');
  end if;
  for v_s in select e from jsonb_array_elements(v_req.subjects) e loop
    v_pr := null; v_phone := null; v_ident := null;
    case v_s->>'kind'
      when 'email' then
        select pr.id into v_pr from public.profiles pr where lower(pr.email) = lower(btrim(v_s->>'value')) limit 1;
      when 'cedula' then
        -- F-371: también el comprador de un pedido o una factura sin cuenta.
        v_ident := public.digits_only(v_s->>'value');
        select pr.id into v_pr from public.profiles pr where pr.cedula = v_ident limit 1;
      when 'ruc' then
        v_ident := public.digits_only(v_s->>'value');
      when 'account' then
        select pr.id into v_pr from public.profiles pr where pr.id = public.try_uuid(v_s->>'value') and pr.role = 'cliente';
      when 'phone' then
        v_phone := public.digits_only(v_s->>'value');
        select pr.id into v_pr from public.profiles pr where public.digits_only(pr.phone) = v_phone limit 1;
      else
        null;
    end case;
    if v_pr is null and v_phone is null and v_ident is null then
      v_out := v_out || jsonb_build_object('subject', v_s, 'found', false);
      continue;
    end if;
    v_data := public.authority_subject_data(v_pr, v_phone, v_ident, v_req.period_from, v_req.period_to);
    -- F-371: una cédula o un RUC sin cuenta se halla si aparece en un pedido
    -- o en un comprobante del periodo.
    if v_pr is null and v_phone is null
       and coalesce((v_data->>'orders_count')::int, 0) = 0
       and coalesce((v_data->>'invoices_count')::int, 0) = 0 then
      v_out := v_out || jsonb_build_object('subject', v_s, 'found', false);
      continue;
    end if;
    v_found := v_found + 1;
    v_orders := v_orders + coalesce((v_data->>'orders_count')::int, 0);
    v_out := v_out || (jsonb_build_object('subject', v_s, 'found', true) || v_data);
  end loop;
  v_text := jsonb_build_object('request', jsonb_build_object('authority', v_req.authority, 'reference', v_req.reference,
      'legal_basis', v_req.legal_basis, 'requested_on', v_req.requested_on, 'scope', v_req.scope,
      'period_from', v_req.period_from, 'period_to', v_req.period_to),
    'exported_at', now(), 'exported_by', auth.uid(), 'subjects', v_out,
    'note', 'Solo los titulares y el periodo pedidos (LOPDP art. 11). Sin datos de terceros ni cifras internas del negocio.')::text;
  v_hash := encode(sha256(convert_to(v_text, 'UTF8')), 'hex');
  update public.authority_requests set last_export_sha256 = v_hash, last_exported_at = now(),
    last_export_found = v_found, last_export_orders = v_orders, updated_at = now()
   where id = v_req.id;
  perform public.log_audit('authority.exported', 'authority_request', v_req.id::text,
    jsonb_build_object('sha256', v_hash, 'subjects', jsonb_array_length(v_req.subjects), 'found', v_found, 'orders', v_orders));
  return jsonb_build_object('ok', true, 'content', v_text, 'sha256', v_hash, 'found', v_found, 'orders', v_orders);
end $$;
revoke all on function public.authority_request_export(jsonb) from public, anon, authenticated;
grant execute on function public.authority_request_export(jsonb) to authenticated;
comment on function public.authority_request_export(jsonb) is
  'G06: exporta, con customers.export y el segundo factor, lo que existe de los titulares de un requerimiento aprobado dentro de su periodo, con su huella SHA-256 y la bitácora. Desde F-371 la cédula y el RUC buscan también los pedidos y los comprobantes del comprador sin cuenta (found solo si aparece alguno).';
