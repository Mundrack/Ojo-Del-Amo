-- =====================================================================
-- G10 · Documentos del empleado (R25; docs/21 G10, docs/25 §5.7).
--
-- Certificados médicos, documento de discapacidad, CV, contratos, adendas y
-- finiquitos firmados (desde mayo de 2026 los custodia solo el empleador).
--
--   · bucket privado employee-documents SIN ninguna policy: nadie lo lista
--     ni lo lee por la API. Toda lectura pasa por la Edge Function
--     `employee-documents`, que pide employee_document_open (permiso,
--     motivo y huella) y recién entonces firma una URL de 60 segundos;
--   · employee_document_types: tipo, sensibilidad (normal o salud), base
--     legal y plazo (terminación + 5 años, relación + 3 años, vacante + 90
--     días). Los de salud piden hr.sensitive;
--   · employee_documents: la ficha de cada archivo, con su huella SHA-256,
--     su estado y su retención. Del certificado médico solo fechas, días y
--     si el IESS lo validó: nunca el diagnóstico ni el CIE-10;
--   · el archivo queda «en revisión» (pending_scan) hasta que lo libere el
--     antivirus (DR37, sin decidir) o el dueño con una nota (interino);
--   · legal_hold suspende el borrado (reclamo o inspección en curso);
--   · receipt-cleanup borra los archivos vencidos o descartados y
--     jobs_dispatch la despierta también por ellos.
-- Idempotente y no destructiva.
-- =====================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('employee-documents', 'employee-documents', false, 10485760,
        array['application/pdf', 'image/jpeg', 'image/png'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- ---------------------------------------------------------------------
-- 1) Tipos de documento (los del sistema y los que cree RRHH)
-- ---------------------------------------------------------------------
create table if not exists public.employee_document_types (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null default public.current_tenant_id()
              references public.tenants(id) on delete cascade,
  code        text not null check (code ~ '^[a-z0-9_]{2,40}$'),
  name        text not null check (char_length(btrim(name)) between 2 and 80),
  sensitivity text not null default 'normal' check (sensitivity in ('normal', 'health')),
  retention   text not null default 'termination_5y'
              check (retention in ('termination_5y', 'relationship_3y', 'vacancy_90d')),
  legal_basis text not null check (char_length(legal_basis) between 3 and 300),
  system      boolean not null default false,
  unique (tenant_id, code)
);
-- Cuánto se conserva cada cosa (G07: valores legales, no código). La ficha
-- y su expediente, 5 años después de la salida (propuesto, docs/25 §5.1);
-- lo de salud, 3; lo de un candidato, 90 días; lo que prueba un pago de la
-- nómina o de la liquidación, 7 (como la nómina, docs/02).
alter table public.employee_document_types drop constraint if exists employee_document_types_retention_check;
alter table public.employee_document_types add constraint employee_document_types_retention_check
  check (retention in ('termination_5y', 'relationship_3y', 'vacancy_90d', 'payroll_7y'));
insert into public.legal_parameters (key, label, value_kind, unit, affects) values
  ('employee_record_retention_years', 'Años que se conserva la ficha después de la salida', 'number', 'años', '{conservacion}'),
  ('health_record_retention_years', 'Años que se conservan los documentos de salud después de la salida', 'number', 'años', '{conservacion}'),
  ('candidate_record_retention_days', 'Días que se conservan los documentos de un candidato', 'number', 'días', '{conservacion}'),
  ('payroll_record_retention_years', 'Años que se conservan las pruebas de pago de la nómina y la liquidación', 'number', 'años', '{conservacion}')
on conflict (key) do nothing;
do $$
declare r record;
begin
  for r in select * from (values
    ('employee_record_retention_years', '5'::jsonb, 'Propuesta de docs/25 §5.1 (CT arts. 635 y 637), pendiente del reglamento de la SPDP', true),
    ('health_record_retention_years', '3'::jsonb, 'Propuesta de docs/25 §5.7 (LOPDP art. 26.b), pendiente del reglamento de la SPDP', true),
    ('candidate_record_retention_days', '90'::jsonb, 'Propuesta de docs/25 §5.7 (LOPDP, minimización), pendiente del reglamento de la SPDP', true),
    ('payroll_record_retention_years', '7'::jsonb, 'Código Tributario, arts. 55 y 96 (registros que respaldan lo declarado), como la nómina (docs/02)', true)
  ) as t(key, value, basis, provisional) loop
    if not exists (select 1 from public.legal_parameter_versions v where v.key = r.key and v.scope = 'EC') then
      insert into public.legal_parameter_versions (key, scope, value, applies_from, legal_basis, status, provisional,
        justification, approved_at)
      values (r.key, 'EC', r.value, date '2016-01-01', r.basis, 'approved', r.provisional,
        'Valor de arranque de la tercera revisión de RRHH (2026-10-13).', now());
    end if;
  end loop;
end $$;

insert into public.employee_document_types (code, name, sensitivity, retention, legal_basis, system)
select v.code, v.name, v.sensitivity, v.retention, v.basis, true
  from (values
    ('contrato', 'Contrato de trabajo', 'normal', 'termination_5y', 'CT art. 42.7; custodia del empleador (MDT-2023-140, reforma MDT-2025-053)'),
    ('adenda', 'Adenda (jornada, sueldo, cargo)', 'normal', 'termination_5y', 'CT art. 42.7; MDT-2026-059 (jornada de 4 días)'),
    ('finiquito', 'Acta de finiquito firmada', 'normal', 'payroll_7y', 'MDT-2023-140 art. 19 (reforma MDT-2025-053)'),
    ('cv', 'Hoja de vida', 'normal', 'termination_5y', 'CT art. 42.1 (competencias del contratado)'),
    ('titulo', 'Título o certificado de estudios', 'normal', 'termination_5y', 'CT art. 42.7 (expediente)'),
    ('certificado_medico', 'Certificado médico (sin diagnóstico)', 'health', 'relationship_3y', 'LOPDP art. 26.b; CT art. 42.19'),
    ('discapacidad', 'Documento de discapacidad', 'health', 'relationship_3y', 'LOPDP art. 26.b; Ley Orgánica de las Personas con Discapacidad (2025)'),
    ('otro', 'Otro documento del expediente', 'normal', 'termination_5y', 'CT art. 42.7 (expediente)')
  ) as v(code, name, sensitivity, retention, basis)
 where not exists (select 1 from public.employee_document_types t
                    where t.tenant_id = public.current_tenant_id() and t.code = v.code);

-- ---------------------------------------------------------------------
-- 2) La ficha de cada archivo
-- ---------------------------------------------------------------------
create table if not exists public.employee_documents (
  id                uuid primary key default gen_random_uuid(),
  tenant_id         uuid not null default public.current_tenant_id()
                    references public.tenants(id) on delete cascade,
  employee_id       uuid not null references public.employees(id) on delete restrict,
  type_id           uuid not null references public.employee_document_types(id) on delete restrict,
  -- Ruta sin datos personales: <tenant>/<empleado>/<tipo>/<uuid>.<ext>.
  file_path         text not null unique,
  file_name         text not null check (char_length(file_name) between 1 and 120),
  mime              text not null check (mime in ('application/pdf', 'image/jpeg', 'image/png')),
  size_bytes        int check (size_bytes is null or size_bytes between 1 and 10485760),
  sha256            text check (sha256 is null or sha256 ~ '^[0-9a-f]{64}$'),
  status            text not null default 'uploading'
                    check (status in ('uploading', 'pending_scan', 'clean', 'infected', 'deleted')),
  status_note       text check (status_note is null or char_length(status_note) <= 300),
  valid_until       date,
  medical_from      date,
  medical_to        date,
  medical_days      int check (medical_days is null or medical_days between 1 and 365),
  iess_validated    boolean,
  legal_hold        boolean not null default false,
  legal_hold_reason text check (legal_hold_reason is null or char_length(legal_hold_reason) <= 300),
  uploaded_by       uuid,
  uploaded_at       timestamptz not null default now(),
  released_by       uuid,
  released_at       timestamptz,
  deleted_at        timestamptz,
  file_removed_at   timestamptz,
  constraint employee_documents_medical check (medical_to is null or medical_from is null or medical_to >= medical_from)
);
create index if not exists employee_documents_employee_idx on public.employee_documents (employee_id);

alter table public.employee_document_types enable row level security;
alter table public.employee_documents enable row level security;
revoke all on public.employee_document_types, public.employee_documents from anon;
revoke insert, update, delete, truncate on public.employee_document_types, public.employee_documents from authenticated;
drop policy if exists employee_document_types_read on public.employee_document_types;
create policy employee_document_types_read on public.employee_document_types for select to authenticated
  using (tenant_id = public.current_tenant_id());
-- Solo los metadatos; el archivo, nunca por la API.
drop policy if exists employee_documents_read on public.employee_documents;
create policy employee_documents_read on public.employee_documents for select to authenticated
  using (tenant_id = public.current_tenant_id() and (select public.has_confidentiality())
         and exists (select 1 from public.employee_document_types t where t.id = type_id
                      and (case when t.sensitivity = 'health' then (select public.has_tenant_permission('hr.sensitive'))
                                else (select public.has_tenant_permission('hr.manage')) or (select public.has_tenant_permission('hr.sensitive')) end)));

-- El permiso que pide cada tipo.
create or replace function public.document_type_perm(p_type uuid)
returns text
language sql stable security definer
set search_path = public
as $$
  select case when sensitivity = 'health' then 'hr.sensitive' else 'hr.manage' end
    from public.employee_document_types where id = p_type;
$$;
revoke all on function public.document_type_perm(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) Subir: preparar la fila (como quien llama) y cerrar (service_role)
-- ---------------------------------------------------------------------
create or replace function public.employee_document_prepare(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_emp   uuid := public.try_uuid(p->>'employee_id');
  v_type  public.employee_document_types%rowtype;
  v_mime  text := coalesce(p->>'mime', '');
  v_size  int := public.try_int(p->>'size');
  v_name  text := left(regexp_replace(btrim(coalesce(p->>'file_name', '')), '[^A-Za-z0-9._ -]', '_', 'g'), 120);
  v_guard jsonb;
  v_id    uuid := gen_random_uuid();
  v_path  text;
begin
  select * into v_type from public.employee_document_types
   where id = public.try_uuid(p->>'type_id') and tenant_id = public.current_tenant_id();
  if v_type.id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el tipo de documento.');
  end if;
  v_guard := public.rrhh_guard(public.document_type_perm(v_type.id));
  if v_guard is not null then return v_guard; end if;
  if not exists (select 1 from public.employees where id = v_emp and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe.');
  end if;
  if v_mime not in ('application/pdf', 'image/jpeg', 'image/png') or v_size is null or v_size not between 1 and 10485760
     or char_length(v_name) < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Solo PDF, JPEG o PNG de hasta 10 MB.');
  end if;
  -- Del certificado médico: fechas y días, nunca el diagnóstico.
  if v_type.code = 'certificado_medico' and (public.try_date(p->>'medical_from') is null
     or public.try_int(p->>'medical_days') is null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Del certificado médico se guardan la fecha de inicio y los días (nunca el diagnóstico).');
  end if;
  v_path := public.current_tenant_id() || '/' || v_emp || '/' || v_type.code || '/' || v_id
            || case v_mime when 'application/pdf' then '.pdf' when 'image/jpeg' then '.jpg' else '.png' end;
  insert into public.employee_documents (id, employee_id, type_id, file_path, file_name, mime, size_bytes,
    valid_until, medical_from, medical_to, medical_days, iess_validated, uploaded_by)
  values (v_id, v_emp, v_type.id, v_path, v_name, v_mime, v_size, public.try_date(p->>'valid_until'),
    public.try_date(p->>'medical_from'), public.try_date(p->>'medical_to'), public.try_int(p->>'medical_days'),
    case when p ? 'iess_validated' then (p->>'iess_validated')::boolean end, auth.uid());
  return jsonb_build_object('ok', true, 'id', v_id, 'path', v_path);
end $$;
revoke all on function public.employee_document_prepare(jsonb) from public, anon;
grant execute on function public.employee_document_prepare(jsonb) to authenticated;

-- Antes de revisar el archivo subido: que sea de quien llama (o RRHH) y siga «subiendo».
create or replace function public.employee_document_finalize_authorize(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_doc   public.employee_documents%rowtype;
  v_guard jsonb;
begin
  select * into v_doc from public.employee_documents
   where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id();
  if v_doc.id is null or v_doc.status <> 'uploading' then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese documento no está esperando su archivo.');
  end if;
  v_guard := public.rrhh_guard(public.document_type_perm(v_doc.type_id));
  if v_guard is not null then return v_guard; end if;
  return jsonb_build_object('ok', true, 'path', v_doc.file_path, 'mime', v_doc.mime);
end $$;
revoke all on function public.employee_document_finalize_authorize(jsonb) from public, anon;
grant execute on function public.employee_document_finalize_authorize(jsonb) to authenticated;

-- El resultado de la revisión del archivo (solo service_role): bytes, huella y tipo real.
create or replace function public.employee_document_finalize(p_id uuid, p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_ok boolean := coalesce((p->>'ok')::boolean, false);
begin
  update public.employee_documents set
    status = case when v_ok then 'pending_scan' else 'deleted' end,
    sha256 = case when v_ok then lower(p->>'sha256') end,
    size_bytes = coalesce(public.try_int(p->>'size'), size_bytes),
    status_note = left(p->>'note', 300),
    deleted_at = case when v_ok then null else now() end,
    file_removed_at = case when v_ok or not coalesce((p->>'removed')::boolean, false) then null else now() end
  where id = p_id and status = 'uploading';
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese documento ya se cerró.');
  end if;
  insert into public.audit_log (actor, action, target_type, target_id, detail)
  values ((select uploaded_by from public.employee_documents where id = p_id),
          case when v_ok then 'hr.document_uploaded' else 'hr.document_rejected' end,
          'employee_document', p_id::text, jsonb_build_object('note', left(p->>'note', 120)));
  return jsonb_build_object('ok', true, 'status', case when v_ok then 'pending_scan' else 'deleted' end);
end $$;
revoke all on function public.employee_document_finalize(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.employee_document_finalize(uuid, jsonb) to service_role;

-- ---------------------------------------------------------------------
-- 4) Liberar, abrir, retener y descartar
-- ---------------------------------------------------------------------
-- Interino hasta DR37 (antivirus): el dueño lo revisa y lo libera con una nota.
create or replace function public.employee_document_release(p jsonb)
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
  update public.employee_documents set status = 'clean', released_by = auth.uid(), released_at = now(),
    status_note = v_note
   where id = v_id and status = 'pending_scan' and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese documento no está en revisión.');
  end if;
  perform public.log_audit('hr.document_released', 'employee_document', v_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.employee_document_release(jsonb) from public, anon;
grant execute on function public.employee_document_release(jsonb) to authenticated;

-- Abrir: permiso del tipo, documento liberado y un motivo; deja huella. La
-- Edge Function firma la URL (60 s) solo si esto dice ok.
create or replace function public.employee_document_open(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_doc    public.employee_documents%rowtype;
  v_reason text := btrim(coalesce(p->>'reason', ''));
  v_guard  jsonb;
begin
  select * into v_doc from public.employee_documents
   where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id();
  if v_doc.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese documento no existe.');
  end if;
  v_guard := public.rrhh_guard(public.document_type_perm(v_doc.type_id));
  if v_guard is not null then return v_guard; end if;
  if v_doc.status <> 'clean' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese documento todavía no está liberado (en revisión) o ya no existe.');
  end if;
  if char_length(v_reason) not between 5 and 200 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe para qué necesitas abrirlo.');
  end if;
  perform public.log_audit('hr.document_opened', 'employee_document', v_doc.id::text,
    jsonb_build_object('reason', v_reason, 'employee', v_doc.employee_id));
  return jsonb_build_object('ok', true, 'path', v_doc.file_path);
end $$;
revoke all on function public.employee_document_open(jsonb) from public, anon;
grant execute on function public.employee_document_open(jsonb) to authenticated;

create or replace function public.employee_document_hold(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.rrhh_guard('hr.manage');
  v_id     uuid := public.try_uuid(p->>'id');
  v_hold   boolean := coalesce((p->>'hold')::boolean, false);
  v_reason text := btrim(coalesce(p->>'reason', ''));
begin
  if v_guard is not null then return v_guard; end if;
  if v_hold and char_length(v_reason) not between 5 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe el reclamo o la inspección que suspende el borrado.');
  end if;
  update public.employee_documents set legal_hold = v_hold,
    legal_hold_reason = case when v_hold then v_reason end
   where id = v_id and tenant_id = public.current_tenant_id() and status <> 'deleted';
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese documento no existe.');
  end if;
  perform public.log_audit('hr.document_hold', 'employee_document', v_id::text, jsonb_build_object('hold', v_hold));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.employee_document_hold(jsonb) from public, anon;
grant execute on function public.employee_document_hold(jsonb) to authenticated;

-- Descartar un archivo subido por error (no si tiene retención legal).
create or replace function public.employee_document_discard(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_doc    public.employee_documents%rowtype;
  v_reason text := btrim(coalesce(p->>'reason', ''));
  v_guard  jsonb;
begin
  select * into v_doc from public.employee_documents
   where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id();
  if v_doc.id is null or v_doc.status = 'deleted' then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese documento no existe.');
  end if;
  v_guard := public.rrhh_guard(public.document_type_perm(v_doc.type_id));
  if v_guard is not null then return v_guard; end if;
  if v_doc.legal_hold then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Tiene retención legal (reclamo o inspección): no se borra.');
  end if;
  if char_length(v_reason) not between 5 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe por qué se descarta.');
  end if;
  update public.employee_documents set status = 'deleted', deleted_at = now(), status_note = v_reason
   where id = v_doc.id;
  perform public.log_audit('hr.document_discarded', 'employee_document', v_doc.id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.employee_document_discard(jsonb) from public, anon;
grant execute on function public.employee_document_discard(jsonb) to authenticated;

-- RRHH → Documentos: los tipos y los documentos de una persona (sin el archivo).
create or replace function public.employee_documents_overview(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_emp   uuid := public.try_uuid(p->>'employee_id');
  v_guard jsonb := public.rrhh_guard('hr.manage');
begin
  if v_guard is not null and public.has_tenant_permission('hr.sensitive') then
    v_guard := public.rrhh_guard('hr.sensitive');
  end if;
  if v_guard is not null then return v_guard; end if;
  return jsonb_build_object('ok', true,
    'can_release', public.is_admin(),
    'types', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'code', t.code, 'name', t.name,
               'sensitivity', t.sensitivity, 'retention', t.retention, 'legal_basis', t.legal_basis) order by t.system desc, t.name)
               from public.employee_document_types t where t.tenant_id = public.current_tenant_id()
                and (t.sensitivity = 'normal' or public.has_tenant_permission('hr.sensitive'))), '[]'::jsonb),
    'documents', coalesce((select jsonb_agg(jsonb_build_object(
               'id', d.id, 'type', t.name, 'sensitivity', t.sensitivity, 'file_name', d.file_name,
               'status', d.status, 'status_note', d.status_note, 'uploaded_at', d.uploaded_at,
               'valid_until', d.valid_until, 'medical_from', d.medical_from, 'medical_to', d.medical_to,
               'medical_days', d.medical_days, 'iess_validated', d.iess_validated,
               'legal_hold', d.legal_hold, 'legal_hold_reason', d.legal_hold_reason) order by d.uploaded_at desc)
               from public.employee_documents d join public.employee_document_types t on t.id = d.type_id
              where d.employee_id = v_emp and d.tenant_id = public.current_tenant_id() and d.status <> 'deleted'
                and (t.sensitivity = 'normal' or public.has_tenant_permission('hr.sensitive'))), '[]'::jsonb));
end $$;
revoke all on function public.employee_documents_overview(jsonb) from public, anon;
grant execute on function public.employee_documents_overview(jsonb) to authenticated;

create or replace function public.save_document_type(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('hr.manage');
  v_name  text := btrim(coalesce(p->>'name', ''));
  v_code  text := left(regexp_replace(lower(v_name), '[^a-z0-9]+', '_', 'g'), 40);
  v_id    uuid;
begin
  if v_guard is not null then return v_guard; end if;
  if char_length(v_name) not between 2 and 80 or char_length(v_code) < 2 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El tipo va de 2 a 80 caracteres.');
  end if;
  -- Un tipo propio es del expediente (normal); los de salud los fija el sistema.
  insert into public.employee_document_types (code, name, sensitivity, retention, legal_basis)
  values (v_code, v_name, 'normal', 'termination_5y', 'CT art. 42.7 (expediente)')
  on conflict (tenant_id, code) do update set name = excluded.name
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_document_type(jsonb) from public, anon;
grant execute on function public.save_document_type(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 5) Lo que se borra: descartados y vencidos sin retención (service_role)
-- ---------------------------------------------------------------------
create or replace function public.employee_documents_to_remove(p_limit int)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'path', x.file_path)), '[]'::jsonb) from (
    select d.id, d.file_path
      from public.employee_documents d
      join public.employee_document_types t on t.id = d.type_id
      join public.employees e on e.id = d.employee_id
     where d.file_removed_at is null and not d.legal_hold
       -- Una subida que quedó a medias más de un día también se borra (la
       -- revisión de G14a, seg-2: nadie la ve ni la puede descartar).
       and (d.status = 'deleted' or (d.status = 'uploading' and d.uploaded_at < now() - interval '1 day')
            or (t.retention = 'termination_5y' and e.terminated_on is not null
                and e.terminated_on + make_interval(years => public.legal_num('employee_record_retention_years')::int) < now())
            or (t.retention = 'relationship_3y' and e.terminated_on is not null
                and e.terminated_on + make_interval(years => public.legal_num('health_record_retention_years')::int) < now())
            or (t.retention = 'payroll_7y' and e.terminated_on is not null
                and e.terminated_on + make_interval(years => public.legal_num('payroll_record_retention_years')::int) < now())
            or (t.retention = 'vacancy_90d'
                and d.uploaded_at + make_interval(days => public.legal_num('candidate_record_retention_days')::int) < now()))
     order by d.uploaded_at
     limit greatest(least(coalesce(p_limit, 50), 200), 1)) x;
$$;
revoke all on function public.employee_documents_to_remove(int) from public, anon, authenticated;
grant execute on function public.employee_documents_to_remove(int) to service_role;

create or replace function public.employee_documents_mark_removed(p_ids uuid[])
returns int
language plpgsql security definer
set search_path = public
as $$
declare v_count int;
begin
  update public.employee_documents set file_removed_at = now(),
    status = 'deleted', deleted_at = coalesce(deleted_at, now())
   where id = any(p_ids) and file_removed_at is null and not legal_hold;
  get diagnostics v_count = row_count;
  return v_count;
end $$;
revoke all on function public.employee_documents_mark_removed(uuid[]) from public, anon, authenticated;
grant execute on function public.employee_documents_mark_removed(uuid[]) to service_role;

-- jobs_dispatch · versión H26 + H27 + G10 (también los documentos por borrar)
create or replace function public.jobs_dispatch(p_function text)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_base  text;
  v_token text;
begin
  if p_function not in ('sri-invoices', 'receipt-cleanup') then
    return;
  end if;
  -- Solo si hay algo que hacer: la cola del SRI o archivos por borrar.
  if p_function = 'sri-invoices' and (not public.is_module_enabled('module_facturacion')
     or cardinality(public.sri_due_invoices(1)) = 0) then
    return;
  end if;
  if p_function = 'receipt-cleanup'
     and not exists (select 1 from public.receipt_cleanup_queue where processed_at is null)
     and jsonb_array_length(public.invoices_expired(1)) = 0
     and jsonb_array_length(public.employee_documents_to_remove(1)) = 0 then
    return;
  end if;
  select decrypted_secret into v_base from vault.decrypted_secrets where name = 'jobs_base_url';
  select decrypted_secret into v_token from vault.decrypted_secrets where name = 'jobs_dispatch_token';
  if v_base is null or v_token is null then
    return;
  end if;
  perform net.http_post(
    url := rtrim(v_base, '/') || '/' || p_function,
    body := jsonb_build_object('action', 'process_queue'),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-dispatch-token', v_token),
    timeout_milliseconds := 30000);
end $$;
revoke all on function public.jobs_dispatch(text) from public, anon, authenticated;
