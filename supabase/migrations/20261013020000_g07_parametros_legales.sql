-- =====================================================================
-- G07 · Parámetros legales con vigencia y consola del desarrollador
-- (R28, R32; docs/21 G07, docs/25 §3 regla 3 y §6.6).
--
-- Cada valor que fija la ley (SBU, tasas del IESS, tabla del impuesto a la
-- renta, canasta, feriados, topes de depreciación…) vive aquí, con desde
-- cuándo rige, su base legal y su evidencia. Cambiarlo no toca el código ni
-- pide un deploy: lo teclea el desarrollador en la consola de la plataforma
-- (/plataforma), nunca una IA, y rige para todos los negocios desde su fecha.
--
--   · legal_parameters: el catálogo (qué es, de qué forma y qué afecta);
--   · legal_parameter_versions: valor, ámbito (EC, EC-sierra, EC-insular…),
--     vigencia, base legal, evidencia y estado. Dos versiones aprobadas de la
--     misma clave y ámbito no se cruzan (exclude using gist);
--   · legal_param(clave, fecha, ámbito): resuelve de lo particular a lo
--     general (EC-insular → EC);
--   · platform_admins: el rol de plataforma (el desarrollador). Se carga por
--     SQL controlado, nunca desde la API;
--   · legal_param_notices: al aprobar un valor nuevo, cada negocio recibe un
--     aviso que RRHH y contabilidad confirman antes de cerrar la nómina.
-- Los valores de arranque son los de docs/25 §5, con su estado: lo PROBABLE o
-- DUDOSO entra como provisional y la pantalla lo dice.
-- Idempotente y no destructiva.
-- =====================================================================

create extension if not exists btree_gist with schema extensions;

-- ---------------------------------------------------------------------
-- 1) El rol de plataforma
-- ---------------------------------------------------------------------
create table if not exists public.platform_admins (
  user_id  uuid primary key references auth.users(id) on delete cascade,
  added_at timestamptz not null default now()
);
alter table public.platform_admins enable row level security;
revoke all on public.platform_admins from anon, authenticated;

create or replace function public.is_platform_admin()
returns boolean
language sql stable security definer
set search_path = public
as $$
  select auth.uid() is not null and exists (select 1 from public.platform_admins where user_id = auth.uid());
$$;
revoke all on function public.is_platform_admin() from public, anon;
grant execute on function public.is_platform_admin() to authenticated;

-- ---------------------------------------------------------------------
-- 2) El catálogo y sus versiones
-- ---------------------------------------------------------------------
create table if not exists public.legal_parameters (
  key        text primary key check (key ~ '^[a-z0-9_.]{2,60}$'),
  label      text not null check (char_length(label) between 3 and 200),
  value_kind text not null check (value_kind in ('number', 'percent', 'money', 'table', 'dates', 'json')),
  unit       text,
  affects    text[] not null default '{}',
  created_at timestamptz not null default now()
);

create table if not exists public.legal_parameter_versions (
  id               uuid primary key default gen_random_uuid(),
  key              text not null references public.legal_parameters(key) on delete restrict,
  scope            text not null default 'EC' check (scope ~ '^EC(-[a-z_]+)*$'),
  value            jsonb not null,
  applies_from     date not null,
  applies_to       date,
  legal_basis      text not null check (char_length(legal_basis) between 3 and 300),
  source_url       text check (source_url is null or source_url ~ '^https://'),
  evidence_excerpt text check (evidence_excerpt is null or char_length(evidence_excerpt) <= 4000),
  evidence_hash    text check (evidence_hash is null or evidence_hash ~ '^[0-9a-f]{64}$'),
  justification    text check (justification is null or char_length(justification) <= 1000),
  status           text not null default 'draft'
                   check (status in ('draft', 'approved', 'rejected', 'superseded')),
  provisional      boolean not null default false,
  decision_note    text check (decision_note is null or char_length(decision_note) <= 500),
  created_by       uuid,
  created_at       timestamptz not null default now(),
  approved_by      uuid,
  approved_at      timestamptz,
  constraint legal_parameter_versions_dates check (applies_to is null or applies_to >= applies_from),
  constraint legal_parameter_versions_no_overlap exclude using gist (
    key with =, scope with =, daterange(applies_from, applies_to, '[]') with &&
  ) where (status = 'approved')
);
create index if not exists legal_parameter_versions_key_idx
  on public.legal_parameter_versions (key, scope, applies_from desc);

-- La ley es pública: cualquier sesión la lee (la pantalla muestra el SBU,
-- los topes…). Nadie escribe por REST: solo la consola, por funciones.
alter table public.legal_parameters enable row level security;
alter table public.legal_parameter_versions enable row level security;
revoke all on public.legal_parameters, public.legal_parameter_versions from anon;
revoke insert, update, delete, truncate on public.legal_parameters, public.legal_parameter_versions from authenticated;
drop policy if exists legal_parameters_read on public.legal_parameters;
create policy legal_parameters_read on public.legal_parameters for select to authenticated using (true);
drop policy if exists legal_parameter_versions_read on public.legal_parameter_versions;
create policy legal_parameter_versions_read on public.legal_parameter_versions for select to authenticated
  using (status in ('approved', 'superseded') or (select public.is_platform_admin()));

-- ---------------------------------------------------------------------
-- 3) La lectura: de lo particular a lo general
-- ---------------------------------------------------------------------
create or replace function public.legal_param_full(p_key text, p_on date default null, p_scope text default 'EC')
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object('id', v.id, 'value', v.value, 'provisional', v.provisional,
                            'scope', v.scope, 'applies_from', v.applies_from)
    from public.legal_parameter_versions v
   where v.key = p_key and v.status = 'approved'
     and coalesce(p_on, (now() at time zone 'America/Guayaquil')::date)
         between v.applies_from and coalesce(v.applies_to, 'infinity'::date)
     and (coalesce(p_scope, 'EC') = v.scope or coalesce(p_scope, 'EC') like v.scope || '-%')
   order by char_length(v.scope) desc
   limit 1;
$$;
revoke all on function public.legal_param_full(text, date, text) from public, anon;
grant execute on function public.legal_param_full(text, date, text) to authenticated;

create or replace function public.legal_param(p_key text, p_on date default null, p_scope text default 'EC')
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select public.legal_param_full(p_key, p_on, p_scope) -> 'value';
$$;
revoke all on function public.legal_param(text, date, text) from public, anon;
grant execute on function public.legal_param(text, date, text) to authenticated;

-- Un valor numérico que el cálculo necesita: si falta, error claro (nunca 0).
create or replace function public.legal_num(p_key text, p_on date default null, p_scope text default 'EC')
returns numeric
language plpgsql stable security definer
set search_path = public
as $$
declare v jsonb := public.legal_param(p_key, p_on, p_scope);
begin
  if v is null or jsonb_typeof(v) <> 'number' then
    raise exception 'Falta el parámetro legal % vigente al % (%).', p_key,
      coalesce(p_on, (now() at time zone 'America/Guayaquil')::date), coalesce(p_scope, 'EC')
      using errcode = 'P0001';
  end if;
  return (v #>> '{}')::numeric;
end $$;
revoke all on function public.legal_num(text, date, text) from public, anon;
grant execute on function public.legal_num(text, date, text) to authenticated;

-- Los permisos de RRHH y de nómina valen para todo el negocio: la nómina,
-- las fichas y los parámetros no se parten por sucursal. Un rol asignado
-- solo a una sucursal (G03) no los abre; hr.view sí se usa por sucursal.
create or replace function public.has_tenant_permission(p_key text)
returns boolean
language plpgsql stable security definer
set search_path = public
as $$
declare v_ids uuid[];
begin
  if auth.uid() is null then
    return false;
  end if;
  if public.is_admin() then
    return true;
  end if;
  v_ids := public.permission_branches(p_key);
  return cardinality(v_ids) > 0
     and not exists (select 1 from public.branches b
                      where b.tenant_id = public.current_tenant_id() and not (b.id = any (v_ids)));
end $$;
revoke all on function public.has_tenant_permission(text) from public, anon;
grant execute on function public.has_tenant_permission(text) to authenticated;

-- ---------------------------------------------------------------------
-- 4) Los avisos a cada negocio cuando se aprueba un valor nuevo
-- ---------------------------------------------------------------------
create table if not exists public.legal_param_notices (
  id                       uuid primary key default gen_random_uuid(),
  tenant_id                uuid not null references public.tenants(id) on delete cascade,
  version_id               uuid not null references public.legal_parameter_versions(id) on delete cascade,
  created_at               timestamptz not null default now(),
  hr_confirmed_by          uuid,
  hr_confirmed_at          timestamptz,
  accounting_confirmed_by  uuid,
  accounting_confirmed_at  timestamptz,
  unique (tenant_id, version_id)
);
alter table public.legal_param_notices enable row level security;
revoke all on public.legal_param_notices from anon;
revoke insert, update, delete, truncate on public.legal_param_notices from authenticated;
drop policy if exists legal_param_notices_read on public.legal_param_notices;
create policy legal_param_notices_read on public.legal_param_notices for select to authenticated
  using (tenant_id = public.current_tenant_id()
         and ((select public.has_tenant_permission('payroll.review')) or (select public.has_tenant_permission('payroll.approve'))));

-- RRHH confirma su parte y contabilidad la suya (personas distintas no hace
-- falta aquí: cada una confirma que lo vio).
create or replace function public.confirm_legal_notice(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id   uuid := public.try_uuid(p->>'notice_id');
  v_role text := coalesce(p->>'as', '');
begin
  if v_role = 'hr' and not public.has_tenant_permission('payroll.review') then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo RRHH confirma por RRHH.');
  elsif v_role = 'accounting' and not public.has_tenant_permission('payroll.approve') then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo contabilidad confirma por contabilidad.');
  elsif v_role not in ('hr', 'accounting') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Confirma como RRHH o como contabilidad.');
  end if;
  update public.legal_param_notices set
    hr_confirmed_by = case when v_role = 'hr' then auth.uid() else hr_confirmed_by end,
    hr_confirmed_at = case when v_role = 'hr' then now() else hr_confirmed_at end,
    accounting_confirmed_by = case when v_role = 'accounting' then auth.uid() else accounting_confirmed_by end,
    accounting_confirmed_at = case when v_role = 'accounting' then now() else accounting_confirmed_at end
   where id = v_id and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese aviso no existe.');
  end if;
  perform public.log_audit('legal.notice_confirmed', 'legal_param_notice', v_id::text, jsonb_build_object('as', v_role));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.confirm_legal_notice(jsonb) from public, anon;
grant execute on function public.confirm_legal_notice(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 5) La consola del desarrollador (solo el rol de plataforma)
-- ---------------------------------------------------------------------
-- El valor, escrito como lo diría una norma ecuatoriana (482,00; la fracción
-- básica 12.208; el tope 1.035,47) o como número (482.00), buscado ENTERO en
-- el texto de la evidencia: sin dígitos pegados ni un separador seguido de
-- otro dígito (48 no está en «482,00», ni 83 en «830,15»). Hallado con G08.
create or replace function public.legal_value_in_text(p_value jsonb, p_text text)
returns boolean
language plpgsql immutable
set search_path = ''
as $$
declare
  v numeric;
  t text := coalesce(p_text, '');
  c text;
begin
  if p_value is null or jsonb_typeof(p_value) <> 'number' then
    return false;
  end if;
  v := (p_value #>> '{}')::numeric;
  foreach c in array array[
    trim(to_char(v, 'FM999999999990.00')),
    replace(trim(to_char(v, 'FM999999999990.00')), '.', ','),
    trim(trailing '.' from trim(to_char(v, 'FM999999999990.99'))),
    replace(trim(trailing '.' from trim(to_char(v, 'FM999999999990.99'))), '.', ','),
    trim(to_char(v, 'FM999G999G999G990D00')),
    trim(trailing '.' from trim(to_char(v, 'FM999999999990.9999'))),
    replace(trim(trailing '.' from trim(to_char(v, 'FM999999999990.9999'))), '.', ','),
    -- Punto de miles y coma decimal.
    translate(trim(to_char(v, 'FM999G999G999G990D00')), ',.', '.,'),
    case when v = trunc(v) then translate(trim(to_char(v, 'FM999G999G999G990')), ',', '.') end]
  loop
    continue when c is null or c = '';
    if t ~ ('(^|[^0-9])(?<![0-9][.,])' || regexp_replace(c, '([.,])', '\\\1', 'g') || '(?![0-9])(?![.,][0-9])') then
      return true;
    end if;
  end loop;
  return false;
end $$;
revoke all on function public.legal_value_in_text(jsonb, text) from public, anon, authenticated;

create or replace function public.platform_param_draft(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_key     text := btrim(coalesce(p->>'key', ''));
  v_scope   text := coalesce(nullif(btrim(p->>'scope'), ''), 'EC');
  v_value   jsonb := p->'value';
  v_from    date := public.try_date(p->>'applies_from');
  v_to      date := public.try_date(p->>'applies_to');
  v_basis   text := btrim(coalesce(p->>'legal_basis', ''));
  v_excerpt text := nullif(btrim(coalesce(p->>'evidence_excerpt', '')), '');
  v_just    text := nullif(btrim(coalesce(p->>'justification', '')), '');
  v_url     text := nullif(btrim(coalesce(p->>'source_url', '')), '');
  v_hash    text := nullif(lower(btrim(coalesce(p->>'evidence_hash', ''))), '');
  v_kind    text;
  v_id      uuid;
begin
  if not public.is_platform_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el desarrollador de la plataforma.');
  end if;
  select value_kind into v_kind from public.legal_parameters where key = v_key;
  if v_kind is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Ese parámetro no está en el catálogo.');
  end if;
  if v_from is null or (v_to is not null and v_to < v_from) or char_length(v_basis) not between 3 and 300
     or v_scope !~ '^EC(-[a-z_]+)*$' or (v_url is not null and v_url !~ '^https://')
     or (v_hash is not null and v_hash !~ '^[0-9a-f]{64}$') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa la vigencia, el ámbito, la base legal, el enlace (https) y la huella (SHA-256).');
  end if;
  if (v_kind in ('number', 'percent', 'money') and jsonb_typeof(v_value) is distinct from 'number')
     or (v_kind = 'table' and jsonb_typeof(v_value) is distinct from 'array')
     or (v_kind = 'dates' and (jsonb_typeof(v_value) is distinct from 'array'
         or exists (select 1 from jsonb_array_elements_text(v_value) d where public.try_date(d) is null)))
     or v_value is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El valor no tiene la forma de ese parámetro.');
  end if;
  -- El valor tecleado tiene que aparecer en la evidencia, o se justifica por escrito.
  if not public.legal_value_in_text(v_value, v_excerpt) and char_length(coalesce(v_just, '')) < 20 then
    return jsonb_build_object('ok', false, 'error', 'evidence_required',
      'message', 'El valor no aparece en el extracto de la evidencia: pega el texto de la norma o justifica por escrito (20 caracteres o más).');
  end if;
  insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis,
    source_url, evidence_excerpt, evidence_hash, justification, provisional, created_by)
  values (v_key, v_scope, v_value, v_from, v_to, v_basis, v_url, v_excerpt, v_hash, v_just,
    coalesce((p->>'provisional')::boolean, false), auth.uid())
  returning id into v_id;
  perform public.log_audit('legal.param_drafted', 'legal_parameter_version', v_id::text,
    jsonb_build_object('key', v_key, 'scope', v_scope, 'applies_from', v_from));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.platform_param_draft(jsonb) from public, anon;
grant execute on function public.platform_param_draft(jsonb) to authenticated;

-- Aprobar o rechazar un borrador. Aprobar cierra la versión anterior y avisa
-- a cada negocio; un cambio de más del 20 % pide una confirmación extra.
create or replace function public.platform_param_decide(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id      uuid := public.try_uuid(p->>'id');
  v_approve boolean := coalesce((p->>'approve')::boolean, false);
  v_confirm boolean := coalesce((p->>'confirm_big_change')::boolean, false);
  v_note    text := nullif(btrim(coalesce(p->>'note', '')), '');
  v_row     public.legal_parameter_versions%rowtype;
  v_prev    public.legal_parameter_versions%rowtype;
  v_same    public.legal_parameter_versions%rowtype;
  v_change  numeric;
begin
  if not public.is_platform_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el desarrollador de la plataforma.');
  end if;
  select * into v_row from public.legal_parameter_versions where id = v_id and status = 'draft' for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese borrador no existe o ya se decidió.');
  end if;
  if not v_approve then
    if char_length(coalesce(v_note, '')) < 3 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe por qué se rechaza.');
    end if;
    update public.legal_parameter_versions set status = 'rejected', decision_note = v_note,
      approved_by = auth.uid(), approved_at = now() where id = v_id;
    perform public.log_audit('legal.param_rejected', 'legal_parameter_version', v_id::text, '{}'::jsonb);
    return jsonb_build_object('ok', true, 'status', 'rejected');
  end if;
  -- Una versión aprobada que empieza el mismo día: la nueva la reemplaza
  -- (corrige un valor mal escrito o confirma uno provisional). Las nóminas
  -- cerradas guardan la vieja en su copia; las abiertas piden recalcular.
  select * into v_same from public.legal_parameter_versions
   where key = v_row.key and scope = v_row.scope and status = 'approved'
     and applies_from = v_row.applies_from
   for update;
  -- La versión vigente justo antes de la nueva (mismo parámetro y ámbito).
  select * into v_prev from public.legal_parameter_versions
   where key = v_row.key and scope = v_row.scope and status = 'approved'
     and applies_from < v_row.applies_from
     and coalesce(applies_to, 'infinity'::date) >= v_row.applies_from
   for update;
  if v_same.id is not null then
    v_prev := v_same;
  end if;
  if v_prev.id is not null and jsonb_typeof(v_prev.value) = 'number' and jsonb_typeof(v_row.value) = 'number'
     and (v_prev.value #>> '{}')::numeric <> 0 then
    v_change := abs((v_row.value #>> '{}')::numeric / (v_prev.value #>> '{}')::numeric - 1);
    if v_change > 0.20 and not v_confirm then
      return jsonb_build_object('ok', false, 'error', 'needs_confirmation',
        'message', format('El valor cambia un %s %% respecto del vigente: confírmalo de nuevo.', round(v_change * 100, 1)));
    end if;
  end if;
  -- Un reemplazo del mismo día que termina antes que la reemplazada dejaría
  -- días sin valor (y toda nómina de esos días fallaría), salvo que otra
  -- versión empiece justo al día siguiente.
  if v_same.id is not null
     and coalesce(coalesce(v_row.applies_to, v_same.applies_to), 'infinity'::date)
         < coalesce(v_same.applies_to, 'infinity'::date)
     and not exists (select 1 from public.legal_parameter_versions n
                      where n.key = v_row.key and n.scope = v_row.scope and n.status = 'approved'
                        and n.applies_from = coalesce(v_row.applies_to, v_same.applies_to) + 1) then
    return jsonb_build_object('ok', false, 'error', 'gap',
      'message', 'La versión nueva termina antes que la que reemplaza y dejaría días sin valor: ajusta su vigencia.');
  end if;
  -- Todo o nada: si la aprobación se cruza con otra versión, no queda
  -- ningún cambio a medias (ni la anterior recortada ni la reemplazada).
  begin
    if v_same.id is not null then
      update public.legal_parameter_versions set status = 'superseded',
             decision_note = left(coalesce(decision_note || ' · ', '') || 'Reemplazada por ' || v_row.id, 500)
       where id = v_same.id;
      -- Sin fecha final propia, la nueva termina donde terminaba la reemplazada.
      if v_row.applies_to is null and v_same.applies_to is not null then
        update public.legal_parameter_versions set applies_to = v_same.applies_to where id = v_id;
      end if;
    elsif v_prev.id is not null then
      update public.legal_parameter_versions set applies_to = v_row.applies_from - 1 where id = v_prev.id;
    end if;
    update public.legal_parameter_versions set status = 'approved', decision_note = v_note,
      approved_by = auth.uid(), approved_at = now() where id = v_id;
  exception when exclusion_violation then
    return jsonb_build_object('ok', false, 'error', 'overlap',
      'message', 'Se cruza con otra versión aprobada de ese parámetro y ámbito: ajusta la vigencia.');
  end;
  insert into public.legal_param_notices (tenant_id, version_id)
  select t.id, v_id from public.tenants t
  on conflict do nothing;
  perform public.log_audit('legal.param_approved', 'legal_parameter_version', v_id::text,
    jsonb_build_object('key', v_row.key, 'scope', v_row.scope, 'applies_from', v_row.applies_from,
                       'closed_previous', case when v_same.id is null then v_prev.id end,
                       'replaced', v_same.id));
  return jsonb_build_object('ok', true, 'status', 'approved',
    'closed_previous', case when v_same.id is null then v_prev.id end, 'replaced', v_same.id);
end $$;
revoke all on function public.platform_param_decide(jsonb) from public, anon;
grant execute on function public.platform_param_decide(jsonb) to authenticated;

-- Todo lo que la consola muestra: el catálogo con su valor vigente hoy, los
-- borradores y la historia reciente.
create or replace function public.platform_params_overview()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare v_today date := (now() at time zone 'America/Guayaquil')::date;
begin
  if not public.is_platform_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el desarrollador de la plataforma.');
  end if;
  return jsonb_build_object('ok', true,
    'parameters', coalesce((
      select jsonb_agg(jsonb_build_object(
               'key', lp.key, 'label', lp.label, 'value_kind', lp.value_kind, 'unit', lp.unit,
               'affects', lp.affects,
               'versions', coalesce((
                 select jsonb_agg(jsonb_build_object(
                          'id', v.id, 'scope', v.scope, 'value', v.value, 'applies_from', v.applies_from,
                          'applies_to', v.applies_to, 'status', v.status, 'provisional', v.provisional,
                          'legal_basis', v.legal_basis, 'source_url', v.source_url,
                          'current', v.status = 'approved' and v_today between v.applies_from
                                     and coalesce(v.applies_to, 'infinity'::date))
                        order by v.applies_from desc, v.scope)
                   from public.legal_parameter_versions v where v.key = lp.key), '[]'::jsonb))
             order by lp.key)
        from public.legal_parameters lp), '[]'::jsonb));
end $$;
revoke all on function public.platform_params_overview() from public, anon;
grant execute on function public.platform_params_overview() to authenticated;

-- ---------------------------------------------------------------------
-- 6) El catálogo y los valores de arranque (docs/25 §5, verificados al
--    2026-10-09). provisional = PROBABLE o DUDOSO: lo confirma el contador.
-- ---------------------------------------------------------------------
insert into public.legal_parameters (key, label, value_kind, unit, affects) values
  ('sbu', 'Salario básico unificado', 'money', 'USD/mes', '{nomina,decimo_cuarto,liquidacion,validaciones}'),
  ('hour_divisor', 'Horas del mes para el valor hora', 'number', 'horas', '{nomina,horas_extra}'),
  ('night_surcharge_pct', 'Recargo nocturno (19:00–06:00)', 'percent', '%', '{nomina}'),
  ('supplementary_pct', 'Recargo de horas suplementarias', 'percent', '%', '{nomina}'),
  ('late_night_supplementary_pct', 'Recargo de suplementarias de 24:00 a 06:00', 'percent', '%', '{nomina}'),
  ('extraordinary_pct', 'Recargo de sábado, domingo y feriado', 'percent', '%', '{nomina}'),
  ('max_supplementary_day', 'Máximo de horas suplementarias al día', 'number', 'horas', '{horarios}'),
  ('max_supplementary_week', 'Máximo de horas suplementarias a la semana', 'number', 'horas', '{horarios}'),
  ('daily_hours', 'Jornada ordinaria diaria', 'number', 'horas', '{horarios,nomina}'),
  ('weekly_hours', 'Jornada ordinaria semanal', 'number', 'horas', '{horarios,nomina}'),
  ('iess_personal_pct', 'Aporte personal al IESS', 'percent', '%', '{nomina}'),
  ('iess_employer_pct', 'Aporte patronal al IESS', 'percent', '%', '{nomina,costo}'),
  ('iece_pct', 'IECE (a cargo del empleador)', 'percent', '%', '{costo}'),
  ('secap_pct', 'SECAP (a cargo del empleador)', 'percent', '%', '{costo}'),
  ('reserve_fund_pct', 'Fondos de reserva desde el mes 13', 'percent', '%', '{nomina,liquidacion}'),
  ('reserve_fund_from_month', 'Mes de antigüedad desde el que se pagan fondos de reserva', 'number', 'meses', '{nomina}'),
  ('d14_period_start_month', 'Mes en que empieza el periodo del décimo cuarto', 'number', 'mes', '{decimo_cuarto,liquidacion}'),
  ('vacation_base_days', 'Días de vacaciones al año', 'number', 'días', '{vacaciones}'),
  ('vacation_extra_after_years', 'Años desde los que suma un día de vacaciones por año', 'number', 'años', '{vacaciones}'),
  ('vacation_extra_max_days', 'Máximo de días adicionales de vacaciones', 'number', 'días', '{vacaciones}'),
  ('vacation_divisor', 'Divisor del valor de las vacaciones', 'number', '', '{vacaciones,liquidacion,costo}'),
  ('desahucio_pct', 'Bonificación por desahucio por año de servicio', 'percent', '%', '{liquidacion}'),
  ('dismissal_min_salaries', 'Indemnización por despido hasta 3 años (sueldos)', 'number', 'sueldos', '{liquidacion}'),
  ('dismissal_threshold_years', 'Años hasta los que se pagan las indemnizaciones mínimas', 'number', 'años', '{liquidacion}'),
  ('dismissal_max_salaries', 'Tope de la indemnización por despido (sueldos)', 'number', 'sueldos', '{liquidacion}'),
  ('profit_share_days_pct', 'Utilidades: parte por días trabajados', 'percent', '%', '{utilidades}'),
  ('profit_share_dependents_pct', 'Utilidades: parte por cargas familiares', 'percent', '%', '{utilidades}'),
  ('dignified_wage', 'Salario digno del año', 'money', 'USD/mes', '{salario_digno}'),
  ('family_basket', 'Canasta familiar básica (enero)', 'money', 'USD', '{impuesto_renta}'),
  ('ir_basic_fraction', 'Fracción básica desgravada del impuesto a la renta', 'money', 'USD/año', '{impuesto_renta}'),
  ('ir_table', 'Tabla del impuesto a la renta de personas naturales', 'table', 'USD/año', '{impuesto_renta}'),
  ('ir_personal_expense_rebate_pct', 'Rebaja por gastos personales', 'percent', '%', '{impuesto_renta}'),
  ('ir_personal_expense_caps', 'Tope de gastos personales en canastas, por número de cargas', 'table', 'canastas', '{impuesto_renta}'),
  ('minor_max_daily_hours', 'Jornada máxima diaria de adolescentes (15 a 17)', 'number', 'horas', '{horarios,validaciones}'),
  ('minor_max_weekly_hours', 'Jornada máxima semanal de adolescentes (15 a 17)', 'number', 'horas', '{horarios,validaciones}'),
  ('ipceg_index', 'Índice de precios de Galápagos (IPCEG)', 'number', '', '{nomina}'),
  ('holidays', 'Feriados nacionales', 'dates', '', '{horarios,nomina,calendario}'),
  ('dep_cap_buildings_pct', 'Tope de depreciación de inmuebles', 'percent', '%/año', '{activos}'),
  ('dep_cap_machinery_pct', 'Tope de depreciación de instalaciones, maquinaria, equipos y muebles', 'percent', '%/año', '{activos}'),
  ('dep_cap_vehicles_pct', 'Tope de depreciación de vehículos', 'percent', '%/año', '{activos}'),
  ('dep_cap_it_pct', 'Tope de depreciación de equipos de cómputo y software', 'percent', '%/año', '{activos}')
on conflict (key) do nothing;

-- Los valores de arranque entran aprobados (los verificó la investigación de
-- docs/25, con su estado). Solo si la clave todavía no tiene versiones.
do $$
declare r record;
begin
  for r in select * from (values
    ('sbu', 'EC', '460'::jsonb, date '2024-01-01', date '2024-12-31', 'SBU 2024 (acuerdo ministerial anual del MDT)', true),
    ('sbu', 'EC', '470'::jsonb, date '2025-01-01', date '2025-12-31', 'SBU 2025 (acuerdo ministerial anual del MDT)', true),
    ('sbu', 'EC', '482'::jsonb, date '2026-01-01', null, 'Acuerdo MDT-2025-195 (SBU 2026)', false),
    ('hour_divisor', 'EC', '240'::jsonb, date '2016-01-01', null, 'Práctica; MDT-2026-087, disposición general 2.ª (240 horas)', true),
    ('night_surcharge_pct', 'EC', '25'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 49', false),
    ('supplementary_pct', 'EC', '50'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 55 num. 1', false),
    ('late_night_supplementary_pct', 'EC', '100'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 55 num. 2', false),
    ('extraordinary_pct', 'EC', '100'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 55 num. 4 y art. 65 (feriado: PROBABLE)', false),
    ('max_supplementary_day', 'EC', '4'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 55', false),
    ('max_supplementary_week', 'EC', '12'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 55', false),
    ('daily_hours', 'EC', '8'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 47', false),
    ('weekly_hours', 'EC', '40'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 47', false),
    ('iess_personal_pct', 'EC', '9.45'::jsonb, date '2016-01-01', null, 'Tabla de tasas de aportación del IESS', false),
    ('iess_employer_pct', 'EC', '11.15'::jsonb, date '2016-01-01', null, 'Tabla de tasas de aportación del IESS', false),
    ('iece_pct', 'EC', '0.5'::jsonb, date '2016-01-01', null, 'IECE recaudado por el IESS (prensa; proyecto de ley SECAP 2026 sin aprobación)', true),
    ('secap_pct', 'EC', '0.5'::jsonb, date '2016-01-01', null, 'SECAP recaudado por el IESS (prensa; proyecto de ley SECAP 2026 sin aprobación)', true),
    ('reserve_fund_pct', 'EC', '8.33'::jsonb, date '2009-07-29', null, 'Código del Trabajo, arts. 196–201 (RO 644-S 2009); 8,33 % como 1/12 del IESS', true),
    ('reserve_fund_from_month', 'EC', '13'::jsonb, date '2009-07-29', null, 'Código del Trabajo, art. 196', false),
    ('d14_period_start_month', 'EC-sierra', '8'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 113; Acuerdo MDT-2023-140', false),
    ('d14_period_start_month', 'EC-amazonia', '8'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 113; Acuerdo MDT-2023-140', false),
    ('d14_period_start_month', 'EC-costa', '3'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 113; Acuerdo MDT-2023-140', false),
    ('d14_period_start_month', 'EC-insular', '3'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 113; Acuerdo MDT-2023-140', false),
    ('vacation_base_days', 'EC', '15'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 69', false),
    ('vacation_extra_after_years', 'EC', '5'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 69 (desde el sexto año)', false),
    ('vacation_extra_max_days', 'EC', '15'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 69', false),
    ('vacation_divisor', 'EC', '24'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 71', false),
    ('desahucio_pct', 'EC', '25'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 185', false),
    ('dismissal_min_salaries', 'EC', '3'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 188', false),
    ('dismissal_threshold_years', 'EC', '3'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 188', false),
    ('dismissal_max_salaries', 'EC', '25'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 188', false),
    ('profit_share_days_pct', 'EC', '10'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 97', false),
    ('profit_share_dependents_pct', 'EC', '5'::jsonb, date '2016-01-01', null, 'Código del Trabajo, art. 97', false),
    ('dignified_wage', 'EC', '506.99'::jsonb, date '2025-01-01', date '2025-12-31', 'Acuerdo MDT-2026-087 (salario digno 2025)', false),
    ('family_basket', 'EC', '821.80'::jsonb, date '2026-01-01', date '2026-12-31', 'INEC, canasta familiar básica de enero de 2026', false),
    ('ir_basic_fraction', 'EC', '12208'::jsonb, date '2026-01-01', date '2026-12-31', 'Resolución NAC-DGERCGC25-00000043 (fracción básica 2026)', false),
    ('ir_personal_expense_rebate_pct', 'EC', '18'::jsonb, date '2023-01-01', null, 'Ley Orgánica de Simplificación y Progresividad Tributaria; rebaja del 18 %', false),
    ('minor_max_daily_hours', 'EC', '6'::jsonb, date '2016-01-01', null, 'Código de la Niñez y Adolescencia, art. 84', false),
    ('minor_max_weekly_hours', 'EC', '30'::jsonb, date '2016-01-01', null, 'Código de la Niñez y Adolescencia, art. 84', false),
    ('ipceg_index', 'EC-insular', '1.803'::jsonb, date '2026-01-01', null, 'INEC, IPCEG (en revisión)', true),
    ('dep_cap_buildings_pct', 'EC', '5'::jsonb, date '2026-01-01', null, 'RLRTI, art. 28 (reforma de 2026)', false),
    ('dep_cap_machinery_pct', 'EC', '10'::jsonb, date '2026-01-01', null, 'RLRTI, art. 28 (reforma de 2026)', false),
    ('dep_cap_vehicles_pct', 'EC', '20'::jsonb, date '2026-01-01', null, 'RLRTI, art. 28 (reforma de 2026)', false),
    ('dep_cap_it_pct', 'EC', '33'::jsonb, date '2026-01-01', null, 'RLRTI, art. 28 (reforma de 2026)', false)
  ) as t(key, scope, value, applies_from, applies_to, basis, provisional) loop
    if not exists (select 1 from public.legal_parameter_versions v
                    where v.key = r.key and v.scope = r.scope and v.applies_from = r.applies_from) then
      insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis,
        status, provisional, justification, approved_at)
      values (r.key, r.scope, r.value, r.applies_from, r.applies_to, r.basis, 'approved', r.provisional,
        'Valor de arranque verificado en docs/25 §5 y docs/investigacion/gerencia (2026-10-09).', now());
    end if;
  end loop;

  -- Tabla del IR 2026: tramos indexados con el IPC desde la tabla 2025
  -- (12.081 × 1,0105). Provisional hasta leer la resolución completa.
  if not exists (select 1 from public.legal_parameter_versions where key = 'ir_table' and applies_from = date '2026-01-01') then
    insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis,
      status, provisional, justification, approved_at)
    values ('ir_table', 'EC', '[
      {"from": 0,      "to": 12208,  "base_tax": 0,     "rate": 0},
      {"from": 12208,  "to": 15549,  "base_tax": 0,     "rate": 5},
      {"from": 15549,  "to": 20188,  "base_tax": 167,   "rate": 10},
      {"from": 20188,  "to": 26700,  "base_tax": 631,   "rate": 12},
      {"from": 26700,  "to": 35136,  "base_tax": 1412,  "rate": 15},
      {"from": 35136,  "to": 46574,  "base_tax": 2678,  "rate": 20},
      {"from": 46574,  "to": 62005,  "base_tax": 4966,  "rate": 25},
      {"from": 62005,  "to": 82679,  "base_tax": 8824,  "rate": 30},
      {"from": 82679,  "to": 109953, "base_tax": 15026, "rate": 35},
      {"from": 109953, "to": null,   "base_tax": 24572, "rate": 37}
    ]'::jsonb, date '2026-01-01', date '2026-12-31',
      'Resolución NAC-DGERCGC25-00000043 (tramos indexados; verificar con el texto)', 'approved', true,
      'Tramos 2025 indexados con el IPC de noviembre (1,0105), redondeados al dólar. Provisional hasta confirmar con la resolución.', now());
  end if;
  if not exists (select 1 from public.legal_parameter_versions where key = 'ir_personal_expense_caps' and applies_from = date '2023-01-01') then
    insert into public.legal_parameter_versions (key, scope, value, applies_from, legal_basis, status, provisional,
      justification, approved_at)
    values ('ir_personal_expense_caps', 'EC', '[
      {"dependents": 0, "baskets": 7}, {"dependents": 1, "baskets": 9}, {"dependents": 2, "baskets": 11},
      {"dependents": 3, "baskets": 14}, {"dependents": 4, "baskets": 17}, {"dependents": 5, "baskets": 20},
      {"dependents": -1, "baskets": 100}
    ]'::jsonb, date '2023-01-01', 'Ley Orgánica de Simplificación y Progresividad Tributaria (topes en canastas; -1 = discapacidad o enfermedad catastrófica)',
      'approved', false, 'Valor de arranque verificado en docs/25 §5.4.', now());
  end if;
  -- Feriados nacionales 2026 por fecha observada (provisional: se confirma
  -- con el decreto de traslados de cada año).
  if not exists (select 1 from public.legal_parameter_versions where key = 'holidays' and applies_from = date '2026-01-01') then
    insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status,
      provisional, justification, approved_at)
    values ('holidays', 'EC', '["2026-01-01","2026-02-16","2026-02-17","2026-04-03","2026-05-01","2026-05-25",
      "2026-08-10","2026-10-09","2026-11-02","2026-11-03","2026-12-25"]'::jsonb,
      date '2026-01-01', date '2026-12-31', 'Ley Orgánica de Servicio Público, art. 25 y su régimen de traslados', 'approved', true,
      'Fechas observadas según la regla de traslados; confirmar con el decreto del año.', now());
  end if;
end $$;

-- Valores que agregó la revisión de G11 y G12 (2026-10-13): la jornada
-- nocturna, la lactancia, quién paga cada novedad, el recargo de los
-- contratos eventuales, las exoneraciones del IR y el tope de las multas.
-- Ningún valor legal queda escrito en el código (docs/25 §3, regla 3).
insert into public.legal_parameters (key, label, value_kind, unit, affects) values
  ('night_start_hour', 'Hora en que empieza la jornada nocturna', 'number', 'hora', '{horarios,nomina}'),
  ('night_end_hour', 'Hora en que termina la jornada nocturna', 'number', 'hora', '{horarios,nomina}'),
  ('lactation_daily_hours', 'Jornada diaria durante la lactancia', 'number', 'horas', '{horarios,nomina}'),
  ('maternity_employer_pct', 'Parte de la licencia de maternidad que paga el empleador', 'percent', '%', '{novedades,nomina}'),
  ('sick_employer_days', 'Días de enfermedad que paga el empleador', 'number', 'días', '{novedades,nomina}'),
  ('sick_employer_pct', 'Parte que paga el empleador de esos días de enfermedad', 'percent', '%', '{novedades,nomina}'),
  ('temporary_contract_surcharge_pct', 'Recargo de los contratos eventual y ocasional', 'percent', '%', '{nomina}'),
  ('ir_senior_age', 'Edad desde la que se exonera del IR por tercera edad', 'number', 'años', '{impuesto_renta}'),
  ('ir_senior_fractions', 'Fracciones básicas exoneradas por tercera edad', 'number', 'fracciones', '{impuesto_renta}'),
  ('ir_disability_max_fractions', 'Fracciones básicas exoneradas como máximo por discapacidad', 'number', 'fracciones', '{impuesto_renta}'),
  ('ir_disability_exemption_table', 'Parte de la exoneración por discapacidad según el porcentaje', 'table', '%', '{impuesto_renta}'),
  ('fine_cap_pct', 'Tope de las multas del reglamento interno', 'percent', '%', '{nomina}'),
  ('decimos_request_days', 'Días desde el ingreso para pedir por escrito los décimos acumulados', 'number', 'días', '{nomina,validaciones}')
on conflict (key) do nothing;

do $$
declare r record;
begin
  for r in select * from (values
    ('night_start_hour', '19'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 49 (19:00 a 06:00)', false),
    ('night_end_hour', '6'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 49 (19:00 a 06:00)', false),
    ('lactation_daily_hours', '6'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 155 (jornada de 6 horas durante 15 meses)', false),
    ('maternity_employer_pct', '25'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 153, y Ley de Seguridad Social (IESS 75 %, empleador 25 %)', true),
    ('sick_employer_days', '3'::jsonb, date '2016-01-01', 'Ley de Seguridad Social y reglamento del IESS (subsidio desde el cuarto día)', false),
    ('sick_employer_pct', '100'::jsonb, date '2016-01-01', 'Pronunciamiento de 2025 en revisión (50 % o 100 %, docs/25 §8)', true),
    ('temporary_contract_surcharge_pct', '35'::jsonb, date '2015-04-20', 'Código del Trabajo, art. 17 (Ley Orgánica para la Justicia Laboral, 2015)', true),
    ('ir_senior_age', '65'::jsonb, date '2016-01-01', 'Ley de Régimen Tributario Interno, art. 9 num. 12', false),
    ('ir_senior_fractions', '1'::jsonb, date '2016-01-01', 'Ley de Régimen Tributario Interno, art. 9 num. 12', false),
    ('ir_disability_max_fractions', '2'::jsonb, date '2016-01-01', 'Ley de Régimen Tributario Interno, art. 9 num. 12; Ley Orgánica de las Personas con Discapacidad', false),
    ('ir_disability_exemption_table', '[{"from_pct": 30, "share_pct": 60}, {"from_pct": 50, "share_pct": 70},
                                         {"from_pct": 75, "share_pct": 80}, {"from_pct": 85, "share_pct": 100}]'::jsonb,
     date '2016-01-01', 'Reglamento de la Ley Orgánica de Discapacidades de 2012, art. 21 (la ley de 2025 aún sin reglamento)', true),
    ('fine_cap_pct', '10'::jsonb, date '2016-01-01', 'Código del Trabajo, art. 44 lit. b (no retener más del 10 % por multas)', false),
    ('decimos_request_days', '15'::jsonb, date '2016-01-01', 'Acuerdo MDT-2023-140 (del 1 al 15 de enero, o en los 15 días desde el ingreso)', false)
  ) as t(key, value, applies_from, basis, provisional) loop
    if not exists (select 1 from public.legal_parameter_versions v where v.key = r.key and v.scope = 'EC') then
      insert into public.legal_parameter_versions (key, scope, value, applies_from, legal_basis, status, provisional,
        justification, approved_at)
      values (r.key, 'EC', r.value, r.applies_from, r.basis, 'approved', r.provisional,
        'Valor de arranque de la revisión de G11 y G12 (2026-10-13), con su estado según docs/25 §5.', now());
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 7) Segunda revisión de RRHH (2026-10-13): más valores legales fuera del
--    código, los feriados locales por cantón y dar permisos respetando su
--    alcance (D31).
-- ---------------------------------------------------------------------
insert into public.legal_parameters (key, label, value_kind, unit, affects) values
  ('efficient_daily_hours', 'Jornada diaria máxima con la jornada eficiente', 'number', 'horas', '{horarios,nomina}'),
  ('paternity_leave_days', 'Días de la licencia de paternidad', 'number', 'días', '{novedades}'),
  ('d13_period_start_month', 'Mes en que empieza el periodo del décimo tercero', 'number', 'mes', '{decimo_tercero,nomina,liquidacion}'),
  ('max_consecutive_work_days', 'Días seguidos de trabajo sin autorización del ministerio', 'number', 'días', '{horarios}'),
  ('adult_age', 'Mayoría de edad (las reglas de adolescentes van hasta ella)', 'number', 'años', '{horarios,nomina,validaciones}'),
  ('min_work_age', 'Edad mínima para trabajar', 'number', 'años', '{validaciones}'),
  ('local_holidays', 'Feriados locales (por cantón)', 'dates', '', '{horarios,nomina,calendario}'),
  ('disability_quota_min_workers', 'Trabajadores desde los que rige la cuota de personas con discapacidad', 'number', 'personas', '{validaciones}'),
  ('disability_quota_pct', 'Cuota de personas con discapacidad', 'percent', '%', '{validaciones}'),
  ('data_rights_response_days', 'Días para responder una solicitud sobre los datos personales', 'number', 'días', '{datos_personales}'),
  ('juvenile_contract_min_age', 'Edad mínima del contrato juvenil', 'number', 'años', '{validaciones}'),
  ('juvenile_contract_max_age', 'Edad máxima del contrato juvenil', 'number', 'años', '{validaciones}')
on conflict (key) do nothing;

do $$
declare r record;
begin
  for r in select * from (values
    ('efficient_daily_hours', '10'::jsonb, 'Acuerdo MDT-2026-059, arts. 9 y 10, y Código del Trabajo, art. 47.2', false),
    ('paternity_leave_days', '15'::jsonb, 'Código del Trabajo, art. 152 (reformado)', false),
    ('d13_period_start_month', '12'::jsonb, 'Código del Trabajo, art. 111 (de diciembre a noviembre)', false),
    ('max_consecutive_work_days', '5'::jsonb, 'Código del Trabajo, art. 52, y Acuerdo MDT-2026-059 (horarios especiales)', false),
    ('adult_age', '18'::jsonb, 'Código Civil, art. 21, y Código de la Niñez y Adolescencia, art. 4', false),
    ('min_work_age', '15'::jsonb, 'Código de la Niñez y Adolescencia, art. 82', false),
    ('disability_quota_min_workers', '25'::jsonb, 'Código del Trabajo, art. 42 num. 33', false),
    ('disability_quota_pct', '4'::jsonb, 'Código del Trabajo, art. 42 num. 33', false),
    ('data_rights_response_days', '15'::jsonb, 'Ley Orgánica de Protección de Datos Personales, arts. 13 y 14', false),
    ('juvenile_contract_min_age', '18'::jsonb, 'Contrato juvenil (de 18 a 29 años; docs/25 §5.4)', false),
    ('juvenile_contract_max_age', '29'::jsonb, 'Contrato juvenil (de 18 a 29 años; docs/25 §5.4)', false)
  ) as t(key, value, basis, provisional) loop
    if not exists (select 1 from public.legal_parameter_versions v where v.key = r.key and v.scope = 'EC') then
      insert into public.legal_parameter_versions (key, scope, value, applies_from, legal_basis, status, provisional,
        justification, approved_at)
      values (r.key, 'EC', r.value, date '2016-01-01', r.basis, 'approved', r.provisional,
        'Valor de arranque de la segunda revisión de RRHH (2026-10-13), con su estado según docs/25 §5.', now());
    end if;
  end loop;
  -- Feriado local de Quito: la fundación (6 de diciembre) cae en domingo en
  -- 2026 y por la regla de traslados pasa al lunes 7. Provisional hasta el
  -- decreto o la resolución del año. El ámbito es región-cantón.
  if not exists (select 1 from public.legal_parameter_versions
                  where key = 'local_holidays' and scope = 'EC-sierra-quito' and applies_from = date '2026-01-01') then
    insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status,
      provisional, justification, approved_at)
    values ('local_holidays', 'EC-sierra-quito', '["2026-12-07"]'::jsonb, date '2026-01-01', date '2026-12-31',
      'Fundación de Quito (6 de diciembre) con la regla de traslados de la Ley Orgánica de Servicio Público, art. 25',
      'approved', true, 'Fecha observada según la regla de traslados; confirmar con el decreto o la resolución del año.', now());
  end if;
end $$;

-- ¿Tiene la persona en sesión cada uno de estos permisos en todo el alcance
-- que va a dar? El alcance es una sucursal, una unidad (sus sucursales) o,
-- sin ninguna de las dos, todo el negocio. El dueño, siempre.
-- Las sucursales donde quien está en sesión tiene un permiso por sus roles
-- (sin los permisos temporales, que duran días): lo que puede dar a otros.
-- Las sucursales donde una cuenta tiene un permiso por sus roles
-- permanentes vigentes (sin los permisos temporales): la regla de D31 para
-- cualquier cuenta (los recordatorios de G14a la usan).
create or replace function public.role_permission_branches_for(p_user uuid, p_key text)
returns uuid[]
language sql stable security definer
set search_path = public, extensions
as $$
  select coalesce((
    select array_agg(distinct b.id)
      from public.branches b
     where b.tenant_id = public.current_tenant_id()
       and exists (
         select 1 from public.staff_roles sr
           join public.role_permissions rp on rp.role_id = sr.role_id
          where sr.user_id = p_user and sr.tenant_id = b.tenant_id
            and rp.permission_key = p_key
            and sr.starts_on <= (now() at time zone 'America/Guayaquil')::date
            and (sr.ends_on is null or sr.ends_on >= (now() at time zone 'America/Guayaquil')::date)
            and ((sr.branch_id is null and sr.org_unit_id is null)
                 or sr.branch_id = b.id
                 or (sr.org_unit_id is not null and exists (
                       select 1 from public.org_units bu, public.org_units su
                        where bu.id = b.org_unit_id and su.id = sr.org_unit_id
                          and bu.path <@ su.path))))), '{}');
$$;
revoke all on function public.role_permission_branches_for(uuid, text) from public, anon, authenticated;

create or replace function public.role_permission_branches(p_key text)
returns uuid[]
language sql stable security definer
set search_path = public, extensions
as $$
  select case
    when auth.uid() is null then '{}'::uuid[]
    when public.is_admin() then
      coalesce((select array_agg(id) from public.branches where tenant_id = public.current_tenant_id()), '{}')
    when not public.staff_permission_ok() then '{}'::uuid[]
    else public.role_permission_branches_for(auth.uid(), p_key)
  end;
$$;
revoke all on function public.role_permission_branches(text) from public, anon, authenticated;

-- Un nivel del árbol sin sucursales todavía se trata como todo el negocio:
-- las que se abran ahí después quedarían cubiertas sin que nadie lo vea.
create or replace function public.holds_permissions_in_scope(p_keys text[], p_branch uuid, p_unit uuid)
returns boolean
language sql stable security definer
set search_path = public, extensions
as $$
  select public.is_admin() or coalesce((
    select bool_and(cardinality(public.role_permission_branches(k)) > 0
                    and not exists (
                      select 1 from public.branches b
                       where b.tenant_id = public.current_tenant_id()
                         and (p_branch is null or b.id = p_branch)
                         and (p_unit is null or p_branch is not null
                              or not exists (select 1 from public.branches b2, public.org_units bu, public.org_units su
                                              where b2.tenant_id = public.current_tenant_id()
                                                and bu.id = b2.org_unit_id and su.id = p_unit and bu.path <@ su.path)
                              or exists (select 1 from public.org_units bu, public.org_units su
                                          where bu.id = b.org_unit_id and su.id = p_unit and bu.path <@ su.path))
                         and not (b.id = any (public.role_permission_branches(k)))))
      from unnest(p_keys) as k), true);
$$;
revoke all on function public.holds_permissions_in_scope(text[], uuid, uuid) from public, anon, authenticated;

-- Para crear o cambiar un rol: los permisos del rol, para todo el negocio
-- (cambiar un rol cambia lo que pueden todos los que ya lo tienen).
create or replace function public.holds_all_permissions(p_keys text[])
returns boolean
language sql stable security definer
set search_path = public
as $$
  select public.holds_permissions_in_scope(p_keys, null, null);
$$;
revoke all on function public.holds_all_permissions(text[]) from public, anon, authenticated;

-- Dar roles y crear cuentas respeta el alcance de quien da (D31): el código
-- es el de G03 y G04 con esa revisión.
create or replace function public.save_role(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id   uuid := public.try_uuid(p->>'id');
  v_name text := btrim(coalesce(p->>'name', ''));
  v_keys text[];
  v_sys  text;
begin
  -- Cambiar un rol cambia lo que pueden todos los que ya lo tienen: hace
  -- falta administrar el personal de todo el negocio (D31).
  if not public.has_tenant_permission('staff.manage') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Los roles los cambia quien administra el personal de todo el negocio.');
  end if;
  if jsonb_typeof(p->'permissions') is distinct from 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige los permisos del rol.');
  end if;
  select coalesce(array_agg(distinct x), '{}') into v_keys
    from jsonb_array_elements_text(p->'permissions') as x;
  if char_length(v_name) not between 1 and 60
     or exists (select 1 from unnest(v_keys) k where k not in (select key from public.permissions)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El rol necesita un nombre (hasta 60 caracteres) y permisos que existan.');
  end if;
  if not public.holds_all_permissions(v_keys) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No puedes dar permisos que tú no tienes.');
  end if;
  if exists (select 1 from public.roles where tenant_id = public.current_tenant_id()
               and lower(btrim(name)) = lower(v_name) and id is distinct from v_id) then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Ya hay un rol con ese nombre.');
  end if;
  if v_id is null then
    insert into public.roles (name) values (v_name) returning id into v_id;
  else
    select system_key into v_sys from public.roles where id = v_id and tenant_id = public.current_tenant_id();
    if not found then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese rol no existe.');
    end if;
    if v_sys is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Los roles del sistema no se editan: crea uno propio.');
    end if;
    update public.roles set name = v_name where id = v_id;
    delete from public.role_permissions where role_id = v_id;
  end if;
  insert into public.role_permissions (role_id, permission_key)
  select v_id, k from unnest(v_keys) as k;
  perform public.log_audit('staff.role_saved', 'role', v_id::text,
    jsonb_build_object('permissions', cardinality(v_keys)));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_role(jsonb) from public, anon;
grant execute on function public.save_role(jsonb) to authenticated;

create or replace function public.assign_staff_role(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_user   uuid := public.try_uuid(p->>'user_id');
  v_email  text := lower(btrim(coalesce(p->>'email', '')));
  v_role   uuid := public.try_uuid(p->>'role_id');
  v_branch uuid := public.try_uuid(p->>'branch_id');
  v_unit   uuid := public.try_uuid(p->>'org_unit_id');
  v_from   date := coalesce(public.try_date(p->>'starts_on'), (now() at time zone 'America/Guayaquil')::date);
  v_to     date := public.try_date(p->>'ends_on');
  v_target public.profile_role;
  v_keys   text[];
  v_id     uuid;
begin
  if not public.has_permission('staff.manage') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para asignar roles.');
  end if;
  -- La persona se elige por su id o por el correo de su cuenta.
  if v_user is null and v_email <> '' then
    select id into v_user from public.profiles where lower(email) = v_email;
  end if;
  if v_user is null or v_role is null or (v_branch is not null and v_unit is not null)
     or (v_to is not null and v_to < v_from)
     or not exists (select 1 from public.roles where id = v_role and tenant_id = public.current_tenant_id())
     or (v_branch is not null and not exists (select 1 from public.branches
                                               where id = v_branch and tenant_id = public.current_tenant_id()))
     or (v_unit is not null and not exists (select 1 from public.org_units
                                             where id = v_unit and tenant_id = public.current_tenant_id())) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa la persona, el rol, el alcance y las fechas.');
  end if;
  if v_user = auth.uid() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Nadie se asigna roles a sí mismo.');
  end if;
  select role into v_target from public.profiles where id = v_user;
  if v_target is null or v_target = 'admin' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Esa cuenta no existe o es la del dueño.');
  end if;
  select coalesce(array_agg(permission_key), '{}') into v_keys
    from public.role_permissions where role_id = v_role;
  -- Nadie da más de lo que tiene, ni en un alcance mayor que el suyo (D31).
  if not public.holds_permissions_in_scope(v_keys || array['staff.manage'], v_branch, v_unit) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No puedes asignar un rol con permisos que tú no tienes en ese alcance.');
  end if;
  -- Solo el dueño convierte una cuenta de cliente en cuenta del personal.
  if v_target = 'cliente' then
    if not public.is_admin() then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'Solo el dueño convierte una cuenta en cuenta del personal.');
    end if;
    update public.profiles set role = 'personal' where id = v_user;
  end if;
  insert into public.staff_roles (user_id, role_id, branch_id, org_unit_id, starts_on, ends_on, created_by)
  values (v_user, v_role, v_branch, v_unit, v_from, v_to, auth.uid())
  returning id into v_id;
  perform public.log_audit('staff.role_assigned', 'staff_role', v_id::text,
    jsonb_build_object('user', v_user, 'role', v_role));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.assign_staff_role(jsonb) from public, anon;
grant execute on function public.assign_staff_role(jsonb) to authenticated;

create or replace function public.staff_account_authorize(p_action text, p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_uid    uuid := auth.uid();
  v_member public.staff_members%rowtype;
  v_id     uuid := public.try_uuid(p->>'member_id');
  v_name   text := btrim(coalesce(p->>'full_name', ''));
  v_email  text := lower(btrim(coalesce(p->>'email', '')));
  v_cedula text := nullif(btrim(coalesce(p->>'cedula', '')), '');
  v_phone  text := nullif(btrim(coalesce(p->>'phone', '')), '');
  v_role   uuid := public.try_uuid(p->>'role_id');
  v_branch uuid := public.try_uuid(p->>'branch_id');
  v_unit   uuid := public.try_uuid(p->>'org_unit_id');
  v_keys   text[];
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    p := '{}'::jsonb;
  end if;

  -- Primer ingreso: la propia persona cambia su contraseña temporal.
  if p_action = 'first_password' then
    select * into v_member from public.staff_members
     where user_id = v_uid and status = 'active' and must_change_password;
    if not found then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Tu cuenta no tiene una contraseña temporal pendiente.');
    end if;
    return jsonb_build_object('ok', true, 'member_id', v_member.id, 'user_id', v_uid, 'actor', v_uid);
  end if;

  if p_action = 'create' then
    if not public.has_permission('staff.manage') then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'No tienes permiso para crear cuentas del personal.');
    end if;
    if char_length(v_name) not between 2 and 120
       or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' or char_length(v_email) > 254
       or v_cedula is null or not public.is_valid_cedula(v_cedula)
       or (v_phone is not null and v_phone !~ '^[0-9+ ]{7,20}$')
       or v_role is null
       or (v_branch is not null and v_unit is not null)
       or not exists (select 1 from public.roles where id = v_role and tenant_id = public.current_tenant_id())
       or (v_branch is not null and not exists (select 1 from public.branches
                                                 where id = v_branch and tenant_id = public.current_tenant_id()))
       or (v_unit is not null and not exists (select 1 from public.org_units
                                               where id = v_unit and tenant_id = public.current_tenant_id())) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Revisa el nombre, la cédula, el correo, el teléfono, el rol y la sucursal.');
    end if;
    if exists (select 1 from public.profiles where lower(email) = v_email)
       or exists (select 1 from public.staff_members
                   where tenant_id = public.current_tenant_id() and lower(email) = v_email) then
      return jsonb_build_object('ok', false, 'error', 'duplicate',
        'message', 'Ese correo ya tiene una cuenta. Si es del personal, asígnale el rol en Gerencia → Roles.');
    end if;
    if exists (select 1 from public.staff_members
                where tenant_id = public.current_tenant_id() and cedula = v_cedula) then
      return jsonb_build_object('ok', false, 'error', 'duplicate',
        'message', 'Esa cédula ya tiene una cuenta del personal.');
    end if;
    select coalesce(array_agg(permission_key), '{}') into v_keys
      from public.role_permissions where role_id = v_role;
    -- Nadie da más de lo que tiene, ni en un alcance mayor que el suyo (D31).
    if not public.holds_permissions_in_scope(v_keys || array['staff.manage'], v_branch, v_unit) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'No puedes dar un rol con permisos que tú no tienes en ese alcance.');
    end if;
    insert into public.staff_members (full_name, cedula, email, phone, status, pending_assignment, created_by)
    values (v_name, v_cedula, v_email, v_phone, 'pending',
            jsonb_build_object('role_id', v_role, 'branch_id', v_branch, 'org_unit_id', v_unit),
            v_uid)
    returning * into v_member;
    return jsonb_build_object('ok', true, 'member_id', v_member.id, 'email', v_email,
      'full_name', v_name, 'actor', v_uid);
  end if;

  if p_action not in ('reset_password', 'suspend', 'reactivate', 'terminate') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Acción no válida.');
  end if;
  select * into v_member from public.staff_members
   where id = v_id and tenant_id = public.current_tenant_id();
  if not found or v_member.user_id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta del personal no existe.');
  end if;
  if v_member.user_id = v_uid then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Nadie cambia su propia cuenta desde aquí.');
  end if;

  if p_action = 'reset_password' then
    if not public.staff_can_reset(v_member.user_id) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'No tienes permiso para restablecer la contraseña de esa persona.');
    end if;
    if v_member.status <> 'active' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Solo se restablece la contraseña de una cuenta activa.');
    end if;
    return jsonb_build_object('ok', true, 'member_id', v_member.id, 'user_id', v_member.user_id, 'actor', v_uid);
  end if;

  -- Suspender, reactivar o dar de baja: staff.manage en todo el alcance de
  -- esa persona (una sucursal no toca a quien es de todo el negocio, D31).
  if not public.covers_staff_member(v_member.user_id, array['staff.manage'], false) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para suspender ni dar de baja esa cuenta (su alcance es mayor que el tuyo).');
  end if;
  -- La base corta el acceso aquí mismo (staff_permission_ok); Auth bloquea
  -- después el ingreso.
  if p_action = 'suspend' then
    if v_member.status <> 'active' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se suspende una cuenta activa.');
    end if;
    update public.staff_members set status = 'suspended', updated_at = now() where id = v_member.id;
    perform public.log_audit('staff.account_suspended', 'staff_member', v_member.id::text, '{}'::jsonb);
  elsif p_action = 'reactivate' then
    if v_member.status <> 'suspended' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se reactiva una cuenta suspendida.');
    end if;
    update public.staff_members set status = 'active', updated_at = now() where id = v_member.id;
    perform public.log_audit('staff.account_reactivated', 'staff_member', v_member.id::text, '{}'::jsonb);
  else
    if v_member.status = 'terminated' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa cuenta ya está dada de baja.');
    end if;
    update public.staff_members
       set status = 'terminated', terminated_on = v_today, terminated_by = v_uid, updated_at = now()
     where id = v_member.id;
    -- Sus roles terminan hoy; los permisos temporales, ahora.
    update public.staff_roles set ends_on = least(coalesce(ends_on, v_today), v_today)
     where user_id = v_member.user_id and starts_on <= v_today;
    delete from public.staff_roles where user_id = v_member.user_id and starts_on > v_today;
    update public.temporary_grants set ends_at = greatest(starts_at + interval '1 second', now())
     where user_id = v_member.user_id and ends_at > now();
    perform public.log_audit('staff.account_terminated', 'staff_member', v_member.id::text, '{}'::jsonb);
  end if;
  return jsonb_build_object('ok', true, 'member_id', v_member.id, 'user_id', v_member.user_id, 'actor', v_uid);
end $$;
revoke all on function public.staff_account_authorize(text, jsonb) from public, anon;
grant execute on function public.staff_account_authorize(text, jsonb) to authenticated;

-- ¿Quien está en sesión cubre a otra persona? En cada alcance de sus roles
-- tiene los permisos que pide la acción y, si p_with_roles, también todos
-- los de esa persona (restablecer su contraseña es tomar su cuenta), y sus
-- permisos temporales en esa sucursal (D31). Nunca el dueño.
create or replace function public.covers_staff_member(p_user uuid, p_extra text[], p_with_roles boolean)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select p_user is not null and p_user <> auth.uid()
     and not exists (select 1 from public.profiles where id = p_user and role = 'admin')
     and (public.is_admin() or (
       coalesce((select bool_and(public.has_permission(k)) from unnest(p_extra) k), true)
       and coalesce((
         select bool_and(public.holds_permissions_in_scope(
                  p_extra || case when p_with_roles
                                  then coalesce((select array_agg(rp.permission_key) from public.role_permissions rp
                                                  where rp.role_id = sr.role_id), '{}'::text[])
                                  else '{}'::text[] end,
                  sr.branch_id, sr.org_unit_id))
           from public.staff_roles sr
          where sr.user_id = p_user and sr.tenant_id = public.current_tenant_id()
            and (sr.ends_on is null or sr.ends_on >= (now() at time zone 'America/Guayaquil')::date)), true)
       and (not p_with_roles or coalesce((
         select bool_and(public.holds_permissions_in_scope(array[tg.permission_key], tg.branch_id, null))
           from public.temporary_grants tg
          where tg.user_id = p_user and tg.tenant_id = public.current_tenant_id() and tg.ends_at > now()), true))));
$$;
revoke all on function public.covers_staff_member(uuid, text[], boolean) from public, anon, authenticated;

-- Restablecer la contraseña (G04 con D31): RRHH y el dueño, a quien no tiene
-- más que ellos en su alcance; contabilidad, a los encargados de caja de su
-- alcance.
create or replace function public.staff_can_reset(p_user uuid)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select p_user is not null
     and p_user <> auth.uid()
     and public.has_permission('staff.reset_password')
     and not exists (select 1 from public.profiles where id = p_user and role = 'admin')
     and ((public.has_permission('staff.manage')
           and public.covers_staff_member(p_user, array['staff.manage', 'staff.reset_password'], true))
          or (exists (select 1 from public.staff_roles sr where sr.user_id = p_user)
              and not exists (select 1 from public.staff_roles sr
                                join public.roles r on r.id = sr.role_id
                               where sr.user_id = p_user
                                 and r.system_key is distinct from 'cashier')
              and public.covers_staff_member(p_user, array['staff.reset_password'], false)));
$$;
revoke all on function public.staff_can_reset(uuid) from public, anon, authenticated;

-- Quitar una asignación: staff.manage en todo su alcance (G03 con D31).
create or replace function public.revoke_staff_role(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_sr   public.staff_roles%rowtype;
begin
  if not public.has_permission('staff.manage') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para quitar roles.');
  end if;
  select * into v_sr from public.staff_roles
   where id = p_id and tenant_id = public.current_tenant_id() and user_id <> auth.uid() for update;
  if v_sr.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Esa asignación no existe (o es tuya).');
  end if;
  if not public.holds_permissions_in_scope(array['staff.manage'], v_sr.branch_id, v_sr.org_unit_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Esa asignación es de un alcance mayor que el tuyo.');
  end if;
  delete from public.staff_roles where id = v_sr.id;
  perform public.log_audit('staff.role_revoked', 'staff_role', p_id::text, jsonb_build_object('user', v_sr.user_id));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.revoke_staff_role(uuid) from public, anon;
grant execute on function public.revoke_staff_role(uuid) to authenticated;

-- Borrar un rol lo hace quien administra el personal de todo el negocio,
-- como crearlo o cambiarlo (D31).
create or replace function public.delete_role(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_sys text;
begin
  if not public.has_tenant_permission('staff.manage') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Los roles los cambia quien administra el personal de todo el negocio.');
  end if;
  select system_key into v_sys from public.roles where id = p_id and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese rol no existe.');
  end if;
  if v_sys is not null or exists (select 1 from public.staff_roles where role_id = p_id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese rol es del sistema o alguien lo tiene asignado.');
  end if;
  delete from public.roles where id = p_id;
  perform public.log_audit('staff.role_deleted', 'role', p_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.delete_role(uuid) from public, anon;
grant execute on function public.delete_role(uuid) to authenticated;

-- Los permisos temporales de caja se dan en una sucursal (G03, con D31).
create or replace function public.grant_temporary_permission(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_user   uuid := public.try_uuid(p->>'user_id');
  v_branch uuid := public.try_uuid(p->>'branch_id');
  v_key    text := p->>'permission_key';
  v_from   timestamptz := public.try_timestamptz(p->>'starts_at');
  v_to     timestamptz := public.try_timestamptz(p->>'ends_at');
  v_reason text := btrim(coalesce(p->>'reason', ''));
  v_id     uuid;
begin
  if v_branch is null or not public.has_permission('cash.grant_temporary', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para dar permisos temporales en esa sucursal.');
  end if;
  if v_user is null or v_key is null
     or v_key not in ('orders.create', 'payments.confirm', 'orders.update_status', 'cash.operate')
     or v_from is null or v_to is null or v_to <= v_from or v_to - v_from > interval '31 days'
     or char_length(v_reason) not between 3 and 300
     or not exists (select 1 from public.profiles where id = v_user and role = 'personal') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa la persona del personal, el permiso, las fechas (hasta 31 días) y el motivo.');
  end if;
  if v_user = auth.uid() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Nadie se da permisos a sí mismo.');
  end if;
  -- El permiso temporal es de una sucursal: basta tenerlo en ella (D31).
  if not public.holds_permissions_in_scope(array[v_key], v_branch, null) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No puedes dar un permiso que tú no tienes en esa sucursal.');
  end if;
  insert into public.temporary_grants (user_id, permission_key, branch_id, starts_at, ends_at, reason, granted_by)
  values (v_user, v_key, v_branch, v_from, v_to, v_reason, auth.uid())
  returning id into v_id;
  perform public.log_audit('staff.temporary_granted', 'temporary_grant', v_id::text,
    jsonb_build_object('user', v_user, 'permission', v_key));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.grant_temporary_permission(jsonb) from public, anon;
grant execute on function public.grant_temporary_permission(jsonb) to authenticated;
