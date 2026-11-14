-- =====================================================================
-- G15b · Activos fijos 2: bajas, impuesto diferido, documentos, reportes y
-- toma física (R29; docs/21 G15b, docs/25 §5.8, docs/37).
--
--   · asset_disposals: venta (con factura), desecho, donación, robo o
--     siniestro (con denuncia); la ganancia o pérdida contable y la fiscal
--     y la diferencia temporaria que se revierte; los meses anteriores a la
--     baja deben estar cerrados; una baja no se deshace (B14);
--   · asset_documents en el bucket privado asset-documents, sin policies:
--     solo la Edge Function asset-documents, después de que la base diga
--     que sí (el mismo camino de G10, _shared/private-files.ts); se
--     conservan 7 años después de terminar la deducción (o de la baja);
--   · asset_year_closes + deferred_tax_ledger: por ejercicio y RUC, la
--     diferencia temporaria que nace (exceso sobre el tope) y la que se
--     revierte (recuperación y bajas), con el impuesto a la tarifa del
--     negocio; solo para bienes disponibles desde 2023;
--   · asset_counts + asset_count_items: la toma física anual (el código QR
--     de la etiqueta abre el bien y lo marca visto); al cerrar, lo que no
--     se vio queda como «faltante» en la historia del bien;
--   · los asientos en borrador del libro diario (G16): la depreciación de
--     cada mes cerrado (depreciation_period), la baja y el impuesto
--     diferido (asset_event), con sus roles y cuentas nuevas;
--   · asset_reports: el movimiento por clase, la conciliación tributaria y
--     la base para el 1,5 por mil de Quito.
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Retención de los documentos del activo (Código Tributario)
-- ---------------------------------------------------------------------
insert into public.legal_parameters (key, label, value_kind, unit, affects) values
  ('asset_record_retention_years', 'Años que se conservan los documentos de un activo tras terminar su deducción',
   'number', 'años', '{activos}')
on conflict (key) do nothing;
do $$
begin
  if not exists (select 1 from public.legal_parameter_versions where key = 'asset_record_retention_years' and scope = 'EC') then
    insert into public.legal_parameter_versions (key, scope, value, applies_from, legal_basis, status, provisional,
      justification, approved_at)
    values ('asset_record_retention_years', 'EC', '7'::jsonb, date '2016-01-01',
      'Código Tributario, arts. 55 y 96 (registros que respaldan lo declarado)', 'approved', true,
      'Valor de arranque de G15b (2026-10-13); lo confirma el contador.', now());
  end if;
end $$;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('asset-documents', 'asset-documents', false, 10485760,
        array['application/pdf', 'image/jpeg', 'image/png'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- ---------------------------------------------------------------------
-- 2) Tablas
-- ---------------------------------------------------------------------
create table if not exists public.asset_disposals (
  asset_id               uuid primary key references public.fixed_assets(id) on delete cascade,
  tenant_id              uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  legal_entity_id        uuid not null references public.legal_entities(id) on delete restrict,
  branch_id              uuid not null references public.branches(id) on delete restrict,
  kind                   text not null check (kind in ('sale', 'scrap', 'donation', 'theft', 'loss')),
  disposed_on            date not null,
  sale_price             numeric(12,2) not null default 0 check (sale_price >= 0),
  -- A qué cuenta entra el dinero de la venta (Caja, Bancos…); vacía: «Cobros por identificar».
  counterpart_account_id uuid references public.ledger_accounts(id) on delete restrict,
  invoice_number         text check (invoice_number is null or char_length(invoice_number) <= 30),
  police_report          text check (police_report is null or char_length(police_report) <= 80),
  notes                  text check (notes is null or char_length(notes) <= 500),
  cost                   numeric(12,2) not null,
  book_accumulated       numeric(12,2) not null,
  book_value             numeric(12,2) not null,
  deductible_accumulated numeric(12,2) not null,
  fiscal_value           numeric(12,2) not null,
  book_gain_loss         numeric(12,2) not null,
  fiscal_gain_loss       numeric(12,2) not null,
  -- La diferencia temporaria abierta que se revierte con la baja (pregunta 16 de docs/25 §8).
  temporary_reversed     numeric(12,2) not null default 0,
  created_by             uuid,
  created_at             timestamptz not null default now()
);
comment on table public.asset_disposals is
  'G15b: la baja de un bien con sus cifras congeladas (contables y fiscales). No se deshace: un error se corrige con el contador.';

create table if not exists public.asset_documents (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  asset_id        uuid not null references public.fixed_assets(id) on delete restrict,
  doc_type        text not null check (doc_type in ('invoice', 'photo', 'warranty', 'disposal_act', 'police_report', 'other')),
  -- Ruta sin datos personales: <tenant>/<bien>/<tipo>/<uuid>.<ext>.
  file_path       text not null unique,
  file_name       text not null check (char_length(file_name) between 1 and 120),
  mime            text not null check (mime in ('application/pdf', 'image/jpeg', 'image/png')),
  size_bytes      int check (size_bytes is null or size_bytes between 1 and 10485760),
  sha256          text check (sha256 is null or sha256 ~ '^[0-9a-f]{64}$'),
  status          text not null default 'uploading'
                  check (status in ('uploading', 'pending_scan', 'clean', 'infected', 'deleted')),
  status_note     text check (status_note is null or char_length(status_note) <= 300),
  uploaded_by     uuid,
  uploaded_at     timestamptz not null default now(),
  released_by     uuid,
  released_at     timestamptz,
  deleted_at      timestamptz,
  file_removed_at timestamptz
);
create index if not exists asset_documents_asset_idx on public.asset_documents (asset_id);
comment on table public.asset_documents is
  'G15b: la ficha de cada archivo del bien (factura, fotos, garantía, acta de baja, denuncia); el archivo vive en un bucket privado sin policies.';

create table if not exists public.asset_year_closes (
  id                  uuid primary key default gen_random_uuid(),
  tenant_id           uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  legal_entity_id     uuid not null references public.legal_entities(id) on delete restrict,
  fiscal_year         smallint not null check (fiscal_year between 2000 and 2100),
  rate                numeric(5,2) not null,
  assets              int not null default 0,
  temporary_generated numeric(12,2) not null default 0,
  temporary_reversed  numeric(12,2) not null default 0,
  tax_generated       numeric(12,2) not null default 0,
  tax_reversed        numeric(12,2) not null default 0,
  closed_at           timestamptz not null default now(),
  closed_by           uuid,
  unique (legal_entity_id, fiscal_year)
);
comment on table public.asset_year_closes is
  'G15b: el cierre del ejercicio de activos por RUC: la diferencia temporaria que nació y la que se revirtió, con su impuesto diferido.';

create table if not exists public.deferred_tax_ledger (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  year_close_id   uuid not null references public.asset_year_closes(id) on delete cascade,
  legal_entity_id uuid not null references public.legal_entities(id) on delete restrict,
  asset_id        uuid not null references public.fixed_assets(id) on delete restrict,
  fiscal_year     smallint not null,
  generated       numeric(12,2) not null default 0 check (generated >= 0),
  reversed        numeric(12,2) not null default 0 check (reversed >= 0),
  rate            numeric(5,2) not null,
  tax_generated   numeric(12,2) not null default 0,
  tax_reversed    numeric(12,2) not null default 0,
  source          text not null check (source in ('depreciation', 'disposal', 'both')),
  unique (asset_id, fiscal_year)
);
create index if not exists deferred_tax_ledger_close_idx on public.deferred_tax_ledger (year_close_id);
comment on table public.deferred_tax_ledger is
  'G15b: por bien y ejercicio, la diferencia temporaria generada (exceso sobre el tope) y revertida (recuperación o baja) y su impuesto diferido.';

create table if not exists public.asset_counts (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  fiscal_year smallint not null check (fiscal_year between 2000 and 2100),
  branch_id   uuid references public.branches(id) on delete restrict,
  note        text check (note is null or char_length(note) <= 300),
  started_by  uuid,
  started_at  timestamptz not null default now(),
  closed_by   uuid,
  closed_at   timestamptz,
  found       int,
  missing     int
);
create unique index if not exists asset_counts_open_uidx on public.asset_counts (tenant_id) where closed_at is null;
comment on table public.asset_counts is 'G15b: la toma física anual (una abierta a la vez por negocio); cerrada, no cambia.';

create table if not exists public.asset_count_items (
  count_id  uuid not null references public.asset_counts(id) on delete cascade,
  asset_id  uuid not null references public.fixed_assets(id) on delete cascade,
  tenant_id uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  seen_at   timestamptz not null default now(),
  seen_by   uuid,
  condition text not null default 'ok' check (condition in ('ok', 'damaged')),
  note      text check (note is null or char_length(note) <= 200),
  primary key (count_id, asset_id)
);

-- Lo que nunca cambia (B14): bajas, cierres del ejercicio y su libro, lo
-- visto en una toma; una toma cerrada tampoco.
drop trigger if exists trg_asset_disposals_immutable on public.asset_disposals;
create trigger trg_asset_disposals_immutable
  before update or delete on public.asset_disposals
  for each row execute function public.assets_immutable();
drop trigger if exists trg_asset_year_closes_immutable on public.asset_year_closes;
create trigger trg_asset_year_closes_immutable
  before update or delete on public.asset_year_closes
  for each row execute function public.assets_immutable();
drop trigger if exists trg_deferred_tax_ledger_immutable on public.deferred_tax_ledger;
create trigger trg_deferred_tax_ledger_immutable
  before update or delete on public.deferred_tax_ledger
  for each row execute function public.assets_immutable();
drop trigger if exists trg_asset_count_items_immutable on public.asset_count_items;
create trigger trg_asset_count_items_immutable
  before update or delete on public.asset_count_items
  for each row execute function public.assets_immutable();
create or replace function public.asset_counts_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if old.closed_at is not null then
    raise exception 'Una toma física cerrada no se cambia ni se borra.' using errcode = 'check_violation';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
revoke all on function public.asset_counts_guard() from public, anon, authenticated;
drop trigger if exists trg_asset_counts_guard on public.asset_counts;
create trigger trg_asset_counts_guard
  before update or delete on public.asset_counts
  for each row execute function public.asset_counts_guard();

alter table public.asset_disposals enable row level security;
alter table public.asset_documents enable row level security;
alter table public.asset_year_closes enable row level security;
alter table public.deferred_tax_ledger enable row level security;
alter table public.asset_counts enable row level security;
alter table public.asset_count_items enable row level security;
revoke all on public.asset_disposals, public.asset_documents, public.asset_year_closes, public.deferred_tax_ledger,
  public.asset_counts, public.asset_count_items from anon;
revoke insert, update, delete, truncate on public.asset_disposals, public.asset_documents, public.asset_year_closes,
  public.deferred_tax_ledger, public.asset_counts, public.asset_count_items from authenticated;
do $$
declare t text;
begin
  foreach t in array array['asset_disposals', 'asset_documents', 'asset_year_closes', 'deferred_tax_ledger',
                           'asset_counts', 'asset_count_items'] loop
    execute format('drop policy if exists %I_read on public.%I', t, t);
    execute format('create policy %I_read on public.%I for select to authenticated
                      using (tenant_id = public.current_tenant_id() and (select public.has_tenant_permission(''assets.view'')))',
                   t, t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 3) La baja (assets.manage)
-- ---------------------------------------------------------------------
-- Los meses anteriores al de la baja deben estar cerrados (el bien deprecia
-- hasta el mes anterior); las cifras quedan congeladas en la fila. La
-- ganancia o pérdida contable sale del valor en libros; la fiscal, del costo
-- sin el revalúo menos lo deducido. La diferencia temporaria abierta se
-- revierte entera en el ejercicio de la baja (provisional, pregunta 16).
create or replace function public.asset_dispose(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard   jsonb := public.asset_guard('assets.manage');
  v_t       uuid := public.current_tenant_id();
  v_today   date := (now() at time zone 'America/Guayaquil')::date;
  v_a       public.fixed_assets%rowtype;
  v_s       public.asset_settings%rowtype;
  v_kind    text := coalesce(p->>'kind', '');
  v_on      date := public.try_date(p->>'disposed_on');
  v_price   numeric := coalesce(public.try_numeric(p->>'sale_price'), 0);
  v_account uuid := public.try_uuid(p->>'counterpart_account_id');
  v_report  text := nullif(left(btrim(coalesce(p->>'police_report', '')), 80), '');
  v_invoice text := nullif(left(btrim(coalesce(p->>'invoice_number', '')), 30), '');
  v_notes   text := nullif(left(btrim(coalesce(p->>'notes', '')), 500), '');
  v_month   date;
  v_next    date;
  v_bal     record;
  v_temp    numeric;
  v_fiscal  numeric;
  v_book    numeric;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_a from public.fixed_assets where id = public.try_uuid(p->>'id') and tenant_id = v_t for update;
  if v_a.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese bien no existe.');
  end if;
  if v_a.status <> 'active' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese bien ya fue dado de baja.');
  end if;
  if v_kind not in ('sale', 'scrap', 'donation', 'theft', 'loss') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el tipo de baja.');
  end if;
  if v_on is null or v_on > v_today or v_on < v_a.available_for_use_on then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La fecha de la baja va desde que el bien quedó disponible hasta hoy.');
  end if;
  if v_price < 0 or v_price <> round(v_price, 2) or (v_kind <> 'sale' and v_price > 0) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El precio de venta solo va en una venta.');
  end if;
  if v_kind in ('theft', 'loss') and v_report is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Un robo o un siniestro llevan el número de la denuncia.');
  end if;
  if v_account is not null and not exists (select 1 from public.ledger_accounts a
       where a.id = v_account and a.tenant_id = v_t and a.type = 'asset' and a.is_postable and a.active) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La cuenta a la que entra el dinero debe ser una cuenta de activo del plan (Caja, Bancos…).');
  end if;
  if exists (select 1 from public.fixed_assets c where c.parent_asset_id = v_a.id and c.status = 'active') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Primero da de baja sus componentes.');
  end if;
  v_month := date_trunc('month', v_on::timestamp)::date;
  select * into v_s from public.asset_settings where tenant_id = v_t;
  if v_a.useful_life_months is not null then
    select coalesce((max(period) + interval '1 month')::date, v_s.start_period) into v_next
      from public.depreciation_periods where tenant_id = v_t;
    if v_s.start_period is not null and v_month > v_s.start_period and (v_next is null or v_next < v_month) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', format('Antes de la baja cierra la depreciación hasta %s (el bien deprecia hasta el mes anterior a la baja).',
                          to_char(v_month - 1, 'MM/YYYY')));
    end if;
  end if;
  perform pg_advisory_xact_lock(hashtext('ojo.assets_close:' || v_t::text));
  select * into v_bal from public.asset_balances() b where b.asset_id = v_a.id;
  select coalesce(sum(s.temporary_difference), 0) into v_temp
    from public.asset_schedule(v_a.id) s where s.period < v_month;
  v_book := v_a.cost - v_bal.book_accumulated;
  v_fiscal := v_a.cost - v_a.revaluation_amount - v_bal.deductible_accumulated;
  insert into public.asset_disposals (asset_id, legal_entity_id, branch_id, kind, disposed_on, sale_price,
    counterpart_account_id, invoice_number, police_report, notes, cost, book_accumulated, book_value,
    deductible_accumulated, fiscal_value, book_gain_loss, fiscal_gain_loss, temporary_reversed, created_by)
  values (v_a.id, v_a.legal_entity_id, v_a.branch_id, v_kind, v_on, v_price, v_account, v_invoice, v_report, v_notes,
    v_a.cost, v_bal.book_accumulated, v_book, v_bal.deductible_accumulated, v_fiscal, v_price - v_book,
    v_price - v_fiscal, greatest(v_temp, 0), auth.uid());
  update public.fixed_assets set status = 'disposed', disposed_on = v_on, updated_at = now() where id = v_a.id;
  insert into public.asset_events (asset_id, actor, event, details)
  values (v_a.id, auth.uid(), 'disposed', jsonb_build_object('kind', v_kind, 'disposed_on', v_on, 'sale_price', v_price,
    'book_gain_loss', v_price - v_book));
  perform public.log_audit('assets.disposed', 'fixed_asset', v_a.id::text,
    jsonb_build_object('code', v_a.code, 'kind', v_kind, 'disposed_on', v_on, 'sale_price', v_price));
  return jsonb_build_object('ok', true, 'book_value', v_book, 'fiscal_value', v_fiscal,
    'book_gain_loss', v_price - v_book, 'fiscal_gain_loss', v_price - v_fiscal, 'temporary_reversed', greatest(v_temp, 0));
end $$;
revoke all on function public.asset_dispose(jsonb) from public, anon;
grant execute on function public.asset_dispose(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 4) Los documentos del bien (el camino de G10)
-- ---------------------------------------------------------------------
create or replace function public.asset_document_prepare(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_bytes constant int := 10485760;
  v_guard jsonb := public.asset_guard('assets.manage');
  v_asset uuid := public.try_uuid(p->>'asset_id');
  v_type  text := coalesce(p->>'doc_type', '');
  v_mime  text := coalesce(p->>'mime', '');
  v_size  int := public.try_int(p->>'size');
  v_name  text := left(regexp_replace(btrim(coalesce(p->>'file_name', '')), '[^A-Za-z0-9._ -]', '_', 'g'), 120);
  v_id    uuid := gen_random_uuid();
  v_path  text;
begin
  if v_guard is not null then return v_guard; end if;
  if not exists (select 1 from public.fixed_assets a where a.id = v_asset and a.tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese bien no existe.');
  end if;
  if v_type not in ('invoice', 'photo', 'warranty', 'disposal_act', 'police_report', 'other') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el tipo de documento.');
  end if;
  if v_mime not in ('application/pdf', 'image/jpeg', 'image/png') or v_size is null or v_size not between 1 and c_max_bytes
     or char_length(v_name) < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Solo PDF, JPEG o PNG de hasta 10 MB.');
  end if;
  v_path := public.current_tenant_id() || '/' || v_asset || '/' || v_type || '/' || v_id
            || case v_mime when 'application/pdf' then '.pdf' when 'image/jpeg' then '.jpg' else '.png' end;
  insert into public.asset_documents (id, asset_id, doc_type, file_path, file_name, mime, size_bytes, uploaded_by)
  values (v_id, v_asset, v_type, v_path, v_name, v_mime, v_size, auth.uid());
  return jsonb_build_object('ok', true, 'id', v_id, 'path', v_path);
end $$;
revoke all on function public.asset_document_prepare(jsonb) from public, anon;
grant execute on function public.asset_document_prepare(jsonb) to authenticated;

create or replace function public.asset_document_finalize_authorize(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_doc   public.asset_documents%rowtype;
  v_guard jsonb := public.asset_guard('assets.manage');
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_doc from public.asset_documents
   where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id();
  if v_doc.id is null or v_doc.status <> 'uploading' then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese documento no está esperando su archivo.');
  end if;
  return jsonb_build_object('ok', true, 'path', v_doc.file_path, 'mime', v_doc.mime);
end $$;
revoke all on function public.asset_document_finalize_authorize(jsonb) from public, anon;
grant execute on function public.asset_document_finalize_authorize(jsonb) to authenticated;

-- Solo service_role (la Edge Function), con lo que midió del archivo.
create or replace function public.asset_document_finalize(p_id uuid, p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_ok boolean := coalesce((p->>'ok')::boolean, false);
        v_asset uuid;
begin
  update public.asset_documents set
    status = case when v_ok then 'pending_scan' else 'deleted' end,
    sha256 = case when v_ok then lower(p->>'sha256') end,
    size_bytes = coalesce(public.try_int(p->>'size'), size_bytes),
    status_note = left(p->>'note', 300),
    deleted_at = case when v_ok then null else now() end,
    file_removed_at = case when v_ok or not coalesce((p->>'removed')::boolean, false) then null else now() end
  where id = p_id and status = 'uploading'
  returning asset_id into v_asset;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese documento ya se cerró.');
  end if;
  if v_ok then
    insert into public.asset_events (asset_id, actor, event, details)
    values (v_asset, (select uploaded_by from public.asset_documents where id = p_id), 'document_added',
            jsonb_build_object('document_id', p_id));
  end if;
  insert into public.audit_log (actor, action, target_type, target_id, detail)
  values ((select uploaded_by from public.asset_documents where id = p_id),
          case when v_ok then 'assets.document_uploaded' else 'assets.document_rejected' end,
          'asset_document', p_id::text, jsonb_build_object('note', left(p->>'note', 120)));
  return jsonb_build_object('ok', true, 'status', case when v_ok then 'pending_scan' else 'deleted' end);
end $$;
revoke all on function public.asset_document_finalize(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.asset_document_finalize(uuid, jsonb) to service_role;

-- Interino hasta DR37 (antivirus): el dueño lo revisa y lo libera con una nota.
create or replace function public.asset_document_release(p jsonb)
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
      'message', 'Mientras no haya antivirus (DR37), solo el dueño libera un documento.');
  end if;
  if char_length(v_note) not between 5 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe cómo lo revisaste.');
  end if;
  update public.asset_documents set status = 'clean', released_by = auth.uid(), released_at = now(), status_note = v_note
   where id = v_id and status = 'pending_scan' and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese documento no está en revisión.');
  end if;
  perform public.log_audit('assets.document_released', 'asset_document', v_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.asset_document_release(jsonb) from public, anon;
grant execute on function public.asset_document_release(jsonb) to authenticated;

-- Abrir: permiso, documento liberado y un motivo; deja huella. La Edge
-- Function firma la URL (60 s) solo si esto dice ok.
create or replace function public.asset_document_open(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_doc    public.asset_documents%rowtype;
  v_reason text := btrim(coalesce(p->>'reason', ''));
  v_guard  jsonb := public.asset_guard('assets.view');
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_doc from public.asset_documents
   where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id();
  if v_doc.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese documento no existe.');
  end if;
  if v_doc.status <> 'clean' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese documento todavía no está liberado (en revisión) o ya no existe.');
  end if;
  if char_length(v_reason) not between 5 and 200 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe para qué necesitas abrirlo.');
  end if;
  perform public.log_audit('assets.document_opened', 'asset_document', v_doc.id::text,
    jsonb_build_object('reason', v_reason, 'asset', v_doc.asset_id));
  return jsonb_build_object('ok', true, 'path', v_doc.file_path);
end $$;
revoke all on function public.asset_document_open(jsonb) from public, anon;
grant execute on function public.asset_document_open(jsonb) to authenticated;

-- Descartar lo subido por error (assets.manage); el archivo lo borra receipt-cleanup.
create or replace function public.asset_document_discard(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.asset_guard('assets.manage');
  v_id    uuid := public.try_uuid(p->>'id');
  v_note  text := btrim(coalesce(p->>'note', ''));
  v_asset uuid;
begin
  if v_guard is not null then return v_guard; end if;
  if char_length(v_note) not between 5 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe por qué se descarta.');
  end if;
  update public.asset_documents set status = 'deleted', deleted_at = now(), status_note = v_note
   where id = v_id and tenant_id = public.current_tenant_id() and status in ('pending_scan', 'clean')
  returning asset_id into v_asset;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese documento no se puede descartar.');
  end if;
  insert into public.asset_events (asset_id, actor, event, details)
  values (v_asset, auth.uid(), 'document_removed', jsonb_build_object('document_id', v_id, 'note', left(v_note, 120)));
  perform public.log_audit('assets.document_discarded', 'asset_document', v_id::text, jsonb_build_object('note', v_note));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.asset_document_discard(jsonb) from public, anon;
grant execute on function public.asset_document_discard(jsonb) to authenticated;

-- Lo que receipt-cleanup borra del bucket: descartados, subidas a medias de
-- más de un día y los documentos de bienes cuya deducción (o baja) terminó
-- hace más de los años de retención.
create or replace function public.asset_documents_to_remove(p_limit int)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'path', x.file_path)), '[]'::jsonb) from (
    select d.id, d.file_path
      from public.asset_documents d
      join public.fixed_assets a on a.id = d.asset_id
     where d.file_removed_at is null
       and (d.status = 'deleted' or (d.status = 'uploading' and d.uploaded_at < now() - interval '1 day')
            or coalesce(a.disposed_on, (select max(s.period) from public.asset_schedule(a.id) s))
               + make_interval(years => public.legal_num('asset_record_retention_years')::int) < now())
     order by d.uploaded_at
     limit greatest(least(coalesce(p_limit, 50), 200), 1)) x;
$$;
revoke all on function public.asset_documents_to_remove(int) from public, anon, authenticated;
grant execute on function public.asset_documents_to_remove(int) to service_role;
create or replace function public.asset_documents_mark_removed(p_ids uuid[])
returns int
language plpgsql security definer
set search_path = public
as $$
declare v_count int;
begin
  update public.asset_documents set file_removed_at = now(), status = 'deleted', deleted_at = coalesce(deleted_at, now())
   where id = any(p_ids) and file_removed_at is null;
  get diagnostics v_count = row_count;
  return v_count;
end $$;
revoke all on function public.asset_documents_mark_removed(uuid[]) from public, anon, authenticated;
grant execute on function public.asset_documents_mark_removed(uuid[]) to service_role;

-- ---------------------------------------------------------------------
-- 5) El cierre del ejercicio de activos (assets.close): el impuesto diferido
--    por bien y RUC. Pide los doce meses del año cerrados. Solo los bienes
--    disponibles desde 2023 generan diferido (el calendario ya deja en cero
--    la temporaria de los anteriores). La diferencia que nace es el exceso
--    sobre el tope de los meses del año; la que se revierte, la recuperación
--    de los meses del año más la abierta de los bienes dados de baja en el año.
-- ---------------------------------------------------------------------
create or replace function public.asset_close_year(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.asset_guard('assets.close');
  v_t      uuid := public.current_tenant_id();
  v_s      public.asset_settings%rowtype;
  v_year   int := public.try_int(p->>'fiscal_year');
  v_from   date;
  v_to     date;
  v_entity record;
  v_rows   jsonb;
  v_id     uuid;
  v_n      int := 0;
  v_gen    numeric := 0;
  v_rev    numeric := 0;
  v_tgen   numeric := 0;
  v_trev   numeric := 0;
  v_out    jsonb := '[]'::jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_s from public.asset_settings where tenant_id = v_t;
  if v_year is null or v_year not between 2000 and 2100 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el ejercicio.');
  end if;
  v_from := make_date(v_year, 1, 1);
  v_to := make_date(v_year, 12, 31);
  perform pg_advisory_xact_lock(hashtext('ojo.assets_close:' || v_t::text));
  if v_s.start_period is null or not exists (select 1 from public.depreciation_periods
       where tenant_id = v_t and period = make_date(v_year, 12, 1)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('Primero cierra la depreciación de los doce meses de %s.', v_year));
  end if;
  if exists (select 1 from public.asset_year_closes where tenant_id = v_t and fiscal_year = v_year) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', format('El ejercicio %s ya está cerrado.', v_year));
  end if;
  for v_entity in
    select le.id from public.legal_entities le where le.tenant_id = v_t order by le.is_default desc, le.created_at
  loop
    -- Primero las cifras por bien; la fila del cierre nace con sus totales
    -- (después no cambia, B14).
    select coalesce(jsonb_agg(jsonb_build_object('asset_id', x.asset_id, 'generated', x.generated,
             'reversed', x.reversed, 'source', case when x.disposed and x.lines > 0 then 'both'
                                                    when x.disposed then 'disposal' else 'depreciation' end)), '[]'::jsonb),
           coalesce(sum(x.generated), 0), coalesce(sum(x.reversed), 0),
           coalesce(sum(round(x.generated * v_s.deferred_tax_rate / 100, 2)), 0),
           coalesce(sum(round(x.reversed * v_s.deferred_tax_rate / 100, 2)), 0), count(*)
      into v_rows, v_gen, v_rev, v_tgen, v_trev, v_n
      from (select a.id as asset_id,
                   coalesce(sum(greatest(l.temporary_difference, 0)), 0) as generated,
                   coalesce(sum(greatest(-l.temporary_difference, 0)), 0)
                     + coalesce((select d.temporary_reversed from public.asset_disposals d
                                  where d.asset_id = a.id and d.disposed_on between v_from and v_to), 0) as reversed,
                   exists (select 1 from public.asset_disposals d
                            where d.asset_id = a.id and d.disposed_on between v_from and v_to) as disposed,
                   count(l.id) as lines
              from public.fixed_assets a
              left join public.asset_depreciation_lines l
                on l.asset_id = a.id and l.schedule_period between v_from and v_to
             where a.tenant_id = v_t and a.legal_entity_id = v_entity.id
             group by a.id
            having coalesce(sum(greatest(l.temporary_difference, 0)), 0) > 0
                or coalesce(sum(greatest(-l.temporary_difference, 0)), 0) > 0
                or exists (select 1 from public.asset_disposals d
                            where d.asset_id = a.id and d.disposed_on between v_from and v_to
                              and d.temporary_reversed > 0)) x;
    insert into public.asset_year_closes (legal_entity_id, fiscal_year, rate, assets, temporary_generated,
      temporary_reversed, tax_generated, tax_reversed, closed_by)
    values (v_entity.id, v_year, v_s.deferred_tax_rate, v_n, v_gen, v_rev, v_tgen, v_trev, auth.uid())
    returning id into v_id;
    insert into public.deferred_tax_ledger (year_close_id, legal_entity_id, asset_id, fiscal_year, generated, reversed,
      rate, tax_generated, tax_reversed, source)
    select v_id, v_entity.id, (r->>'asset_id')::uuid, v_year, (r->>'generated')::numeric, (r->>'reversed')::numeric,
           v_s.deferred_tax_rate, round((r->>'generated')::numeric * v_s.deferred_tax_rate / 100, 2),
           round((r->>'reversed')::numeric * v_s.deferred_tax_rate / 100, 2), r->>'source'
      from jsonb_array_elements(v_rows) r;
    v_out := v_out || jsonb_build_object('legal_entity_id', v_entity.id, 'assets', v_n, 'temporary_generated', v_gen,
      'temporary_reversed', v_rev, 'tax_generated', v_tgen, 'tax_reversed', v_trev);
    perform public.log_audit('assets.year_closed', 'asset_year_close', v_id::text,
      jsonb_build_object('fiscal_year', v_year, 'legal_entity_id', v_entity.id, 'assets', v_n,
                         'tax_generated', v_tgen, 'tax_reversed', v_trev));
  end loop;
  return jsonb_build_object('ok', true, 'fiscal_year', v_year, 'entities', v_out);
end $$;
revoke all on function public.asset_close_year(jsonb) from public, anon;
grant execute on function public.asset_close_year(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 6) Los reportes del ejercicio (assets.view): el movimiento por clase, la
--    conciliación tributaria (deducible, permanente, temporaria), las bajas
--    y la base para el 1,5 por mil de Quito.
-- ---------------------------------------------------------------------
create or replace function public.asset_reports(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.asset_guard('assets.view');
  v_t      uuid := public.current_tenant_id();
  v_year   int := coalesce(public.try_int(p->>'fiscal_year'),
                           extract(year from (now() at time zone 'America/Guayaquil'))::int);
  v_entity uuid := public.acct_entity(public.try_uuid(p->>'legal_entity_id'));
  v_from   date;
  v_to     date;
  v_prev   date;
  v_s      public.asset_settings%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  if v_year is null or v_year not between 2000 and 2100 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el ejercicio.');
  end if;
  v_from := make_date(v_year, 1, 1);
  v_to := make_date(v_year, 12, 31);
  v_prev := v_from - 1;
  select * into v_s from public.asset_settings where tenant_id = v_t;
  return jsonb_build_object('ok', true, 'fiscal_year', v_year, 'legal_entity_id', v_entity,
    'entities', (select coalesce(jsonb_agg(jsonb_build_object('id', le.id, 'legal_name', le.legal_name)
                   order by le.is_default desc, le.legal_name), '[]'::jsonb)
                   from public.legal_entities le where le.tenant_id = v_t),
    'months_closed', (select count(*) from public.depreciation_periods dp
                       where dp.tenant_id = v_t and dp.legal_entity_id = v_entity and dp.period between v_from and v_to),
    -- El movimiento del año por clase fiscal: costo y depreciación acumulada
    -- al inicio y al cierre, altas, bajas y el cargo del año.
    'movement', (select coalesce(jsonb_agg(jsonb_build_object('fiscal_class', x.fiscal_class, 'assets_open', x.n_open,
                   'cost_open', x.cost_open, 'additions', x.additions, 'disposals_cost', x.disp_cost,
                   'cost_close', x.cost_open + x.additions - x.disp_cost, 'dep_open', x.dep_open,
                   'dep_charge', x.dep_charge, 'dep_disposed', x.dep_disp,
                   'dep_close', x.dep_open + x.dep_charge - x.dep_disp,
                   'net_close', x.cost_open + x.additions - x.disp_cost - (x.dep_open + x.dep_charge - x.dep_disp),
                   'assets_close', x.n_close) order by x.fiscal_class), '[]'::jsonb)
                   from (select c.fiscal_class,
                                count(*) filter (where a.available_for_use_on <= v_prev
                                                   and (a.disposed_on is null or a.disposed_on > v_prev)) as n_open,
                                count(*) filter (where a.available_for_use_on <= v_to
                                                   and (a.disposed_on is null or a.disposed_on > v_to)) as n_close,
                                coalesce(sum(a.cost) filter (where a.available_for_use_on <= v_prev
                                                   and (a.disposed_on is null or a.disposed_on > v_prev)), 0) as cost_open,
                                coalesce(sum(a.cost) filter (where a.available_for_use_on between v_from and v_to), 0) as additions,
                                coalesce(sum(a.cost) filter (where a.disposed_on between v_from and v_to), 0) as disp_cost,
                                coalesce(sum(bp.book_accumulated) filter (where a.available_for_use_on <= v_prev
                                                   and (a.disposed_on is null or a.disposed_on > v_prev)), 0) as dep_open,
                                coalesce(sum(ch.charge), 0) as dep_charge,
                                coalesce(sum(d.book_accumulated) filter (where a.disposed_on between v_from and v_to), 0) as dep_disp
                           from public.fixed_assets a
                           join public.asset_categories c on c.id = a.category_id
                           left join public.asset_balances(v_prev) bp on bp.asset_id = a.id
                           left join lateral (select sum(l.book_amount) as charge from public.asset_depreciation_lines l
                                               where l.asset_id = a.id and l.schedule_period between v_from and v_to) ch on true
                           left join public.asset_disposals d on d.asset_id = a.id
                          where a.tenant_id = v_t and a.legal_entity_id = v_entity
                            and (a.available_for_use_on <= v_to)
                          group by c.fiscal_class) x),
    -- La conciliación: lo contable, lo deducible y las diferencias del año.
    'reconciliation', (select jsonb_build_object('book_depreciation', coalesce(sum(l.book_amount), 0),
                         'deductible_depreciation', coalesce(sum(l.deductible_amount), 0),
                         'permanent_difference', coalesce(sum(l.permanent_difference), 0),
                         'temporary_generated', coalesce(sum(greatest(l.temporary_difference, 0)), 0),
                         'temporary_reversed', coalesce(sum(greatest(-l.temporary_difference, 0)), 0),
                         'catch_up_lines', count(*) filter (where l.schedule_period <> dp.period))
                         from public.asset_depreciation_lines l
                         join public.depreciation_periods dp on dp.id = l.period_id
                        where l.tenant_id = v_t and dp.legal_entity_id = v_entity
                          and l.schedule_period between v_from and v_to),
    'disposals', (select coalesce(jsonb_agg(jsonb_build_object('asset_id', a.id, 'code', a.code, 'name', a.name,
                    'kind', d.kind, 'disposed_on', d.disposed_on, 'sale_price', d.sale_price, 'book_value', d.book_value,
                    'fiscal_value', d.fiscal_value, 'book_gain_loss', d.book_gain_loss,
                    'fiscal_gain_loss', d.fiscal_gain_loss, 'temporary_reversed', d.temporary_reversed)
                    order by d.disposed_on, a.number), '[]'::jsonb)
                    from public.asset_disposals d join public.fixed_assets a on a.id = d.asset_id
                   where d.tenant_id = v_t and d.legal_entity_id = v_entity and d.disposed_on between v_from and v_to),
    'year_close', (select jsonb_build_object('closed_at', y.closed_at, 'rate', y.rate, 'assets', y.assets,
                     'temporary_generated', y.temporary_generated, 'temporary_reversed', y.temporary_reversed,
                     'tax_generated', y.tax_generated, 'tax_reversed', y.tax_reversed,
                     'ledger', (select coalesce(jsonb_agg(jsonb_build_object('asset_id', a.id, 'code', a.code, 'name', a.name,
                                  'generated', dl.generated, 'reversed', dl.reversed, 'tax_generated', dl.tax_generated,
                                  'tax_reversed', dl.tax_reversed, 'source', dl.source) order by a.number), '[]'::jsonb)
                                  from public.deferred_tax_ledger dl join public.fixed_assets a on a.id = dl.asset_id
                                 where dl.year_close_id = y.id))
                     from public.asset_year_closes y
                    where y.tenant_id = v_t and y.legal_entity_id = v_entity and y.fiscal_year = v_year),
    'deferred_rate', v_s.deferred_tax_rate,
    -- El 1,5 por mil de Quito se paga sobre el activo total menos el pasivo
    -- corriente y el contingente (COOTAD art. 553): aquí van los activos
    -- fijos netos al cierre y, si hay libros aprobados, el activo total y el
    -- pasivo corriente del balance. La base la confirma el contador.
    'municipal', jsonb_build_object(
      'net_fixed_assets', (select coalesce(sum(b.net_value), 0) from public.fixed_assets a
                             join public.asset_balances(v_to) b on b.asset_id = a.id
                            where a.tenant_id = v_t and a.legal_entity_id = v_entity
                              and a.available_for_use_on <= v_to and (a.disposed_on is null or a.disposed_on > v_to)),
      'total_assets', (select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l
                         join public.journal_entries e on e.id = l.entry_id
                         join public.ledger_accounts ac on ac.id = l.account_id
                        where e.tenant_id = v_t and e.legal_entity_id = v_entity and e.status = 'posted'
                          and e.entry_date <= v_to and ac.type = 'asset'),
      'current_liabilities', (select coalesce(sum(l.credit - l.debit), 0) from public.journal_lines l
                                join public.journal_entries e on e.id = l.entry_id
                                join public.ledger_accounts ac on ac.id = l.account_id
                               where e.tenant_id = v_t and e.legal_entity_id = v_entity and e.status = 'posted'
                                 and e.entry_date <= v_to and ac.type = 'liability' and ac.section = 'current'),
      'books', exists (select 1 from public.journal_entries e
                        where e.tenant_id = v_t and e.legal_entity_id = v_entity and e.status = 'posted'
                          and e.entry_date <= v_to)));
end $$;
revoke all on function public.asset_reports(jsonb) from public, anon;
grant execute on function public.asset_reports(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 7) La toma física (assets.manage): una a la vez; la etiqueta QR de cada
--    bien abre su código en el panel y lo marca visto; al cerrar, lo que no
--    se vio queda como «faltante» en la historia del bien.
-- ---------------------------------------------------------------------
create or replace function public.asset_count_start(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.asset_guard('assets.manage');
  v_t      uuid := public.current_tenant_id();
  v_year   int := coalesce(public.try_int(p->>'fiscal_year'),
                           extract(year from (now() at time zone 'America/Guayaquil'))::int);
  v_branch uuid := public.try_uuid(p->>'branch_id');
  v_note   text := nullif(left(btrim(coalesce(p->>'note', '')), 300), '');
  v_id     uuid;
begin
  if v_guard is not null then return v_guard; end if;
  if exists (select 1 from public.asset_counts where tenant_id = v_t and closed_at is null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ya hay una toma física abierta: ciérrala primero.');
  end if;
  if v_branch is not null and not exists (select 1 from public.branches b where b.id = v_branch and b.tenant_id = v_t) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa sucursal no existe.');
  end if;
  insert into public.asset_counts (fiscal_year, branch_id, note, started_by)
  values (v_year, v_branch, v_note, auth.uid()) returning id into v_id;
  perform public.log_audit('assets.count_started', 'asset_count', v_id::text,
    jsonb_build_object('fiscal_year', v_year, 'branch_id', v_branch));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.asset_count_start(jsonb) from public, anon;
grant execute on function public.asset_count_start(jsonb) to authenticated;

create or replace function public.asset_count_scan(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.asset_guard('assets.manage');
  v_t     uuid := public.current_tenant_id();
  v_c     public.asset_counts%rowtype;
  v_a     public.fixed_assets%rowtype;
  v_code  text := upper(btrim(coalesce(p->>'code', '')));
  v_cond  text := coalesce(nullif(p->>'condition', ''), 'ok');
  v_note  text := nullif(left(btrim(coalesce(p->>'note', '')), 200), '');
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_c from public.asset_counts where tenant_id = v_t and closed_at is null;
  if v_c.id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'No hay una toma física abierta.');
  end if;
  if v_cond not in ('ok', 'damaged') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El estado del bien es «bien» o «dañado».');
  end if;
  select * into v_a from public.fixed_assets a
   where a.tenant_id = v_t and (a.code = v_code or a.id = public.try_uuid(p->>'asset_id'));
  if v_a.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', format('No hay un bien con el código %s.', v_code));
  end if;
  if v_a.status <> 'active' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', format('%s ya fue dado de baja.', v_a.code));
  end if;
  if v_c.branch_id is not null and v_a.branch_id <> v_c.branch_id then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('%s es de otra sucursal: esta toma es solo de una.', v_a.code));
  end if;
  insert into public.asset_count_items (count_id, asset_id, seen_by, condition, note)
  values (v_c.id, v_a.id, auth.uid(), v_cond, v_note)
  on conflict (count_id, asset_id) do nothing;
  if not found then
    return jsonb_build_object('ok', true, 'already', true, 'code', v_a.code, 'name', v_a.name);
  end if;
  insert into public.asset_events (asset_id, actor, event, details)
  values (v_a.id, auth.uid(), 'counted', jsonb_build_object('count_id', v_c.id, 'condition', v_cond, 'note', v_note));
  return jsonb_build_object('ok', true, 'code', v_a.code, 'name', v_a.name,
    'seen', (select count(*) from public.asset_count_items i where i.count_id = v_c.id));
end $$;
revoke all on function public.asset_count_scan(jsonb) from public, anon;
grant execute on function public.asset_count_scan(jsonb) to authenticated;

create or replace function public.asset_count_close(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard   jsonb := public.asset_guard('assets.manage');
  v_t       uuid := public.current_tenant_id();
  v_c       public.asset_counts%rowtype;
  v_missing uuid[];
  v_found   int;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_c from public.asset_counts where tenant_id = v_t and closed_at is null for update;
  if v_c.id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'No hay una toma física abierta.');
  end if;
  select coalesce(array_agg(a.id order by a.number), '{}') into v_missing
    from public.fixed_assets a
   where a.tenant_id = v_t and a.status = 'active' and (v_c.branch_id is null or a.branch_id = v_c.branch_id)
     and not exists (select 1 from public.asset_count_items i where i.count_id = v_c.id and i.asset_id = a.id);
  select count(*) into v_found from public.asset_count_items i where i.count_id = v_c.id;
  insert into public.asset_events (asset_id, actor, event, details)
  select m, auth.uid(), 'missing', jsonb_build_object('count_id', v_c.id, 'fiscal_year', v_c.fiscal_year)
    from unnest(v_missing) m;
  update public.asset_counts set closed_at = now(), closed_by = auth.uid(), found = v_found,
    missing = cardinality(v_missing)
   where id = v_c.id;
  perform public.log_audit('assets.count_closed', 'asset_count', v_c.id::text,
    jsonb_build_object('found', v_found, 'missing', cardinality(v_missing)));
  return jsonb_build_object('ok', true, 'found', v_found, 'missing', cardinality(v_missing));
end $$;
revoke all on function public.asset_count_close(jsonb) from public, anon;
grant execute on function public.asset_count_close(jsonb) to authenticated;

-- La toma abierta (o la última cerrada) con lo visto y lo que falta.
create or replace function public.asset_count_detail(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_recent constant int := 10;
  v_guard jsonb := public.asset_guard('assets.view');
  v_t     uuid := public.current_tenant_id();
  v_c     public.asset_counts%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_c from public.asset_counts
   where tenant_id = v_t and (id = public.try_uuid(p->>'id') or (p->>'id' is null and closed_at is null));
  return jsonb_build_object('ok', true,
    'count', case when v_c.id is null then null else to_jsonb(v_c) || jsonb_build_object(
      'branch', (select b.name from public.branches b where b.id = v_c.branch_id),
      'seen', (select coalesce(jsonb_agg(jsonb_build_object('asset_id', a.id, 'code', a.code, 'name', a.name,
                 'branch', b.name, 'seen_at', i.seen_at, 'condition', i.condition, 'note', i.note)
                 order by i.seen_at desc), '[]'::jsonb)
                 from public.asset_count_items i join public.fixed_assets a on a.id = i.asset_id
                 join public.branches b on b.id = a.branch_id where i.count_id = v_c.id),
      'pending', (select coalesce(jsonb_agg(jsonb_build_object('asset_id', a.id, 'code', a.code, 'name', a.name,
                    'branch', b.name, 'location', a.location) order by a.number), '[]'::jsonb)
                    from public.fixed_assets a join public.branches b on b.id = a.branch_id
                   where a.tenant_id = v_t and a.status = 'active'
                     and (v_c.branch_id is null or a.branch_id = v_c.branch_id)
                     and not exists (select 1 from public.asset_count_items i where i.count_id = v_c.id and i.asset_id = a.id))) end,
    'recent', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'fiscal_year', c.fiscal_year,
                 'branch', (select b.name from public.branches b where b.id = c.branch_id), 'started_at', c.started_at,
                 'closed_at', c.closed_at, 'found', c.found, 'missing', c.missing) order by c.started_at desc), '[]'::jsonb)
                 from (select * from public.asset_counts where tenant_id = v_t order by started_at desc limit c_recent) c),
    'can_manage', public.has_tenant_permission('assets.manage'));
end $$;
revoke all on function public.asset_count_detail(jsonb) from public, anon;
grant execute on function public.asset_count_detail(jsonb) to authenticated;

-- Las líneas de un mes cerrado (assets.view): qué bien aportó cuánto, y si
-- fue un mes puesto al día.
create or replace function public.asset_period_lines(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.asset_guard('assets.view');
  v_period date := coalesce(public.try_date(p->>'period'), public.try_date((p->>'period') || '-01'));
begin
  if v_guard is not null then return v_guard; end if;
  if v_period is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el mes.');
  end if;
  return jsonb_build_object('ok', true, 'period', v_period,
    'lines', (select coalesce(jsonb_agg(jsonb_build_object('asset_id', a.id, 'code', a.code, 'name', a.name,
                'branch', b.name, 'legal_entity_id', dp.legal_entity_id, 'month_index', l.month_index,
                'schedule_period', l.schedule_period, 'book_amount', l.book_amount,
                'deductible_amount', l.deductible_amount, 'temporary_difference', l.temporary_difference,
                'permanent_difference', l.permanent_difference, 'catch_up', l.schedule_period <> dp.period)
                order by a.number, l.month_index), '[]'::jsonb)
                from public.asset_depreciation_lines l
                join public.depreciation_periods dp on dp.id = l.period_id
                join public.fixed_assets a on a.id = l.asset_id
                join public.branches b on b.id = l.branch_id
               where l.tenant_id = public.current_tenant_id() and dp.period = v_period),
    'totals', (select jsonb_build_object('book', coalesce(sum(l.book_amount), 0),
                 'deductible', coalesce(sum(l.deductible_amount), 0), 'lines', count(*))
                 from public.asset_depreciation_lines l
                 join public.depreciation_periods dp on dp.id = l.period_id
                where l.tenant_id = public.current_tenant_id() and dp.period = v_period));
end $$;
revoke all on function public.asset_period_lines(jsonb) from public, anon;
grant execute on function public.asset_period_lines(jsonb) to authenticated;

-- El detalle de G15a, ahora con los documentos, la baja, si el dueño puede
-- liberar documentos y las cuentas de activo a las que puede entrar una venta.
create or replace function public.asset_detail(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_events constant int := 50;
  v_guard  jsonb := public.asset_guard('assets.view');
  v_a      public.fixed_assets%rowtype;
  v_s      public.asset_settings%rowtype;
  v_bal    record;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_a from public.fixed_assets where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id();
  if v_a.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese bien no existe.');
  end if;
  select * into v_s from public.asset_settings where tenant_id = public.current_tenant_id();
  select * into v_bal from public.asset_balances() b where b.asset_id = v_a.id;
  return jsonb_build_object('ok', true,
    'asset', to_jsonb(v_a) || jsonb_build_object(
      'category', (select c.name from public.asset_categories c where c.id = v_a.category_id),
      'fiscal_class', (select c.fiscal_class from public.asset_categories c where c.id = v_a.category_id),
      'branch', (select b.name from public.branches b where b.id = v_a.branch_id),
      'legal_entity', (select le.legal_name from public.legal_entities le where le.id = v_a.legal_entity_id),
      'responsible', (select e.first_names || ' ' || e.last_names from public.employees e
                       where e.id = v_a.responsible_employee_id),
      'parent', (select jsonb_build_object('id', x.id, 'code', x.code, 'name', x.name) from public.fixed_assets x
                  where x.id = v_a.parent_asset_id),
      'cap_pct', (select public.asset_cap_pct(c.fiscal_class, v_a.available_for_use_on)
                    from public.asset_categories c where c.id = v_a.category_id),
      'first_period', case when v_a.useful_life_months is not null
                           then public.asset_first_period(v_a.available_for_use_on) end),
    'balances', jsonb_build_object('opening_book', v_bal.opening_book, 'opening_deductible', v_bal.opening_deductible,
      'book_accumulated', v_bal.book_accumulated, 'deductible_accumulated', v_bal.deductible_accumulated,
      'net_value', v_bal.net_value, 'months_closed', v_bal.months_closed, 'start_period', v_s.start_period),
    'editable', v_a.status = 'active',
    'frozen', exists (select 1 from public.asset_depreciation_lines l where l.asset_id = v_a.id),
    'can_release', public.is_admin(),
    'components', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'code', x.code, 'name', x.name,
                     'cost', x.cost, 'status', x.status) order by x.number), '[]'::jsonb)
                     from public.fixed_assets x where x.parent_asset_id = v_a.id),
    'schedule', (select coalesce(jsonb_agg(jsonb_build_object('month_index', s.month_index, 'period', s.period,
                   'book_amount', s.book_amount, 'deductible_amount', s.deductible_amount,
                   'permanent_difference', s.permanent_difference, 'temporary_difference', s.temporary_difference,
                   'book_accumulated', s.book_accumulated, 'deductible_accumulated', s.deductible_accumulated,
                   'opening', v_s.start_period is not null and s.period < v_s.start_period,
                   'closed', exists (select 1 from public.asset_depreciation_lines l
                                      where l.asset_id = v_a.id and l.month_index = s.month_index))
                   order by s.month_index), '[]'::jsonb)
                   from public.asset_schedule(v_a.id) s),
    'events', (select coalesce(jsonb_agg(jsonb_build_object('id', ev.id, 'at', ev.at, 'event', ev.event,
                 'details', ev.details, 'actor', (select pr.email from public.profiles pr where pr.id = ev.actor))
                 order by ev.at desc), '[]'::jsonb)
                 from (select * from public.asset_events e where e.asset_id = v_a.id
                        order by e.at desc limit c_events) ev),
    'documents', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'doc_type', d.doc_type,
                    'file_name', d.file_name, 'status', d.status, 'status_note', d.status_note,
                    'uploaded_at', d.uploaded_at, 'size_bytes', d.size_bytes) order by d.uploaded_at desc), '[]'::jsonb)
                    from public.asset_documents d where d.asset_id = v_a.id and d.status <> 'deleted'),
    'disposal', (select to_jsonb(d) - array['asset_id', 'tenant_id', 'legal_entity_id', 'branch_id', 'created_by']
                   from public.asset_disposals d where d.asset_id = v_a.id),
    'accounts', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'code', a.code, 'name', a.name)
                   order by string_to_array(a.code, '.')::int[]), '[]'::jsonb)
                   from public.ledger_accounts a
                  where a.tenant_id = public.current_tenant_id() and a.type = 'asset' and a.section = 'current'
                    and a.is_postable and a.active and not a.is_suspense));
end $$;
revoke all on function public.asset_detail(jsonb) from public, anon;
grant execute on function public.asset_detail(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 8) Los libros (G16): roles y cuentas de activos, y los orígenes nuevos
-- ---------------------------------------------------------------------
insert into public.ledger_roles (key, expected_type, is_suspense, family, sort_order) values
  ('ppe_cost', 'asset', false, 'assets', 53),
  ('accumulated_depreciation', 'asset', false, 'assets', 54),
  ('depreciation_expense', 'expense', false, 'assets', 55),
  ('deferred_tax_expense', 'expense', false, 'tax', 56)
on conflict (key) do update set expected_type = excluded.expected_type, is_suspense = excluded.is_suspense,
  family = excluded.family, sort_order = excluded.sort_order;

-- Las cuentas que faltan en cada plan (la misma regla de acct_seed_chart:
-- una cuenta cuyo código ya existe no se toca; un rol ya asignado tampoco).
create or replace function public.asset_seed_accounts(p_tenant uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_a record;
  v_id uuid;
begin
  for v_a in
    select * from (values
      ('1.2.01', 'Propiedad, planta y equipo', '1.2', 'asset', 'non_current', true, 'ppe_cost'),
      ('1.2.03', 'Depreciación acumulada de propiedad, planta y equipo', '1.2', 'asset', 'non_current', true,
       'accumulated_depreciation'),
      ('5.2.11', 'Depreciación de propiedad, planta y equipo', '5.2', 'expense', 'operating_expense', true,
       'depreciation_expense'),
      ('5.5.02', 'Gasto por impuesto diferido', '5.5', 'expense', 'other_expense', true, 'deferred_tax_expense')
    ) as x(code, name, parent_code, type, section, postable, role)
  loop
    select id into v_id from public.ledger_accounts where tenant_id = p_tenant and code = v_a.code;
    if v_id is null then
      continue when not exists (select 1 from public.ledger_accounts
                                 where tenant_id = p_tenant and code = v_a.parent_code and not is_postable);
      insert into public.ledger_accounts (tenant_id, code, name, parent_id, type, section, is_postable, is_suspense, seeded)
      values (p_tenant, v_a.code, v_a.name,
              (select id from public.ledger_accounts where tenant_id = p_tenant and code = v_a.parent_code),
              v_a.type, v_a.section, v_a.postable, false, true)
      returning id into v_id;
    end if;
    insert into public.ledger_role_accounts (tenant_id, role, account_id)
    select p_tenant, v_a.role, v_id
     where exists (select 1 from public.ledger_accounts a join public.ledger_roles r on r.key = v_a.role
                    where a.id = v_id and a.type = r.expected_type and a.is_postable and a.active)
    on conflict (tenant_id, role) do nothing;
  end loop;
end $$;
revoke all on function public.asset_seed_accounts(uuid) from public, anon, authenticated;
do $$
declare v_t uuid;
begin
  for v_t in select tenant_id from public.accounting_settings loop
    perform public.asset_seed_accounts(v_t);
  end loop;
end $$;

-- La depreciación de un mes cerrado de un RUC: el gasto por sucursal contra
-- la depreciación acumulada; lo no deducible va a la conciliación, no al libro.
create or replace function public.acct_depreciation_target(p_period uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_p     public.depreciation_periods%rowtype;
  v_lines jsonb;
  v_book  numeric;
  v_ded   numeric;
  v_n     int;
begin
  select * into v_p from public.depreciation_periods where id = p_period and tenant_id = public.current_tenant_id();
  if not found then
    return null;
  end if;
  select coalesce(sum(l.book_amount), 0), coalesce(sum(l.deductible_amount), 0), count(*)
    into v_book, v_ded, v_n
    from public.asset_depreciation_lines l where l.period_id = p_period;
  select coalesce(jsonb_agg(u.x), '[]'::jsonb) into v_lines from (
    select jsonb_build_object('key', 'depreciation_expense', 'branch_id', l.branch_id, 'amt', sum(l.book_amount)) as x
      from public.asset_depreciation_lines l where l.period_id = p_period
     group by l.branch_id having sum(l.book_amount) <> 0
    union all
    select jsonb_build_object('key', 'accumulated_depreciation', 'branch_id', l.branch_id, 'amt', -sum(l.book_amount))
      from public.asset_depreciation_lines l where l.period_id = p_period
     group by l.branch_id having sum(l.book_amount) <> 0) u;
  return jsonb_build_object('entity', v_p.legal_entity_id, 'branch', null, 'family', 'depreciation',
    'group', 'depreciation:' || v_p.legal_entity_id || ':' || to_char(v_p.period, 'YYYY-MM'),
    'memo', 'Depreciación de ' || to_char(v_p.period, 'MM/YYYY'),
    'date', (v_p.period + interval '1 month' - interval '1 day')::date, 'change_date', null,
    'lines', v_lines,
    'state', jsonb_build_object('period', to_char(v_p.period, 'YYYY-MM'), 'lines', v_n, 'book_total', v_book,
      'deductible_total', v_ded,
      'warnings', case when v_book <> v_ded then to_jsonb(array[format(
        'De %s contables, %s son deducibles (tope del SRI): la diferencia va a la conciliación tributaria, no al libro.',
        to_char(v_book, 'FM999999990.00'), to_char(v_ded, 'FM999999990.00'))]) else '[]'::jsonb end));
end $$;
revoke all on function public.acct_depreciation_target(uuid) from public, anon, authenticated;

-- Una baja (disposal:<bien>) o el impuesto diferido de un ejercicio
-- (deferred:<cierre>). La venta entra a la cuenta elegida o a «Cobros por
-- identificar»; la pérdida o ganancia, a su cuenta.
create or replace function public.acct_asset_event_target(p_id text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_kind  text := split_part(p_id, ':', 1);
  v_d     public.asset_disposals%rowtype;
  v_a     public.fixed_assets%rowtype;
  v_y     public.asset_year_closes%rowtype;
  v_lines jsonb := '[]'::jsonb;
begin
  if v_kind = 'disposal' then
    select * into v_d from public.asset_disposals
     where asset_id = public.try_uuid(split_part(p_id, ':', 2)) and tenant_id = public.current_tenant_id();
    if not found then
      return null;
    end if;
    select * into v_a from public.fixed_assets where id = v_d.asset_id;
    v_lines := jsonb_build_array(
      jsonb_build_object('key', coalesce('account:' || v_d.counterpart_account_id::text, 'unidentified_receipts'),
                         'branch_id', v_d.branch_id, 'amt', v_d.sale_price),
      jsonb_build_object('key', 'accumulated_depreciation', 'branch_id', v_d.branch_id, 'amt', v_d.book_accumulated),
      jsonb_build_object('key', 'gain_loss_ppe', 'branch_id', v_d.branch_id, 'amt', v_d.book_value - v_d.sale_price),
      jsonb_build_object('key', 'ppe_cost', 'branch_id', v_d.branch_id, 'amt', -v_d.cost));
    return jsonb_build_object('entity', v_d.legal_entity_id, 'branch', v_d.branch_id, 'family', 'assets',
      'group', 'disposal:' || v_d.asset_id,
      'memo', format('Baja de %s (%s) del {date}', v_a.code,
                     case v_d.kind when 'sale' then 'venta' when 'scrap' then 'desecho' when 'donation' then 'donación'
                                   when 'theft' then 'robo' else 'siniestro' end),
      'date', v_d.disposed_on, 'change_date', null,
      'lines', (select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements(v_lines) x
                 where (x->>'amt')::numeric <> 0),
      'state', jsonb_build_object('code', v_a.code, 'kind', v_d.kind, 'disposed_on', v_d.disposed_on,
        'sale_price', v_d.sale_price, 'book_gain_loss', v_d.book_gain_loss,
        'warnings', case when v_d.counterpart_account_id is null and v_d.sale_price > 0
                         then to_jsonb(array['El dinero de la venta quedó en «Cobros por identificar»: el contador lo lleva a Caja o Bancos.'])
                         else '[]'::jsonb end));
  elsif v_kind = 'deferred' then
    select * into v_y from public.asset_year_closes
     where id = public.try_uuid(split_part(p_id, ':', 2)) and tenant_id = public.current_tenant_id();
    if not found then
      return null;
    end if;
    v_lines := jsonb_build_array(
      jsonb_build_object('key', 'deferred_tax_asset', 'branch_id', null, 'amt', v_y.tax_generated - v_y.tax_reversed),
      jsonb_build_object('key', 'deferred_tax_income', 'branch_id', null, 'amt', -v_y.tax_generated),
      jsonb_build_object('key', 'deferred_tax_expense', 'branch_id', null, 'amt', v_y.tax_reversed));
    return jsonb_build_object('entity', v_y.legal_entity_id, 'branch', null, 'family', 'assets',
      'group', 'deferred:' || v_y.id,
      'memo', format('Impuesto diferido por depreciación del ejercicio %s', v_y.fiscal_year),
      'date', make_date(v_y.fiscal_year, 12, 31), 'change_date', null,
      'lines', (select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements(v_lines) x
                 where (x->>'amt')::numeric <> 0),
      'state', jsonb_build_object('fiscal_year', v_y.fiscal_year, 'rate', v_y.rate, 'tax_generated', v_y.tax_generated,
        'tax_reversed', v_y.tax_reversed,
        'warnings', to_jsonb(array['Provisional: la tarifa y el tratamiento del impuesto diferido los confirma el contador (docs/25 §8).'])));
  end if;
  return null;
end $$;
revoke all on function public.acct_asset_event_target(text) from public, anon, authenticated;

-- Las dos funciones de G16b que reparten y enumeran orígenes, con los de
-- activos (el cuerpo es el de 20261013120000; solo cambian las líneas
-- marcadas G15b).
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
    -- G15b: la depreciación de un mes cerrado, una baja o el impuesto diferido.
    when 'depreciation_period' then public.acct_depreciation_target(public.try_uuid(p_id))
    when 'asset_event' then public.acct_asset_event_target(p_id)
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
      -- G15b: los meses de depreciación cerrados (por su último día o por
      -- cuándo se cerraron), las bajas y los cierres del ejercicio.
      union select 'depreciation_period', dp.id::text from public.depreciation_periods dp
       where dp.tenant_id = v_tenant
         and (((dp.period + interval '1 month' - interval '1 day')::date between v_from and v_to)
              or (dp.closed_at >= v_tf and dp.closed_at < v_tt))
      union select 'asset_event', 'disposal:' || d.asset_id from public.asset_disposals d
       where d.tenant_id = v_tenant
         and (d.disposed_on between v_from and v_to or (d.created_at >= v_tf and d.created_at < v_tt))
      union select 'asset_event', 'deferred:' || y.id from public.asset_year_closes y
       where y.tenant_id = v_tenant
         and (make_date(y.fiscal_year, 12, 31) between v_from and v_to
              or (y.closed_at >= v_tf and y.closed_at < v_tt))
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
