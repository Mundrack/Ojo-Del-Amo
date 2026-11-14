-- =====================================================================
-- G06 · Gerencia → Clientes y requerimientos de autoridad (R22; docs/21
-- G06, docs/25 §5.1, docs/06).
--
--   · customers_search y customer_record: ver a los clientes registrados y
--     su ficha (datos, pedidos, montos, sucursal, días y horas) a partir de
--     lo que ya existe por el contrato; abrir una ficha deja huella (quién,
--     cuándo, qué cliente). Los platos favoritos y los patrones por persona
--     solo con el consentimiento de cliente frecuente vigente (H16, H18) y
--     dentro de la ventana de DR23; sin él, nada por persona.
--   · authority_requests: el oficio de una autoridad (quién, número,
--     fundamento, fecha, plazo, alcance, titulares y periodo pedidos), quién
--     lo aprobó, el PDF en un bucket privado y la huella del archivo
--     entregado. Solo se registra lo que ya existe por otras finalidades
--     («por si lo pide una autoridad» no es una finalidad). La exportación
--     se limita a los titulares y al periodo pedidos (LOPDP art. 11), la
--     genera quien tiene customers.export y con MFA (aal2), y no se avisa al
--     titular de forma automática: lo decide el responsable.
--   · data_disclosures: el registro de comunicaciones (a quién se entregó
--     qué y cuándo, con la huella SHA-256 del archivo), solo inserción.
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Tablas
-- ---------------------------------------------------------------------
create table if not exists public.authority_requests (
  id                 uuid primary key default gen_random_uuid(),
  tenant_id          uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  authority          text not null check (char_length(btrim(authority)) between 2 and 120),
  reference          text not null check (char_length(btrim(reference)) between 1 and 80),
  legal_basis        text not null check (char_length(btrim(legal_basis)) between 3 and 300),
  requested_on       date not null,
  due_on             date,
  scope              text not null check (char_length(btrim(scope)) between 3 and 1000),
  -- Los titulares pedidos: [{kind: email|cedula|phone|account, value}].
  subjects           jsonb not null default '[]'::jsonb check (jsonb_typeof(subjects) = 'array'),
  period_from        date,
  period_to          date,
  status             text not null default 'registered'
                     check (status in ('registered', 'approved', 'delivered', 'rejected')),
  approved_by        uuid,
  approved_at        timestamptz,
  decision_note      text check (decision_note is null or char_length(decision_note) <= 300),
  -- El PDF del oficio, en el bucket privado authority-requests (sin policies).
  file_path          text unique,
  file_name          text check (file_name is null or char_length(file_name) between 1 and 120),
  file_mime          text check (file_mime is null or file_mime in ('application/pdf', 'image/jpeg', 'image/png')),
  file_size          int check (file_size is null or file_size between 1 and 10485760),
  file_sha256        text check (file_sha256 is null or file_sha256 ~ '^[0-9a-f]{64}$'),
  file_status        text not null default 'none'
                     check (file_status in ('none', 'uploading', 'pending_scan', 'clean', 'deleted')),
  file_note          text check (file_note is null or char_length(file_note) <= 300),
  file_removed_at    timestamptz,
  -- La última exportación generada (su huella manda en la entrega).
  last_export_sha256 text check (last_export_sha256 is null or last_export_sha256 ~ '^[0-9a-f]{64}$'),
  last_exported_at   timestamptz,
  last_export_found  int,
  last_export_orders int,
  notes              text check (notes is null or char_length(notes) <= 1000),
  created_by         uuid,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  check (due_on is null or due_on >= requested_on),
  check (period_from is null or period_to is null or period_to >= period_from)
);
create index if not exists authority_requests_tenant_idx on public.authority_requests (tenant_id, requested_on desc);
comment on table public.authority_requests is
  'G06: cada oficio de una autoridad que pide datos: qué pidió, quién lo aprobó, el PDF del oficio (bucket privado) y la huella de lo exportado.';

create table if not exists public.data_disclosures (
  id             uuid primary key default gen_random_uuid(),
  tenant_id      uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  request_id     uuid not null references public.authority_requests(id) on delete restrict,
  delivered_at   timestamptz not null default now(),
  delivered_by   uuid,
  recipient      text not null check (char_length(btrim(recipient)) between 2 and 120),
  channel        text not null check (channel in ('oficio', 'correo', 'presencial', 'sistema')),
  export_sha256  text not null check (export_sha256 ~ '^[0-9a-f]{64}$'),
  subjects_count int not null default 0,
  orders_count   int not null default 0,
  period_from    date,
  period_to      date,
  notes          text check (notes is null or char_length(notes) <= 500)
);
create index if not exists data_disclosures_request_idx on public.data_disclosures (request_id);
comment on table public.data_disclosures is
  'G06: el registro de comunicaciones (reglamento LOPDP art. 23): a quién se entregó qué y cuándo, con la huella del archivo. Solo se agregan filas.';

drop trigger if exists trg_data_disclosures_immutable on public.data_disclosures;
create trigger trg_data_disclosures_immutable
  before update or delete on public.data_disclosures
  for each row execute function public.assets_immutable();

alter table public.authority_requests enable row level security;
alter table public.data_disclosures enable row level security;
revoke all on public.authority_requests, public.data_disclosures from anon;
revoke insert, update, delete, truncate on public.authority_requests, public.data_disclosures from authenticated;
drop policy if exists authority_requests_read on public.authority_requests;
create policy authority_requests_read on public.authority_requests for select to authenticated
  using (tenant_id = public.current_tenant_id() and (select public.has_tenant_permission('customers.view')));
drop policy if exists data_disclosures_read on public.data_disclosures;
create policy data_disclosures_read on public.data_disclosures for select to authenticated
  using (tenant_id = public.current_tenant_id() and (select public.has_tenant_permission('customers.view')));

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('authority-requests', 'authority-requests', false, 10485760,
        array['application/pdf', 'image/jpeg', 'image/png'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- ---------------------------------------------------------------------
-- 2) Ayudantes: permiso para todo el negocio y, para exportar, MFA
-- ---------------------------------------------------------------------
create or replace function public.customers_guard(p_perm text, p_mfa boolean default false)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if not public.has_tenant_permission(p_perm) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para esto en Gerencia → Clientes.');
  end if;
  if p_mfa and coalesce(auth.jwt() ->> 'aal', 'aal1') <> 'aal2' then
    return jsonb_build_object('ok', false, 'error', 'mfa_required',
      'message', 'Entregar datos a una autoridad exige el segundo factor (MFA): vuelve a entrar con tu código.');
  end if;
  return null;
end $$;
revoke all on function public.customers_guard(text, boolean) from public, anon, authenticated;

-- Solo dígitos de un teléfono o una cédula (para comparar).
create or replace function public.digits_only(p text)
returns text
language sql immutable
as $$ select nullif(regexp_replace(coalesce(p, ''), '[^0-9]', '', 'g'), ''); $$;
revoke all on function public.digits_only(text) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) Buscar clientes registrados (customers.view): por nombre, correo,
--    teléfono o cédula exacta. Hasta 50.
-- ---------------------------------------------------------------------
create or replace function public.customers_search(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max   constant int := 50;
  c_min_q constant int := 2;
  v_guard jsonb := public.customers_guard('customers.view');
  v_q     text := left(btrim(coalesce(p->>'q', '')), 80);
  v_digits text := public.digits_only(p->>'q');
  v_rows  jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if char_length(v_q) < c_min_q then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe al menos dos letras o dígitos.');
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'full_name', x.full_name, 'email', x.email,
           'phone', x.phone, 'created_at', x.created_at, 'orders', x.orders, 'last_order', x.last_order)
           order by x.last_order desc nulls last, x.full_name), '[]'::jsonb)
    into v_rows
    from (select pr.id, pr.full_name, pr.email, pr.phone, pr.created_at,
                 (select count(*) from public.orders o where o.customer_id = pr.id) as orders,
                 (select max(o.created_at) from public.orders o where o.customer_id = pr.id) as last_order
            from public.profiles pr
           where pr.role = 'cliente'
             and (pr.full_name ilike '%' || v_q || '%' or pr.email ilike '%' || v_q || '%'
                  or (v_digits is not null and char_length(v_digits) >= 7 and public.digits_only(pr.phone) like '%' || v_digits || '%')
                  or (v_digits is not null and char_length(v_digits) = 10 and pr.cedula = v_digits))
           order by last_order desc nulls last, pr.full_name
           limit c_max) x;
  return jsonb_build_object('ok', true, 'data', v_rows);
end $$;
revoke all on function public.customers_search(jsonb) from public, anon;
grant execute on function public.customers_search(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 4) La ficha de un cliente (customers.view): deja huella en la bitácora.
--    Lo por persona (platos favoritos, patrón de días) solo con el
--    consentimiento de cliente frecuente vigente, con sus pedidos
--    posteriores a darlo y dentro de la ventana (unlink_old_loyalty).
-- ---------------------------------------------------------------------
create or replace function public.customer_record(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_recent   constant int := 20;
  c_top      constant int := 5;
  v_guard    jsonb := public.customers_guard('customers.view');
  v_id       uuid := public.try_uuid(p->>'id');
  v_reason   text := nullif(left(btrim(coalesce(p->>'reason', '')), 200), '');
  v_pr       public.profiles%rowtype;
  v_consent  timestamptz;
  v_window   int := coalesce(public.try_int((select value #>> '{}' from public.app_settings where key = 'loyalty_window_months')), 24);
  v_since    timestamptz;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_pr from public.profiles where id = v_id and role = 'cliente';
  if v_pr.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese cliente no existe.');
  end if;
  select c.granted_at into v_consent from public.customer_consents c
   where c.profile_id = v_id and c.purpose = 'cliente_frecuente' and c.withdrawn_at is null
   order by c.granted_at desc limit 1;
  v_since := greatest(coalesce(v_consent, 'infinity'::timestamptz), now() - make_interval(months => v_window));
  perform public.log_audit('customers.record_opened', 'profile', v_id::text,
    jsonb_build_object('reason', v_reason));
  return jsonb_build_object('ok', true,
    'customer', jsonb_build_object('id', v_pr.id, 'full_name', v_pr.full_name, 'email', v_pr.email,
      'phone', v_pr.phone, 'cedula', v_pr.cedula, 'created_at', v_pr.created_at,
      'consent_version', v_pr.consent_version, 'consent_at', v_pr.consent_at),
    'consents', (select coalesce(jsonb_agg(jsonb_build_object('purpose', c.purpose, 'granted_at', c.granted_at,
                   'withdrawn_at', c.withdrawn_at, 'channel', c.channel) order by c.granted_at desc), '[]'::jsonb)
                   from public.customer_consents c where c.profile_id = v_id),
    'stats', (select jsonb_build_object('orders', count(*), 'total', coalesce(round(sum(o.total), 2), 0),
                'first_order', min(o.created_at), 'last_order', max(o.created_at),
                'cancelled', count(*) filter (where o.status = 'cancelada'))
                from public.orders o where o.customer_id = v_id),
    'by_branch', (select coalesce(jsonb_agg(jsonb_build_object('branch', b.name, 'orders', x.n, 'total', x.t)
                    order by x.n desc), '[]'::jsonb)
                    from (select o.branch_id, count(*) as n, round(sum(o.total), 2) as t from public.orders o
                           where o.customer_id = v_id and o.status <> 'cancelada' group by o.branch_id) x
                    left join public.branches b on b.id = x.branch_id),
    'by_weekday', (select coalesce(jsonb_agg(jsonb_build_object('weekday', x.d, 'orders', x.n) order by x.d), '[]'::jsonb)
                     from (select extract(dow from (o.created_at at time zone 'America/Guayaquil'))::int as d, count(*) as n
                             from public.orders o where o.customer_id = v_id and o.status <> 'cancelada' group by 1) x),
    'by_hour', (select coalesce(jsonb_agg(jsonb_build_object('hour', x.h, 'orders', x.n) order by x.h), '[]'::jsonb)
                  from (select extract(hour from (o.created_at at time zone 'America/Guayaquil'))::int as h, count(*) as n
                          from public.orders o where o.customer_id = v_id and o.status <> 'cancelada' group by 1) x),
    'recent', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'created_at', o.created_at, 'total', o.total,
                 'status', o.status, 'order_type', o.order_type, 'payment_method', o.payment_method,
                 'branch', (select b.name from public.branches b where b.id = o.branch_id))
                 order by o.created_at desc), '[]'::jsonb)
                 from (select * from public.orders o where o.customer_id = v_id order by o.created_at desc limit c_recent) o),
    -- Solo con consentimiento: sus platos y su patrón, con lo posterior a darlo.
    'profile_allowed', v_consent is not null,
    'favorites', case when v_consent is null then null else
      (select coalesce(jsonb_agg(jsonb_build_object('item', x.item, 'units', x.units) order by x.units desc), '[]'::jsonb)
         from (select coalesce(m.name, oi.name) as item, sum(oi.quantity)::int as units
                 from public.orders o join public.order_items oi on oi.order_id = o.id
                 left join public.menu_items m on m.id = oi.menu_item_id
                where o.customer_id = v_id and o.status <> 'cancelada' and o.created_at > v_since
                group by 1 order by 2 desc limit c_top) x) end,
    'window_months', v_window);
end $$;
revoke all on function public.customer_record(jsonb) from public, anon;
grant execute on function public.customer_record(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 5) Los requerimientos de autoridad: registrar, decidir, exportar y
--    registrar la entrega. Registrar pide customers.export; decidir,
--    exportar y entregar piden además MFA (aal2).
-- ---------------------------------------------------------------------
create or replace function public.authority_subjects_error(p jsonb)
returns text
language plpgsql immutable
as $$
declare
  c_max constant int := 50;
  s jsonb; k text; v text;
begin
  if p is null or jsonb_typeof(p) <> 'array' or jsonb_array_length(p) = 0 then
    return 'Escribe al menos un titular (correo, cédula, teléfono o cuenta).';
  end if;
  if jsonb_array_length(p) > c_max then
    return 'Como mucho 50 titulares por requerimiento.';
  end if;
  for s in select e from jsonb_array_elements(p) e loop
    k := s->>'kind'; v := btrim(coalesce(s->>'value', ''));
    if k not in ('email', 'cedula', 'phone', 'account') or char_length(v) not between 3 and 120 then
      return 'Cada titular lleva su clase (correo, cédula, teléfono o cuenta) y su valor.';
    end if;
    if k = 'email' and v !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then return 'Un correo no es válido.'; end if;
    if k = 'cedula' and regexp_replace(v, '[^0-9]', '', 'g') !~ '^[0-9]{10}$' then return 'Una cédula no tiene 10 dígitos.'; end if;
    if k = 'phone' and char_length(regexp_replace(v, '[^0-9]', '', 'g')) not between 7 and 15 then return 'Un teléfono no es válido.'; end if;
    if k = 'account' and public.try_uuid(v) is null then return 'Una cuenta no es válida.'; end if;
  end loop;
  return null;
end $$;
revoke all on function public.authority_subjects_error(jsonb) from public, anon, authenticated;

create or replace function public.authority_request_save(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.customers_guard('customers.export');
  v_t     uuid := public.current_tenant_id();
  v_id    uuid := public.try_uuid(p->>'id');
  v_old   public.authority_requests%rowtype;
  v_err   text := public.authority_subjects_error(p->'subjects');
  v_from  date := public.try_date(p->>'period_from');
  v_to    date := public.try_date(p->>'period_to');
  v_req   date := public.try_date(p->>'requested_on');
  v_due   date := public.try_date(p->>'due_on');
begin
  if v_guard is not null then return v_guard; end if;
  if v_id is not null then
    select * into v_old from public.authority_requests where id = v_id and tenant_id = v_t for update;
    if v_old.id is null then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese requerimiento no existe.');
    end if;
    if v_old.status <> 'registered' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Un requerimiento decidido ya no se edita.');
    end if;
  end if;
  if char_length(btrim(coalesce(p->>'authority', ''))) < 2 or char_length(btrim(coalesce(p->>'reference', ''))) < 1
     or char_length(btrim(coalesce(p->>'legal_basis', ''))) < 3 or char_length(btrim(coalesce(p->>'scope', ''))) < 3 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe la autoridad, el número del oficio, el fundamento y el alcance pedido.');
  end if;
  if v_req is null or (v_due is not null and v_due < v_req) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe la fecha del oficio (y un plazo posterior, si lo hay).');
  end if;
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  if (v_from is null) <> (v_to is null) or (v_from is not null and v_to < v_from) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El periodo pedido lleva las dos fechas, en orden.');
  end if;
  if v_old.id is null then
    insert into public.authority_requests (authority, reference, legal_basis, requested_on, due_on, scope, subjects,
      period_from, period_to, notes, created_by)
    values (left(btrim(p->>'authority'), 120), left(btrim(p->>'reference'), 80), left(btrim(p->>'legal_basis'), 300),
      v_req, v_due, left(btrim(p->>'scope'), 1000), p->'subjects', v_from, v_to,
      nullif(left(btrim(coalesce(p->>'notes', '')), 1000), ''), auth.uid())
    returning id into v_id;
    perform public.log_audit('authority.request_registered', 'authority_request', v_id::text,
      jsonb_build_object('authority', left(btrim(p->>'authority'), 120), 'reference', left(btrim(p->>'reference'), 80),
                         'subjects', jsonb_array_length(p->'subjects')));
  else
    update public.authority_requests set authority = left(btrim(p->>'authority'), 120),
      reference = left(btrim(p->>'reference'), 80), legal_basis = left(btrim(p->>'legal_basis'), 300),
      requested_on = v_req, due_on = v_due, scope = left(btrim(p->>'scope'), 1000), subjects = p->'subjects',
      period_from = v_from, period_to = v_to, notes = nullif(left(btrim(coalesce(p->>'notes', '')), 1000), ''),
      updated_at = now()
     where id = v_id;
    perform public.log_audit('authority.request_updated', 'authority_request', v_id::text, '{}'::jsonb);
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.authority_request_save(jsonb) from public, anon;
grant execute on function public.authority_request_save(jsonb) to authenticated;

-- Aprobar o rechazar (customers.export + MFA): quién y cuándo quedan en la fila.
create or replace function public.authority_request_decide(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.customers_guard('customers.export', true);
  v_id    uuid := public.try_uuid(p->>'id');
  v_ok    boolean := case when p->>'approve' in ('true', 'false') then (p->>'approve')::boolean end;
  v_note  text := nullif(left(btrim(coalesce(p->>'note', '')), 300), '');
  v_req   public.authority_requests%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_req from public.authority_requests where id = v_id and tenant_id = public.current_tenant_id() for update;
  if v_req.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese requerimiento no existe.');
  end if;
  if v_req.status <> 'registered' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese requerimiento ya se decidió.');
  end if;
  if v_ok is null or (not v_ok and v_note is null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Di si se aprueba; un rechazo lleva su motivo.');
  end if;
  update public.authority_requests set status = case when v_ok then 'approved' else 'rejected' end,
    approved_by = auth.uid(), approved_at = now(), decision_note = v_note, updated_at = now()
   where id = v_id;
  perform public.log_audit(case when v_ok then 'authority.request_approved' else 'authority.request_rejected' end,
    'authority_request', v_id::text, jsonb_build_object('note', v_note));
  return jsonb_build_object('ok', true, 'status', case when v_ok then 'approved' else 'rejected' end);
end $$;
revoke all on function public.authority_request_decide(jsonb) from public, anon;
grant execute on function public.authority_request_decide(jsonb) to authenticated;

-- Lo de un titular dentro de un periodo: lo que ya existe por el contrato
-- (cuenta, pedidos con sus líneas y entrega, facturas). Nunca lo interno
-- del negocio (stock, quién cobró, el costo del motorizado) ni terceros.
create or replace function public.authority_subject_data(p_profile uuid, p_phone text, p_from date, p_to date)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  with o as (
    select o.* from public.orders o
     where ((p_profile is not null and o.customer_id = p_profile)
            or (p_phone is not null and public.digits_only(o.customer_phone) = p_phone))
       and (p_from is null or o.created_at >= (p_from::timestamp at time zone 'America/Guayaquil'))
       and (p_to is null or o.created_at < ((p_to + 1)::timestamp at time zone 'America/Guayaquil')))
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
                  'buyer_id', i.buyer_id, 'buyer_name', i.buyer_name) order by i.issue_date)
                  from public.electronic_invoices i join o on o.id = i.order_id), '[]'::jsonb),
    'orders_count', (select count(*) from o));
$$;
revoke all on function public.authority_subject_data(uuid, text, date, date) from public, anon, authenticated;

-- Exportar (customers.export + MFA): solo los titulares y el periodo
-- pedidos. Devuelve el archivo como texto (JSON) y su huella SHA-256, que
-- queda en la fila: el navegador guarda ese texto tal cual.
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
    v_pr := null; v_phone := null;
    case v_s->>'kind'
      when 'email' then
        select pr.id into v_pr from public.profiles pr where lower(pr.email) = lower(btrim(v_s->>'value')) limit 1;
      when 'cedula' then
        select pr.id into v_pr from public.profiles pr where pr.cedula = public.digits_only(v_s->>'value') limit 1;
      when 'account' then
        select pr.id into v_pr from public.profiles pr where pr.id = public.try_uuid(v_s->>'value') and pr.role = 'cliente';
      when 'phone' then
        v_phone := public.digits_only(v_s->>'value');
        select pr.id into v_pr from public.profiles pr where public.digits_only(pr.phone) = v_phone limit 1;
      else
        null;
    end case;
    if v_pr is null and v_phone is null then
      v_out := v_out || jsonb_build_object('subject', v_s, 'found', false);
      continue;
    end if;
    v_data := public.authority_subject_data(v_pr, v_phone, v_req.period_from, v_req.period_to);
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
revoke all on function public.authority_request_export(jsonb) from public, anon;
grant execute on function public.authority_request_export(jsonb) to authenticated;

-- Registrar la entrega (customers.export + MFA): a quién, por dónde y la
-- huella del archivo entregado, que debe ser la de la última exportación.
create or replace function public.authority_request_deliver(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.customers_guard('customers.export', true);
  v_req   public.authority_requests%rowtype;
  v_hash  text := lower(btrim(coalesce(p->>'sha256', '')));
  v_rec   text := left(btrim(coalesce(p->>'recipient', '')), 120);
  v_ch    text := coalesce(p->>'channel', '');
  v_id    uuid;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_req from public.authority_requests where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id() for update;
  if v_req.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese requerimiento no existe.');
  end if;
  if v_req.status not in ('approved', 'delivered') or v_req.last_export_sha256 is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Primero aprueba y exporta el archivo.');
  end if;
  if v_hash <> v_req.last_export_sha256 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La huella no es la del último archivo exportado: vuelve a exportar o revisa el archivo.');
  end if;
  if char_length(v_rec) < 2 or v_ch not in ('oficio', 'correo', 'presencial', 'sistema') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe a quién se entregó y por dónde.');
  end if;
  insert into public.data_disclosures (request_id, delivered_by, recipient, channel, export_sha256, subjects_count,
    orders_count, period_from, period_to, notes)
  values (v_req.id, auth.uid(), v_rec, v_ch, v_hash, jsonb_array_length(v_req.subjects),
    coalesce(v_req.last_export_orders, 0), v_req.period_from, v_req.period_to,
    nullif(left(btrim(coalesce(p->>'notes', '')), 500), ''))
  returning id into v_id;
  update public.authority_requests set status = 'delivered', updated_at = now() where id = v_req.id;
  perform public.log_audit('authority.delivered', 'authority_request', v_req.id::text,
    jsonb_build_object('disclosure_id', v_id, 'recipient', v_rec, 'channel', v_ch, 'sha256', v_hash));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.authority_request_deliver(jsonb) from public, anon;
grant execute on function public.authority_request_deliver(jsonb) to authenticated;

-- La lista de requerimientos con sus entregas (customers.view).
create or replace function public.authority_requests_list()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max   constant int := 200;
  v_guard jsonb := public.customers_guard('customers.view');
begin
  if v_guard is not null then return v_guard; end if;
  return jsonb_build_object('ok', true,
    'can_export', public.has_tenant_permission('customers.export'),
    'can_release', public.is_admin(),
    'mfa', coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2',
    'data', (select coalesce(jsonb_agg((to_jsonb(r) - 'tenant_id' - 'file_path') || jsonb_build_object(
               'disclosures', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'delivered_at', d.delivered_at,
                                 'recipient', d.recipient, 'channel', d.channel, 'export_sha256', d.export_sha256,
                                 'subjects_count', d.subjects_count, 'orders_count', d.orders_count, 'notes', d.notes)
                                 order by d.delivered_at desc), '[]'::jsonb)
                                 from public.data_disclosures d where d.request_id = r.id))
               order by r.requested_on desc, r.created_at desc), '[]'::jsonb)
               from (select * from public.authority_requests where tenant_id = public.current_tenant_id()
                      order by requested_on desc, created_at desc limit c_max) r));
end $$;
revoke all on function public.authority_requests_list() from public, anon;
grant execute on function public.authority_requests_list() to authenticated;

-- ---------------------------------------------------------------------
-- 6) El PDF del oficio (el camino de G10: bucket privado sin policies y
--    la Edge Function authority-requests)
-- ---------------------------------------------------------------------
create or replace function public.authority_file_prepare(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_bytes constant int := 10485760;
  v_guard jsonb := public.customers_guard('customers.export');
  v_req   public.authority_requests%rowtype;
  v_mime  text := coalesce(p->>'mime', '');
  v_size  int := public.try_int(p->>'size');
  v_name  text := left(regexp_replace(btrim(coalesce(p->>'file_name', '')), '[^A-Za-z0-9._ -]', '_', 'g'), 120);
  v_path  text;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_req from public.authority_requests where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id() for update;
  if v_req.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese requerimiento no existe.');
  end if;
  if v_req.file_status in ('pending_scan', 'clean') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese requerimiento ya tiene su oficio.');
  end if;
  if v_mime not in ('application/pdf', 'image/jpeg', 'image/png') or v_size is null or v_size not between 1 and c_max_bytes
     or char_length(v_name) < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Solo PDF, JPEG o PNG de hasta 10 MB.');
  end if;
  v_path := public.current_tenant_id() || '/' || v_req.id || '/oficio/' || gen_random_uuid()
            || case v_mime when 'application/pdf' then '.pdf' when 'image/jpeg' then '.jpg' else '.png' end;
  update public.authority_requests set file_path = v_path, file_name = v_name, file_mime = v_mime, file_size = v_size,
    file_sha256 = null, file_status = 'uploading', file_note = null, file_removed_at = null, updated_at = now()
   where id = v_req.id;
  return jsonb_build_object('ok', true, 'id', v_req.id, 'path', v_path);
end $$;
revoke all on function public.authority_file_prepare(jsonb) from public, anon;
grant execute on function public.authority_file_prepare(jsonb) to authenticated;

create or replace function public.authority_file_finalize_authorize(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.customers_guard('customers.export');
  v_req   public.authority_requests%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_req from public.authority_requests where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id();
  if v_req.id is null or v_req.file_status <> 'uploading' then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese oficio no está esperando su archivo.');
  end if;
  return jsonb_build_object('ok', true, 'path', v_req.file_path, 'mime', v_req.file_mime);
end $$;
revoke all on function public.authority_file_finalize_authorize(jsonb) from public, anon;
grant execute on function public.authority_file_finalize_authorize(jsonb) to authenticated;

-- Solo service_role (la Edge Function).
create or replace function public.authority_file_finalize(p_id uuid, p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_ok boolean := coalesce((p->>'ok')::boolean, false);
begin
  update public.authority_requests set
    file_status = case when v_ok then 'pending_scan' else 'deleted' end,
    file_sha256 = case when v_ok then lower(p->>'sha256') end,
    file_size = coalesce(public.try_int(p->>'size'), file_size),
    file_note = left(p->>'note', 300),
    file_removed_at = case when v_ok or not coalesce((p->>'removed')::boolean, false) then null else now() end,
    updated_at = now()
  where id = p_id and file_status = 'uploading';
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese oficio ya se cerró.');
  end if;
  insert into public.audit_log (actor, action, target_type, target_id, detail)
  values ((select created_by from public.authority_requests where id = p_id),
          case when v_ok then 'authority.file_uploaded' else 'authority.file_rejected' end,
          'authority_request', p_id::text, jsonb_build_object('note', left(p->>'note', 120)));
  return jsonb_build_object('ok', true, 'status', case when v_ok then 'pending_scan' else 'deleted' end);
end $$;
revoke all on function public.authority_file_finalize(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.authority_file_finalize(uuid, jsonb) to service_role;

-- Interino hasta DR37: el dueño libera el archivo revisado.
create or replace function public.authority_file_release(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id   uuid := public.try_uuid(p->>'id');
  v_note text := btrim(coalesce(p->>'note', ''));
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Mientras no haya antivirus (DR37), solo el dueño libera un archivo.');
  end if;
  if char_length(v_note) not between 5 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe cómo lo revisaste.');
  end if;
  update public.authority_requests set file_status = 'clean', file_note = v_note, updated_at = now()
   where id = v_id and file_status = 'pending_scan' and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese oficio no está en revisión.');
  end if;
  perform public.log_audit('authority.file_released', 'authority_request', v_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.authority_file_release(jsonb) from public, anon;
grant execute on function public.authority_file_release(jsonb) to authenticated;

-- Abrir el oficio (customers.view, con motivo y huella).
create or replace function public.authority_file_open(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.customers_guard('customers.view');
  v_req    public.authority_requests%rowtype;
  v_reason text := btrim(coalesce(p->>'reason', ''));
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_req from public.authority_requests where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id();
  if v_req.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese requerimiento no existe.');
  end if;
  if v_req.file_status <> 'clean' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese oficio todavía no está liberado (en revisión) o no existe.');
  end if;
  if char_length(v_reason) not between 5 and 200 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe para qué necesitas abrirlo.');
  end if;
  perform public.log_audit('authority.file_opened', 'authority_request', v_req.id::text, jsonb_build_object('reason', v_reason));
  return jsonb_build_object('ok', true, 'path', v_req.file_path);
end $$;
revoke all on function public.authority_file_open(jsonb) from public, anon;
grant execute on function public.authority_file_open(jsonb) to authenticated;

-- Lo que receipt-cleanup borra del bucket: subidas a medias de más de un
-- día y archivos descartados. Un oficio liberado se conserva con el registro.
create or replace function public.authority_files_to_remove(p_limit int)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'path', x.file_path)), '[]'::jsonb) from (
    select r.id, r.file_path from public.authority_requests r
     where r.file_path is not null and r.file_removed_at is null
       and (r.file_status = 'deleted' or (r.file_status = 'uploading' and r.updated_at < now() - interval '1 day'))
     order by r.updated_at limit greatest(least(coalesce(p_limit, 50), 200), 1)) x;
$$;
revoke all on function public.authority_files_to_remove(int) from public, anon, authenticated;
grant execute on function public.authority_files_to_remove(int) to service_role;
create or replace function public.authority_files_mark_removed(p_ids uuid[])
returns int
language plpgsql security definer
set search_path = public
as $$
declare v_count int;
begin
  update public.authority_requests set file_removed_at = now(), file_status = 'deleted', updated_at = now()
   where id = any(p_ids) and file_removed_at is null;
  get diagnostics v_count = row_count;
  return v_count;
end $$;
revoke all on function public.authority_files_mark_removed(uuid[]) from public, anon, authenticated;
grant execute on function public.authority_files_mark_removed(uuid[]) to service_role;
