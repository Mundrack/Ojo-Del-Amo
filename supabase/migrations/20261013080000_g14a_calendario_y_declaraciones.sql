-- =====================================================================
-- G14a · Calendario de obligaciones, lista de «hecho», resumen del 103 y
-- cuadre de la planilla del IESS (R27 y R39; docs/21 G14, docs/25 §5.5).
--
-- Ninguna entidad (SRI, IESS, Ministerio de Trabajo) tiene una API pública
-- para esto: el sistema calcula las fechas, prepara los resúmenes, guarda la
-- evidencia y recuerda; presentar, firmar y pagar lo hacen las personas.
--   · compliance_kinds: el catálogo de obligaciones del empleador (SRI,
--     IESS, MDT y las propias), con su base legal y si piden comprobante;
--   · compliance_obligations: cada obligación de cada RUC con su fecha. Las
--     reglas de las fechas son parámetros legales (G07): el día por el
--     noveno dígito del RUC, los especiales, Galápagos, el RIMPE semestral,
--     las ventanas del ministerio por región y el traslado por feriados.
--     Las de un evento (ingreso, salida, cambio de sueldo) nacen solas con
--     el evento;
--   · «hecho» con fecha, referencia, nota y comprobante; «no aplica» y
--     «reabrir», siempre con motivo. Marcar el aviso de entrada o el
--     registro en el SUT llena la fecha de la ficha, y al revés;
--   · compliance_filings: el resumen del 103 (retenciones de relación de
--     dependencia) y el cuadre de la planilla del IESS, con cuatro ojos:
--     borrador → revisado (RRHH) → aprobado (contabilidad; quien revisó no
--     aprueba) → presentado (número y comprobante) → cerrado. Presentado ya
--     no cambia: una corrección es otra versión;
--   · compliance_receipts: los comprobantes en un bucket privado sin
--     policies (el mismo camino de G10: Edge Function `compliance-files`);
--   · recordatorios por correo a 7, 3 y 1 días, una sola vez cada uno, sin
--     datos personales (Edge Function `compliance-reminders`).
-- Nada se genera antes de la fecha de inicio que fija el negocio: el
-- sistema no inventa historia (D36).
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Parámetros legales nuevos (G07): las reglas de las fechas
-- ---------------------------------------------------------------------
insert into public.legal_parameters (key, label, value_kind, unit, affects) values
  ('sri_withholding_due_days', 'Día de las retenciones (103) según el noveno dígito del RUC', 'json', '', '{calendario}'),
  ('sri_special_taxpayer_due_day', 'Día de vencimiento de los contribuyentes especiales', 'number', 'día', '{calendario}'),
  ('sri_galapagos_due_day', 'Día de vencimiento de los domiciliados en Galápagos', 'number', 'día', '{calendario}'),
  ('sri_rdep_due_dates', 'Fecha del anexo RDEP según el noveno dígito (mes-día del año siguiente)', 'json', '', '{calendario}'),
  ('sri_107_deadline', 'Fecha límite para entregar el formulario 107 (mes-día)', 'json', '', '{calendario}'),
  ('sri_gp_deadline', 'Fecha límite de la proyección de gastos personales (mes-día)', 'json', '', '{calendario}'),
  ('sri_due_date_shift', 'Traslado del SRI cuando el vencimiento cae en descanso o feriado', 'json', '', '{calendario}'),
  ('iess_payment_day', 'Día del mes siguiente hasta el que se paga la planilla del IESS', 'number', 'día', '{calendario}'),
  ('iess_due_date_shift', 'Traslado del IESS cuando el día de pago cae en descanso o feriado', 'json', '', '{calendario}'),
  ('iess_entry_notice_days', 'Días para el aviso de entrada al IESS', 'number', 'días', '{calendario}'),
  ('iess_novelty_business_days', 'Días hábiles para avisar al IESS una salida o un cambio de sueldo', 'number', 'días hábiles', '{calendario}'),
  ('mdt_worker_registration_months', 'Meses para registrar al trabajador en el SUT', 'number', 'meses', '{calendario}'),
  ('mdt_d13_registration_windows', 'Ventanas de registro del décimo tercero (mes-día del año siguiente al periodo)', 'json', '', '{calendario,decimo_tercero}'),
  ('mdt_d14_registration_windows', 'Ventanas de registro del décimo cuarto (mes-día del año del pago)', 'json', '', '{calendario,decimo_cuarto}'),
  ('mdt_profit_sharing_registration_windows', 'Ventanas de registro de las utilidades (mes-día del año siguiente al ejercicio)', 'json', '', '{calendario,utilidades}'),
  ('decimos_request_deadline', 'Fecha límite para pedir por escrito los décimos acumulados o mensuales (mes-día)', 'json', '', '{calendario,nomina}'),
  ('liquidation_payment_days', 'Días desde la salida para pagar la liquidación o, si no se ubica a la persona, consignarla en línea', 'number', 'días', '{calendario,liquidacion}')
on conflict (key) do nothing;

do $$
declare r record;
begin
  for r in select * from (values
    ('sri_withholding_due_days', 'EC',
     '{"1":10,"2":12,"3":14,"4":16,"5":18,"6":20,"7":22,"8":24,"9":26,"0":28}'::jsonb,
     'Calendario tributario SRI 2026 («desde el día 10» según el noveno dígito); el día de cada dígito: RLRTI art. 102 (PROBABLE)', true),
    ('sri_special_taxpayer_due_day', 'EC', '11'::jsonb, 'Calendario tributario SRI 2026 (contribuyentes especiales hasta el día 11)', false),
    ('sri_galapagos_due_day', 'EC', '28'::jsonb, 'Calendario tributario SRI 2026 (domiciliados en Galápagos hasta el día 28)', false),
    ('sri_rdep_due_dates', 'EC',
     '{"1":"01-21","2":"01-23","3":"01-25","4":"01-27","5":"01-29","6":"01-31","7":"02-01","8":"02-03","9":"02-05","0":"02-07"}'::jsonb,
     'Res. NAC-DGERCGC24-00000002, reformada por la NAC-DGERCGC24-00000037; Calendario tributario SRI 2026', false),
    ('sri_107_deadline', 'EC', '"01-31"'::jsonb, 'RLRTI art. 96 (el formulario 107 se entrega durante enero)', false),
    ('sri_gp_deadline', 'EC', '"02-28"'::jsonb, 'Res. NAC-DGERCGC23-00000020; Calendario tributario SRI 2026', false),
    ('sri_due_date_shift', 'EC', '"same_month_or_back"'::jsonb,
     'Calendario tributario SRI 2026, notas: al siguiente día hábil si sigue en el mismo mes; si no, al último día hábil del mes', false),
    ('iess_payment_day', 'EC', '15'::jsonb, 'Ley de Seguridad Social, art. 73 (dentro de los 15 días del mes siguiente)', false),
    ('iess_due_date_shift', 'EC', '"next_business_day"'::jsonb,
     'Res. C.D. 517 del IESS (vigencia frente a la C.D. 625: PROBABLE)', true),
    ('iess_entry_notice_days', 'EC', '15'::jsonb, 'Ley de Seguridad Social, art. 73 (aviso de entrada en los primeros 15 días)', false),
    ('iess_novelty_business_days', 'EC', '3'::jsonb, 'Ley de Seguridad Social, art. 73 (novedades en 3 días término)', false),
    ('mdt_worker_registration_months', 'EC', '1'::jsonb, 'Acuerdo MDT-2023-140, art. 6 (reforma MDT-2025-053)', false),
    ('mdt_d13_registration_windows', 'EC', '{"1-5":["01-05","02-05"],"6-0":["02-06","03-06"]}'::jsonb,
     'Acuerdo MDT-2023-140, art. 11', false),
    ('mdt_d14_registration_windows', 'EC-sierra', '{"1-5":["08-20","09-20"],"6-0":["09-21","10-21"]}'::jsonb,
     'Acuerdo MDT-2023-140, art. 11 (Sierra y Amazonía)', false),
    ('mdt_d14_registration_windows', 'EC-amazonia', '{"1-5":["08-20","09-20"],"6-0":["09-21","10-21"]}'::jsonb,
     'Acuerdo MDT-2023-140, art. 11 (Sierra y Amazonía)', false),
    ('mdt_d14_registration_windows', 'EC-costa', '{"1-5":["03-20","04-20"],"6-0":["04-21","05-21"]}'::jsonb,
     'Acuerdo MDT-2023-140, art. 11 (Costa y Galápagos)', false),
    ('mdt_d14_registration_windows', 'EC-insular', '{"1-5":["03-20","04-20"],"6-0":["04-21","05-21"]}'::jsonb,
     'Acuerdo MDT-2023-140, art. 11 (Costa y Galápagos)', false),
    ('mdt_profit_sharing_registration_windows', 'EC', '{"1-5":["04-20","05-20"],"6-0":["05-21","06-21"]}'::jsonb,
     'Acuerdo MDT-2023-140, art. 18', false),
    ('decimos_request_deadline', 'EC', '"01-15"'::jsonb, 'Acuerdo MDT-2023-140, art. 9', false),
    -- 15 días para pagar directo y 15 más para consignar en línea; si son
    -- días término (hábiles) o plazo, PROBABLE (pregunta 43 de docs/25 §8).
    ('liquidation_payment_days', 'EC', '30'::jsonb,
     'Acuerdo MDT-2023-140, art. 20, sustituido por el MDT-2025-053 (15 días para pagar directo y 15 más para consignar)', true)
  ) as t(key, scope, value, basis, provisional) loop
    if not exists (select 1 from public.legal_parameter_versions v where v.key = r.key and v.scope = r.scope) then
      insert into public.legal_parameter_versions (key, scope, value, applies_from, legal_basis, status, provisional,
        justification, approved_at)
      values (r.key, r.scope, r.value, date '2016-01-01', r.basis, 'approved', r.provisional,
        'Valor de arranque de G14 (2026-10-13), verificado en docs/investigacion/gerencia/nomina-declaraciones.md.', now());
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 2) El domicilio tributario de cada RUC (feriados locales y Galápagos)
-- ---------------------------------------------------------------------
alter table public.legal_entities add column if not exists domicile_region text not null default 'sierra'
  check (domicile_region in ('sierra', 'amazonia', 'costa', 'insular'));
alter table public.legal_entities add column if not exists domicile_canton text
  check (domicile_canton is null or domicile_canton ~ '^[a-z_]{2,40}$');
comment on column public.legal_entities.domicile_region is
  'Región del domicilio tributario (G14): insular = Galápagos (vence el día 28); con el cantón, los feriados locales que mueven los plazos del SRI.';

-- El régimen (general o RIMPE) y «lleva contabilidad» rigen por ejercicio
-- fiscal: cambiarlos no rehace los periodos de años anteriores (revisión de
-- G14a, fechas-1 y decl-1). Cada cambio guarda los valores que rigieron
-- hasta el 31 de diciembre del año antes del ejercicio desde el que rige
-- (critic-2); el calendario, el 103 y las utilidades leen el que regía en
-- cada periodo (legal_entity_tax_profile). El dueño la corrige con
-- save_entity_tax_history.
create table if not exists public.legal_entity_tax_history (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null default public.current_tenant_id()
                  references public.tenants(id) on delete cascade,
  legal_entity_id uuid not null references public.legal_entities(id) on delete cascade,
  valid_until     date not null,
  regime          text,
  keeps_books     boolean,
  recorded_at     timestamptz not null default now(),
  recorded_by     uuid,
  unique (legal_entity_id, valid_until)
);
alter table public.legal_entity_tax_history enable row level security;
revoke all on public.legal_entity_tax_history from anon, authenticated;

-- ¿Es la primera configuración tributaria del RUC? Sin régimen elegido y sin
-- nada de lo que depende del régimen o de la contabilidad (el 103 y las
-- utilidades) hecho ni presentado con el valor de antes (critic-2):
-- cambiarlo vale para todos los ejercicios y no deja historia.
create or replace function public.legal_entity_tax_first_config(p_entity uuid, p_regime text)
returns boolean
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_kinds constant text[] := array['sri_withholding', 'profit_sharing_payment', 'mdt_profit_sharing_registration'];
begin
  return p_regime is null
     and not exists (select 1 from public.compliance_obligations o
                      where o.legal_entity_id = p_entity and o.status = 'done' and o.kind = any (c_kinds))
     and not exists (select 1 from public.compliance_filings f
                      where f.legal_entity_id = p_entity and f.status <> 'draft' and f.kind = any (c_kinds))
     -- Las utilidades aprobadas o pagadas en G13 usaron «lleva contabilidad» (hist-6).
     and not exists (select 1 from public.profit_sharing_runs r
                      where r.legal_entity_id = p_entity and r.status in ('approved', 'paid'));
end $$;
revoke all on function public.legal_entity_tax_first_config(uuid, text) from public, anon, authenticated;

-- Lo anterior rige hasta el 31 de diciembre del año antes del ejercicio que
-- dice save_legal_entity (app.tax_since_year; sin él, el de hoy). «always»
-- (una corrección: siempre fue así) y la primera configuración no dejan
-- historia.
create or replace function public.legal_entity_tax_history_trigger()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_since text := nullif(current_setting('app.tax_since_year', true), '');
begin
  if new.regime is not distinct from old.regime and new.keeps_books is not distinct from old.keeps_books then
    return null;
  end if;
  if v_since = 'always' or (v_since is null and public.legal_entity_tax_first_config(old.id, old.regime)) then
    return null;
  end if;
  insert into public.legal_entity_tax_history (tenant_id, legal_entity_id, valid_until, regime, keeps_books, recorded_by)
  values (old.tenant_id, old.id,
          make_date(coalesce(public.try_int(v_since), extract(year from (now() at time zone 'America/Guayaquil'))::int) - 1,
                    12, 31),
          old.regime, old.keeps_books, auth.uid())
  on conflict (legal_entity_id, valid_until) do nothing;
  return null;
end $$;
revoke all on function public.legal_entity_tax_history_trigger() from public, anon, authenticated;
drop trigger if exists trg_legal_entity_tax_history on public.legal_entities;
create trigger trg_legal_entity_tax_history
  after update of regime, keeps_books on public.legal_entities
  for each row execute function public.legal_entity_tax_history_trigger();

-- El régimen y «lleva contabilidad» que regían en una fecha.
create or replace function public.legal_entity_tax_profile(p_entity uuid, p_on date)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select coalesce(
    (select jsonb_build_object('regime', coalesce(h.regime, 'general'), 'keeps_books', coalesce(h.keeps_books, false))
       from public.legal_entity_tax_history h
      where h.legal_entity_id = p_entity and h.valid_until >= p_on
      order by h.valid_until limit 1),
    (select jsonb_build_object('regime', coalesce(le.regime, 'general'), 'keeps_books', coalesce(le.keeps_books, false))
       from public.legal_entities le where le.id = p_entity));
$$;
revoke all on function public.legal_entity_tax_profile(uuid, date) from public, anon, authenticated;

-- ¿El RUC llevaba contabilidad en ese ejercicio? (G13 la define con la ficha
-- del RUC; aquí, con la historia: las utilidades del calendario y de G13
-- miran el mismo ejercicio.)
create or replace function public.entity_keeps_books(p_entity uuid, p_year int)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select (public.legal_entity_tax_profile(p_entity, make_date(p_year, 12, 31))->>'keeps_books')::boolean;
$$;
revoke all on function public.entity_keeps_books(uuid, int) from public, anon, authenticated;

-- G02 con el régimen por ejercicio (revisión de G14a, critic-2). Al cambiar
-- el régimen o «lleva contabilidad» se dice desde qué ejercicio rige
-- (tax_since): vacío, el de hoy (o todos, la primera vez); «always», es una
-- corrección (siempre fue así). Uno futuro se anota en enero: el régimen de
-- hoy también lo usa la facturación. Si el cambio pasa el 103 de mensual a
-- semestral (o al revés) con declaraciones pendientes, se confirma primero.
create or replace function public.save_legal_entity(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_notice  text;
  c_first_year constant int := 2016;
  v_id      uuid := public.try_uuid(p->>'id');
  v_name    text := nullif(btrim(coalesce(p->>'legal_name', '')), '');
  v_ruc     text := nullif(btrim(coalesce(p->>'ruc', '')), '');
  v_regime  text := nullif(p->>'regime', '');
  v_since   text := nullif(btrim(coalesce(p->>'tax_since', '')), '');
  v_year    int := extract(year from (now() at time zone 'America/Guayaquil'))::int;
  v_books   boolean;
  v_default boolean;
  v_old     public.legal_entities%rowtype;
  v_changed boolean := false;
  v_floor   int;
  v_from    int;
  v_pending int;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia las entidades legales.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' or jsonb_typeof(p->'keeps_books') is distinct from 'boolean'
     or (v_regime is not null and v_regime not in ('general', 'rimpe_emprendedor', 'rimpe_popular')) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa los datos de la entidad legal.');
  end if;
  if v_since is not null and v_since <> 'always'
     and (v_since !~ '^[0-9]{4}$' or v_since::int not between c_first_year and v_year) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('El ejercicio desde el que rige el cambio va de %s a %s (uno futuro se anota en enero).',
                        c_first_year, v_year));
  end if;
  v_books := (p->>'keeps_books')::boolean;
  if v_id is not null then
    select * into v_old from public.legal_entities
     where id = v_id and tenant_id = public.current_tenant_id();
    if not found then
      return jsonb_build_object('ok', false, 'error', 'not_found',
        'message', 'Esa entidad legal no existe.');
    end if;
    v_default := v_old.is_default;
    v_changed := v_old.regime is distinct from v_regime or v_old.keeps_books is distinct from v_books;
  end if;
  if v_changed then
    -- Desde qué ejercicio: el pedido (o el de hoy); la corrección o la
    -- primera vez, desde el primero sin historia.
    select coalesce(max(extract(year from h.valid_until))::int + 1, c_first_year) into v_floor
      from public.legal_entity_tax_history h where h.legal_entity_id = v_old.id;
    v_from := case when v_since = 'always'
                     or (v_since is null and public.legal_entity_tax_first_config(v_old.id, v_old.regime))
                   then v_floor else coalesce(v_since::int, v_year) end;
    if v_since = 'always' and v_floor > c_first_year then
      v_notice := format('La corrección rige desde el ejercicio %s, el primero sin historia; hasta %s ya hay historia del régimen: si también estaba mal, corrígela en RRHH → Declaraciones → Ajustes.',
                         v_floor, v_floor - 1);
    end if;
    -- La historia de antes no se pisa: se corrige en Declaraciones → Ajustes.
    if v_from < v_floor then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', format('El régimen ya tiene historia hasta %s: corrígela en RRHH → Declaraciones → Ajustes.',
                          v_floor - 1));
    end if;
    -- Pasar de general a RIMPE (o al revés) cambia el 103 desde ese ejercicio:
    -- si ya se hizo o presentó un 103 de esos ejercicios con el régimen de
    -- antes, no se anota así (la decide el contador; hist-4).
    if (coalesce(v_old.regime, 'general') like 'rimpe%') <> (coalesce(v_regime, 'general') like 'rimpe%')
       and (exists (select 1 from public.compliance_obligations o
                     where o.legal_entity_id = v_old.id and o.kind = 'sri_withholding' and o.status = 'done'
                       and o.period_start >= make_date(v_from, 1, 1))
            or exists (select 1 from public.compliance_filings f
                        where f.legal_entity_id = v_old.id and f.kind = 'sri_withholding'
                          and f.status in ('filed', 'closed') and f.period_start >= make_date(v_from, 1, 1))) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', format('Ya se presentó un 103 del ejercicio %s o posterior con el régimen de antes: el cambio de régimen de esos ejercicios lo decide el contador (pregunta 44 de docs/25 §8).', v_from));
    end if;
    if (coalesce(v_old.regime, 'general') like 'rimpe%') <> (coalesce(v_regime, 'general') like 'rimpe%') then
      select count(*) into v_pending from public.compliance_obligations o
       where o.legal_entity_id = v_old.id and o.kind = 'sri_withholding' and o.status = 'pending'
         and o.period_start >= make_date(v_from, 1, 1);
      if v_pending > 0 and coalesce(p->>'confirm', 'false') <> 'true' then
        return jsonb_build_object('ok', false, 'error', 'needs_confirmation', 'pending', v_pending,
          'message', coalesce(v_notice || ' ', '') || format('%s: el 103 pasa a ser %s y salen del calendario %s declaraciones pendientes. Si el cambio es para el próximo año, anótalo en enero. Confirma para seguir.',
                            case when v_from = c_first_year then 'El cambio vale para todos los ejercicios'
                                 else format('El cambio rige desde el ejercicio %s', v_from) end,
                            case when coalesce(v_regime, 'general') like 'rimpe%' then 'semestral' else 'mensual' end,
                            v_pending));
      end if;
    end if;
    if v_notice is not null and coalesce(p->>'confirm', 'false') <> 'true' then
      return jsonb_build_object('ok', false, 'error', 'needs_confirmation', 'message', v_notice || ' Confirma para seguir.');
    end if;
  end if;
  -- El trigger de la historia lee desde qué ejercicio rige.
  perform set_config('app.tax_since_year', coalesce(v_since, ''), true);
  -- La predeterminada toma razón social y RUC de Configuración → Negocio.
  if coalesce(v_default, false) then
    update public.legal_entities set keeps_books = v_books, regime = v_regime where id = v_id;
  else
    if v_name is null or char_length(v_name) > 160
       or (v_ruc is not null and (v_ruc !~ '^[0-9]{13}$' or right(v_ruc, 3) = '000')) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La razón social es obligatoria y el RUC tiene 13 dígitos (establecimiento distinto de 000).');
    end if;
    if not public.is_module_enabled('module_sucursales') and v_id is null then
      return jsonb_build_object('ok', false, 'error', 'module_disabled',
        'message', 'Para agregar otra entidad legal enciende Sucursales en Configuración → Módulos.');
    end if;
    if exists (select 1 from public.legal_entities
                where tenant_id = public.current_tenant_id() and ruc = v_ruc
                  and id is distinct from v_id) then
      return jsonb_build_object('ok', false, 'error', 'duplicate',
        'message', 'Ya hay una entidad legal con ese RUC.');
    end if;
    if v_id is null then
      insert into public.legal_entities (legal_name, ruc, keeps_books, regime)
      values (v_name, v_ruc, v_books, v_regime) returning id into v_id;
    else
      update public.legal_entities
         set legal_name = v_name, ruc = v_ruc, keeps_books = v_books, regime = v_regime
       where id = v_id;
    end if;
  end if;
  perform set_config('app.tax_since_year', '', true);
  -- Lo pendiente de los ejercicios afectados se recalcula ya (hist-7).
  if v_changed then
    perform public.compliance_resync_recent();
  end if;
  perform public.log_audit('branch.legal_entity_saved', 'legal_entity', v_id::text,
    case when v_changed
         then jsonb_build_object('regime_from', v_old.regime, 'regime_to', v_regime,
                                 'keeps_books_from', v_old.keeps_books, 'keeps_books_to', v_books,
                                 'tax_since', v_from)
         else '{}'::jsonb end);
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_legal_entity(jsonb) from public, anon;
grant execute on function public.save_legal_entity(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 3) El catálogo de obligaciones (es de la ley: el mismo para todos)
-- ---------------------------------------------------------------------
create table if not exists public.compliance_kinds (
  code        text primary key check (code ~ '^[a-z0-9_]{2,40}$'),
  authority   text not null check (authority in ('sri', 'iess', 'mdt', 'employer')),
  recurrence  text not null check (recurrence in ('monthly', 'annual', 'event')),
  -- 'required': no se marca «hecho» sin el comprobante subido.
  receipt     text not null check (receipt in ('required', 'optional')),
  -- Tiene un resumen o archivo que pasa por los cuatro ojos (compliance_filings).
  has_filing  boolean not null default false,
  -- Su declaración se presenta con un archivo del sistema (G14b: el anexo
  -- RDEP y Salarios en Línea): se marca presentada solo con él (D38).
  has_file    boolean not null default false,
  legal_basis text not null check (char_length(legal_basis) between 3 and 300),
  sort_order  smallint not null default 0
);
insert into public.compliance_kinds (code, authority, recurrence, receipt, has_filing, legal_basis, sort_order) values
  ('payroll_payment', 'employer', 'monthly', 'optional', false, 'Código del Trabajo, art. 83 (el sueldo se paga por meses)', 10),
  ('iess_contributions', 'iess', 'monthly', 'required', true, 'Ley de Seguridad Social, art. 73 (planilla de aportes y fondos de reserva)', 20),
  ('sri_withholding', 'sri', 'monthly', 'required', true, 'LRTI arts. 45 y 50; RLRTI arts. 92, 93 y 100 (formulario 103; RIMPE cada semestre)', 30),
  ('iess_entry', 'iess', 'event', 'optional', false, 'Ley de Seguridad Social, art. 73 (aviso de entrada)', 40),
  ('mdt_worker_registration', 'mdt', 'event', 'optional', false, 'Acuerdo MDT-2023-140, art. 6 (reforma MDT-2025-053)', 50),
  ('iess_salary_change', 'iess', 'event', 'optional', false, 'Ley de Seguridad Social, art. 73 (aviso de modificación de sueldo)', 60),
  ('iess_exit', 'iess', 'event', 'optional', false, 'Ley de Seguridad Social, art. 73 (aviso de salida)', 70),
  ('mdt_finiquito', 'mdt', 'event', 'optional', false, 'Acuerdo MDT-2023-140, art. 19 (reforma MDT-2025-053)', 80),
  ('liquidation_payment', 'mdt', 'event', 'optional', false, 'Acuerdo MDT-2023-140, art. 20, sustituido por el MDT-2025-053 (pagar la liquidación o consignarla en línea)', 85),
  ('decimos_request', 'employer', 'annual', 'optional', false, 'Acuerdo MDT-2023-140, art. 9 (pedido escrito de décimos)', 90),
  ('decimos_request_hire', 'employer', 'event', 'optional', false, 'Acuerdo MDT-2023-140, art. 9 (pedido de décimos de quien ingresa)', 95),
  ('sri_107', 'sri', 'annual', 'optional', false, 'RLRTI art. 96 (formulario 107 a cada trabajador)', 100),
  ('sri_rdep', 'sri', 'annual', 'required', false, 'Res. NAC-DGERCGC24-00000002, reformada por la NAC-DGERCGC24-00000037 (anexo RDEP)', 110),
  ('sri_gp_collection', 'sri', 'annual', 'optional', false, 'Res. NAC-DGERCGC23-00000020; RLRTI art. 104 (proyección de gastos personales)', 120),
  ('d14_payment', 'employer', 'annual', 'optional', false, 'Código del Trabajo, art. 113 (décimo cuarto)', 130),
  ('mdt_d14_registration', 'mdt', 'annual', 'required', false, 'Acuerdo MDT-2023-140, art. 11 (registro del décimo cuarto)', 140),
  ('profit_sharing_payment', 'employer', 'annual', 'optional', false, 'Código del Trabajo, arts. 97 y 105 (utilidades, si lleva contabilidad)', 150),
  ('mdt_profit_sharing_registration', 'mdt', 'annual', 'required', false, 'Acuerdo MDT-2023-140, arts. 13 y 18 (registro de utilidades)', 160),
  ('d13_payment', 'employer', 'annual', 'optional', false, 'Código del Trabajo, art. 111 (décimo tercero)', 170),
  ('mdt_d13_registration', 'mdt', 'annual', 'required', false, 'Acuerdo MDT-2023-140, art. 11 (registro del décimo tercero)', 180)
on conflict (code) do update set authority = excluded.authority, recurrence = excluded.recurrence,
  receipt = excluded.receipt, has_filing = excluded.has_filing, legal_basis = excluded.legal_basis,
  sort_order = excluded.sort_order;
alter table public.compliance_kinds add column if not exists has_file boolean not null default false;

-- ---------------------------------------------------------------------
-- 4) Ajustes del negocio, obligaciones, comprobantes y declaraciones
-- ---------------------------------------------------------------------
-- start_on: desde qué fecha el sistema lleva el calendario (D36). Sin
-- fecha no se genera nada; lo de antes no se inventa.
create table if not exists public.compliance_settings (
  tenant_id       uuid primary key default public.current_tenant_id()
                  references public.tenants(id) on delete cascade,
  start_on        date,
  email_reminders boolean not null default false,
  -- El último envío de los recordatorios (la pantalla lo muestra: si no
  -- hay proveedor de correo, nadie más se entera).
  last_reminder_at   timestamptz,
  last_reminder_ok   boolean,
  last_reminder_note text check (last_reminder_note is null or char_length(last_reminder_note) <= 300),
  updated_at      timestamptz not null default now(),
  updated_by      uuid
);
alter table public.compliance_settings add column if not exists last_reminder_at timestamptz;
alter table public.compliance_settings add column if not exists last_reminder_ok boolean;
alter table public.compliance_settings add column if not exists last_reminder_note text
  check (last_reminder_note is null or char_length(last_reminder_note) <= 300);

create table if not exists public.compliance_obligations (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null default public.current_tenant_id()
                  references public.tenants(id) on delete cascade,
  kind            text not null references public.compliance_kinds(code) on delete restrict,
  legal_entity_id uuid not null references public.legal_entities(id) on delete restrict,
  -- La región laboral (décimo cuarto) o la persona (obligaciones de un evento).
  region          text check (region is null or region in ('sierra', 'amazonia', 'costa', 'insular')),
  employee_id     uuid references public.employees(id) on delete cascade,
  period_start    date not null,
  period_end      date not null,
  -- Ventana del ministerio: desde cuándo se puede registrar.
  opens_on        date,
  nominal_due_on  date not null,
  due_on          date not null,
  -- Cómo salió la fecha: los parámetros, el dígito y el traslado.
  rule            jsonb not null default '{}'::jsonb,
  status          text not null default 'pending' check (status in ('pending', 'done', 'not_applicable')),
  done_on         date,
  reference       text check (reference is null or char_length(reference) between 3 and 120),
  note            text check (note is null or char_length(note) <= 500),
  receipt_id      uuid,
  status_at       timestamptz,
  status_by       uuid,
  -- «No aplica» que puso el sistema (ya no correspondía): si vuelve a
  -- corresponder, revive (critic-3). Lo que marca una persona, no.
  auto_retired    boolean not null default false,
  -- Los datos del evento al crearse (sueldo nuevo, causa de la salida…):
  -- la hoja de datos los usa aunque la ficha cambie después.
  event           jsonb not null default '{}'::jsonb,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  constraint compliance_obligations_period check (period_end >= period_start),
  constraint compliance_obligations_window check (opens_on is null or opens_on <= due_on),
  constraint compliance_obligations_done check ((status = 'done') = (done_on is not null)),
  constraint compliance_obligations_key unique nulls not distinct
    (tenant_id, kind, legal_entity_id, period_start, region, employee_id)
);
create index if not exists compliance_obligations_due_idx on public.compliance_obligations (tenant_id, due_on);
create index if not exists compliance_obligations_employee_idx on public.compliance_obligations (employee_id)
  where employee_id is not null;
alter table public.compliance_obligations add column if not exists event jsonb not null default '{}'::jsonb;
alter table public.compliance_obligations add column if not exists auto_retired boolean not null default false;

-- Cada recordatorio por correo sale una sola vez (obligación y umbral).
create table if not exists public.compliance_reminders_sent (
  obligation_id uuid not null references public.compliance_obligations(id) on delete cascade,
  threshold     int not null check (threshold between 0 and 60),
  sent_at       timestamptz not null default now(),
  primary key (obligation_id, threshold)
);

create table if not exists public.compliance_filings (
  id                 uuid primary key default gen_random_uuid(),
  tenant_id          uuid not null default public.current_tenant_id()
                     references public.tenants(id) on delete cascade,
  kind               text not null references public.compliance_kinds(code) on delete restrict,
  legal_entity_id    uuid not null references public.legal_entities(id) on delete restrict,
  region             text check (region is null or region in ('sierra', 'amazonia', 'costa', 'insular')),
  period_start       date not null,
  period_end         date not null,
  version            int not null default 1 check (version between 1 and 99),
  supersedes_id      uuid references public.compliance_filings(id) on delete restrict,
  correction_reason  text check (correction_reason is null or char_length(correction_reason) between 3 and 300),
  obligation_id      uuid references public.compliance_obligations(id) on delete set null,
  status             text not null default 'draft'
                     check (status in ('draft', 'reviewed', 'approved', 'filed', 'closed')),
  -- Las sumas (sin datos personales); las filas por persona van aparte.
  totals             jsonb not null default '{}'::jsonb,
  blockers           jsonb not null default '[]'::jsonb,
  warnings           jsonb not null default '[]'::jsonb,
  -- Lo que dice el comprobante de la entidad y la diferencia con el cálculo.
  declared           jsonb not null default '{}'::jsonb,
  differences        jsonb not null default '{}'::jsonb,
  inputs_fingerprint text,
  calculated_at      timestamptz,
  calculated_by      uuid,
  reviewed_at        timestamptz,
  reviewed_by        uuid,
  approved_at        timestamptz,
  approved_by        uuid,
  filed_at           timestamptz,
  filed_by           uuid,
  filed_on           date,
  filed_reference    text check (filed_reference is null or char_length(filed_reference) between 3 and 120),
  filed_note         text check (filed_note is null or char_length(filed_note) <= 500),
  receipt_id         uuid,
  closed_at          timestamptz,
  closed_by          uuid,
  created_at         timestamptz not null default now(),
  constraint compliance_filings_period check (period_end >= period_start),
  constraint compliance_filings_version unique nulls not distinct
    (tenant_id, kind, legal_entity_id, period_start, region, version)
);
create index if not exists compliance_filings_period_idx
  on public.compliance_filings (tenant_id, kind, legal_entity_id, period_start);

-- Las filas por persona y el archivo generado: solo por RPC (sin policies).
create table if not exists public.compliance_filing_payloads (
  filing_id      uuid primary key references public.compliance_filings(id) on delete cascade,
  tenant_id      uuid not null default public.current_tenant_id()
                 references public.tenants(id) on delete cascade,
  dataset        jsonb not null default '{}'::jsonb,
  content        text,
  content_sha256 text check (content_sha256 is null or content_sha256 ~ '^[0-9a-f]{64}$')
);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('compliance-receipts', 'compliance-receipts', false, 10485760,
        array['application/pdf', 'image/jpeg', 'image/png'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- El comprobante de una obligación o de una declaración. Ruta sin datos
-- personales: <tenant>/<obligación o declaración>/<uuid>.<ext>.
create table if not exists public.compliance_receipts (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null default public.current_tenant_id()
                  references public.tenants(id) on delete cascade,
  obligation_id   uuid references public.compliance_obligations(id) on delete restrict,
  filing_id       uuid references public.compliance_filings(id) on delete restrict,
  file_path       text not null unique,
  file_name       text not null check (char_length(file_name) between 1 and 120),
  mime            text not null check (mime in ('application/pdf', 'image/jpeg', 'image/png')),
  size_bytes      int check (size_bytes is null or size_bytes between 1 and 10485760),
  sha256          text check (sha256 is null or sha256 ~ '^[0-9a-f]{64}$'),
  status          text not null default 'uploading'
                  check (status in ('uploading', 'pending_scan', 'clean', 'deleted')),
  status_note     text check (status_note is null or char_length(status_note) <= 300),
  uploaded_by     uuid,
  uploaded_at     timestamptz not null default now(),
  released_by     uuid,
  released_at     timestamptz,
  -- Desde que respaldó una obligación hecha o una presentación, ya no se
  -- descarta (aunque se reabra): es evidencia (seg-5).
  used_at         timestamptz,
  deleted_at      timestamptz,
  file_removed_at timestamptz,
  constraint compliance_receipts_target check (num_nonnulls(obligation_id, filing_id) = 1)
);
alter table public.compliance_receipts add column if not exists used_at timestamptz;
create index if not exists compliance_receipts_obligation_idx on public.compliance_receipts (obligation_id)
  where obligation_id is not null;
create index if not exists compliance_receipts_filing_idx on public.compliance_receipts (filing_id)
  where filing_id is not null;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'compliance_obligations_receipt_fkey') then
    alter table public.compliance_obligations add constraint compliance_obligations_receipt_fkey
      foreign key (receipt_id) references public.compliance_receipts(id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'compliance_filings_receipt_fkey') then
    alter table public.compliance_filings add constraint compliance_filings_receipt_fkey
      foreign key (receipt_id) references public.compliance_receipts(id) on delete restrict;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 5) RLS: RRHH y contabilidad (nómina, para todo el negocio) con el
--    acuerdo de confidencialidad leen las listas; nadie escribe por REST.
--    Las filas por persona y los recordatorios, solo por RPC.
-- ---------------------------------------------------------------------
alter table public.compliance_kinds enable row level security;
revoke all on public.compliance_kinds from anon;
revoke insert, update, delete, truncate on public.compliance_kinds from authenticated;
drop policy if exists compliance_kinds_read on public.compliance_kinds;
create policy compliance_kinds_read on public.compliance_kinds for select to authenticated using (true);

-- ¿Están encendidos RRHH y Declaraciones? Las policies de lectura lo piden,
-- como las RPC (revisión de G14b, seg-1). Solo dice sí o no: la consulta la
-- policy con los permisos de quien lee.
create or replace function public.compliance_modules_enabled()
returns boolean
language sql stable security definer
set search_path = public
as $$
  select public.is_module_enabled('module_rrhh') and public.is_module_enabled('module_declaraciones');
$$;
revoke all on function public.compliance_modules_enabled() from public, anon;
grant execute on function public.compliance_modules_enabled() to authenticated;

do $$
declare t text;
begin
  foreach t in array array['compliance_settings', 'compliance_obligations', 'compliance_filings',
                           'compliance_receipts'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete, truncate on public.%I from authenticated', t);
    execute format('drop policy if exists %I on public.%I', t || '_read', t);
    -- Con los módulos encendidos, como las RPC (revisión de G14b, seg-1).
    execute format($p$create policy %I on public.%I for select to authenticated using (
      tenant_id = public.current_tenant_id() and (select public.has_confidentiality())
      and ((select public.has_tenant_permission('payroll.review'))
           or (select public.has_tenant_permission('payroll.approve')))
      and (select public.compliance_modules_enabled()))$p$, t || '_read', t);
  end loop;
  foreach t in array array['compliance_filing_payloads', 'compliance_reminders_sent'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- Presentada, una declaración no cambia (solo pasa a cerrada) ni se borra;
-- sus filas y su archivo tampoco. Una corrección es otra versión.
create or replace function public.compliance_filing_lock()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare v_status text;
begin
  if tg_table_name = 'compliance_filing_payloads' then
    select status into v_status from public.compliance_filings
     where id = coalesce(old.filing_id, new.filing_id);
    if v_status in ('filed', 'closed') then
      raise exception 'Una declaración presentada no cambia: haz una corrección (otra versión).';
    end if;
    return coalesce(new, old);
  end if;
  if tg_op = 'DELETE' then
    if old.status in ('filed', 'closed') then
      raise exception 'Una declaración presentada no se borra.';
    end if;
    return old;
  end if;
  if old.status in ('filed', 'closed') then
    if old.status = 'filed' and new.status = 'closed'
       and (to_jsonb(new) - array['status', 'closed_at', 'closed_by'])
           = (to_jsonb(old) - array['status', 'closed_at', 'closed_by']) then
      return new;
    end if;
    -- Ligar la obligación del calendario que apareció después.
    if old.obligation_id is null and new.obligation_id is not null
       and (to_jsonb(new) - 'obligation_id') = (to_jsonb(old) - 'obligation_id') then
      return new;
    end if;
    raise exception 'Una declaración presentada no cambia: haz una corrección (otra versión).';
  end if;
  if new.kind <> old.kind or new.legal_entity_id <> old.legal_entity_id
     or new.period_start <> old.period_start or new.version <> old.version
     or new.region is distinct from old.region then
    raise exception 'Una declaración no cambia de tipo, RUC, periodo ni versión.';
  end if;
  return new;
end $$;
revoke all on function public.compliance_filing_lock() from public, anon, authenticated;
drop trigger if exists trg_compliance_filings_lock on public.compliance_filings;
create trigger trg_compliance_filings_lock
  before update or delete on public.compliance_filings
  for each row execute function public.compliance_filing_lock();
drop trigger if exists trg_compliance_filing_payloads_lock on public.compliance_filing_payloads;
create trigger trg_compliance_filing_payloads_lock
  before insert or update or delete on public.compliance_filing_payloads
  for each row execute function public.compliance_filing_lock();

-- Nada se vacía con TRUNCATE (ni por un script de mantenimiento): lo
-- presentado y su evidencia se conservan (decl-13).
do $$
declare t text;
begin
  foreach t in array array['compliance_obligations', 'compliance_filings', 'compliance_filing_payloads',
                           'compliance_receipts'] loop
    execute format('drop trigger if exists trg_%s_no_truncate on public.%I', t, t);
    execute format('create trigger trg_%s_no_truncate before truncate on public.%I '
                   'for each statement execute function public.payroll_no_truncate()', t, t);
    execute format('revoke truncate on public.%I from service_role', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 6) Las fechas: días hábiles, traslados y la fecha de cada obligación
-- ---------------------------------------------------------------------
-- Un día hábil: ni sábado, ni domingo, ni feriado nacional o del ámbito.
create or replace function public.is_business_day(p_day date, p_scope text default 'EC')
returns boolean
language sql stable security definer
set search_path = public
as $$
  select extract(isodow from p_day) < 6 and not public.is_holiday(p_day, p_scope);
$$;
revoke all on function public.is_business_day(date, text) from public, anon, authenticated;

-- n días hábiles después de una fecha («días término»).
create or replace function public.add_business_days(p_from date, p_days int, p_scope text default 'EC')
returns date
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max_steps constant int := 366;
  v_day   date := p_from;
  v_count int := 0;
  v_steps int := 0;
begin
  while v_count < p_days and v_steps < c_max_steps loop
    v_day := v_day + 1;
    v_steps := v_steps + 1;
    if public.is_business_day(v_day, p_scope) then
      v_count := v_count + 1;
    end if;
  end loop;
  return v_day;
end $$;
revoke all on function public.add_business_days(date, int, text) from public, anon, authenticated;

-- Traslado de un vencimiento que cae en descanso o feriado:
--   · none: queda igual;
--   · next_business_day: al siguiente día hábil (IESS);
--   · same_month_or_back: al siguiente día hábil si sigue en el mismo mes;
--     si no, al último día hábil del mes (SRI).
create or replace function public.compliance_shift(p_day date, p_rule text, p_scope text)
returns date
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max_steps constant int := 31;
  v_day   date := p_day;
  v_steps int := 0;
begin
  if p_rule = 'none' then
    return p_day;
  end if;
  if p_rule is null or p_rule not in ('next_business_day', 'same_month_or_back') then
    raise exception 'Regla de traslado desconocida: %.', p_rule using errcode = 'P0001';
  end if;
  while not public.is_business_day(v_day, p_scope) and v_steps < c_max_steps loop
    v_day := v_day + 1;
    v_steps := v_steps + 1;
  end loop;
  if p_rule = 'same_month_or_back' and date_trunc('month', v_day) <> date_trunc('month', p_day) then
    v_day := p_day;
    v_steps := 0;
    while not public.is_business_day(v_day, p_scope) and v_steps < c_max_steps loop
      v_day := v_day - 1;
      v_steps := v_steps + 1;
    end loop;
  end if;
  return v_day;
end $$;
revoke all on function public.compliance_shift(date, text, text) from public, anon, authenticated;

-- El ámbito de los feriados del domicilio tributario de un RUC.
create or replace function public.entity_holiday_scope(p_entity uuid)
returns text
language sql stable security definer
set search_path = public
as $$
  select 'EC-' || le.domicile_region || coalesce('-' || le.domicile_canton, '')
    from public.legal_entities le where le.id = p_entity;
$$;
revoke all on function public.entity_holiday_scope(uuid) from public, anon, authenticated;

-- La ventana del ministerio para un dígito: el parámetro es
-- {"1-5": ["01-05","02-05"], "6-0": [...]}, donde el 0 va al final.
create or replace function public.compliance_window(p_key text, p_on date, p_scope text, p_year int, p_digit int)
returns daterange
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_zero_last constant int := 10;
  v_param jsonb := public.legal_param(p_key, p_on, p_scope);
  v_key   text;
  v_digit int := case when p_digit = 0 then c_zero_last else p_digit end;
  v_lo    int;
  v_hi    int;
  v_from  text;
  v_to    text;
begin
  if v_param is null or jsonb_typeof(v_param) <> 'object' then
    raise exception 'Falta el parámetro legal % vigente al %.', p_key, p_on using errcode = 'P0001';
  end if;
  for v_key in select jsonb_object_keys(v_param) loop
    if v_key ~ '^[0-9]-[0-9]$' then
      v_lo := split_part(v_key, '-', 1)::int;
      v_hi := split_part(v_key, '-', 2)::int;
      v_lo := case when v_lo = 0 then c_zero_last else v_lo end;
      v_hi := case when v_hi = 0 then c_zero_last else v_hi end;
      if v_digit between v_lo and v_hi then
        v_from := v_param->v_key->>0;
        v_to := v_param->v_key->>1;
        if v_from !~ '^[0-9]{2}-[0-9]{2}$' or v_to !~ '^[0-9]{2}-[0-9]{2}$' then
          exit;
        end if;
        return daterange(make_date(p_year, split_part(v_from, '-', 1)::int, split_part(v_from, '-', 2)::int),
                         make_date(p_year, split_part(v_to, '-', 1)::int, split_part(v_to, '-', 2)::int), '[]');
      end if;
    end if;
  end loop;
  raise exception 'El parámetro legal % no tiene ventana para el dígito %.', p_key, p_digit using errcode = 'P0001';
end $$;
revoke all on function public.compliance_window(text, date, text, int, int) from public, anon, authenticated;

-- ¿Están cargados los feriados del año de una fecha (nacionales y, si el
-- ámbito tiene cantón, los locales)? Sin ellos la fecha es provisional.
create or replace function public.holidays_loaded(p_day date, p_scope text)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select public.legal_param('holidays', p_day) is not null
     and (p_scope !~ '^EC-[a-z_]+-[a-z_]+$' or public.legal_param('local_holidays', p_day, p_scope) is not null);
$$;
revoke all on function public.holidays_loaded(date, text) from public, anon, authenticated;

-- El valor de un parámetro por noveno dígito ({"1": …, "0": …}); si falta,
-- error claro (nunca una fecha vacía).
create or replace function public.legal_digit_value(p_key text, p_on date, p_digit int)
returns text
language plpgsql stable security definer
set search_path = public
as $$
declare v text := public.legal_param(p_key, p_on) ->> p_digit::text;
begin
  if v is null then
    raise exception 'Falta el parámetro legal % vigente al % para el dígito %.', p_key, p_on, p_digit
      using errcode = 'P0001';
  end if;
  return v;
end $$;
revoke all on function public.legal_digit_value(text, date, int) from public, anon, authenticated;

-- La fecha de una obligación. p_period_start es el inicio del periodo (o la
-- fecha del evento). Devuelve {period_start, period_end, opens_on,
-- nominal_due_on, due_on, rule}; rule dice de dónde salió (parámetro,
-- dígito, traslado, feriados cargados y si el valor es provisional).
create or replace function public.compliance_dates(p_kind text, p_entity uuid, p_region text,
                                                   p_period_start date, p_scope text default null)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_semester_months constant int := 6;
  v_le      public.legal_entities%rowtype;
  v_special boolean;
  v_digit   int;
  v_escope  text;
  v_scope   text;
  v_start   date := p_period_start;
  v_end     date;
  v_on      date;
  v_year    int;
  v_opens   date;
  v_nominal date;
  v_due     date;
  v_shift   text := 'none';
  v_param   text;
  v_full    jsonb;
  v_window  daterange;
  v_rimpe   boolean;
  v_day     int;
  v_md      text;
  v_sparam  text;
  v_sfull   jsonb;
begin
  select * into v_le from public.legal_entities where id = p_entity;
  if v_le.id is null or v_le.ruc is null then
    return null;
  end if;
  v_digit := substr(v_le.ruc, 9, 1)::int;
  v_escope := public.entity_holiday_scope(p_entity);
  v_scope := coalesce(p_scope, v_escope);
  v_special := exists (select 1 from public.sri_issuer_settings s
                        where s.legal_entity_id = p_entity and s.special_taxpayer is not null);
  -- El régimen que regía al empezar el periodo (rige por ejercicio).
  v_rimpe := (public.legal_entity_tax_profile(p_entity, v_start)->>'regime') like 'rimpe%';

  -- v_on es el día en que se cumple la obligación (el siguiente al fin del
  -- periodo, o el 1 de enero del año en que vence): un calendario nuevo que
  -- rige desde enero ya cuenta para lo que vence en enero.
  if p_kind in ('payroll_payment', 'iess_contributions') then
    v_end := (v_start + interval '1 month' - interval '1 day')::date;
    v_on := v_end + 1;
    if p_kind = 'payroll_payment' then
      v_nominal := v_end;
    else
      v_param := 'iess_payment_day';
      v_nominal := (v_start + interval '1 month')::date
                   + (public.legal_num('iess_payment_day', v_on)::int - 1);
      v_sparam := 'iess_due_date_shift';
      v_shift := public.legal_choice(v_sparam, v_on, 'EC', array['none', 'next_business_day', 'same_month_or_back']);
    end if;
  elsif p_kind = 'sri_withholding' then
    v_end := (v_start + make_interval(months => case when v_rimpe then c_semester_months else 1 end) - interval '1 day')::date;
    v_on := v_end + 1;
    v_param := case when v_special then 'sri_special_taxpayer_due_day'
                    when v_le.domicile_region = 'insular' then 'sri_galapagos_due_day'
                    else 'sri_withholding_due_days' end;
    v_day := case when v_param = 'sri_withholding_due_days'
                  then public.legal_digit_value(v_param, v_on, v_digit)::int
                  else public.legal_num(v_param, v_on)::int end;
    v_nominal := (v_end + 1) + (v_day - 1);
    v_sparam := 'sri_due_date_shift';
    v_shift := public.legal_choice(v_sparam, v_on, 'EC', array['none', 'next_business_day', 'same_month_or_back']);
  elsif p_kind in ('sri_rdep', 'sri_107', 'profit_sharing_payment', 'mdt_profit_sharing_registration') then
    -- El ejercicio fiscal anterior: se cumple el año siguiente.
    v_start := make_date(extract(year from p_period_start)::int, 1, 1);
    v_end := make_date(extract(year from p_period_start)::int, 12, 31);
    v_year := extract(year from v_end)::int + 1;
    v_on := make_date(v_year, 1, 1);
    if p_kind = 'sri_rdep' then
      v_param := 'sri_rdep_due_dates';
      v_md := public.legal_digit_value(v_param, v_on, v_digit);
      if v_md !~ '^[0-9]{2}-[0-9]{2}$' then
        raise exception 'El parámetro legal % no tiene una fecha mes-día para el dígito %.', v_param, v_digit
          using errcode = 'P0001';
      end if;
      v_nominal := make_date(v_year, split_part(v_md, '-', 1)::int, split_part(v_md, '-', 2)::int);
      v_sparam := 'sri_due_date_shift';
      v_shift := public.legal_choice(v_sparam, v_on, 'EC', array['none', 'next_business_day', 'same_month_or_back']);
    elsif p_kind = 'sri_107' then
      v_param := 'sri_107_deadline';
      v_nominal := public.legal_month_day(v_param, v_on, 'EC', v_year);
      v_sparam := 'sri_due_date_shift';
      v_shift := public.legal_choice(v_sparam, v_on, 'EC', array['none', 'next_business_day', 'same_month_or_back']);
    elsif p_kind = 'profit_sharing_payment' then
      v_param := 'profit_sharing_payment_deadline';
      v_nominal := public.legal_month_day(v_param, v_on, 'EC', v_year);
    else
      v_param := 'mdt_profit_sharing_registration_windows';
      v_window := public.compliance_window(v_param, v_on, 'EC', v_year, v_digit);
      v_opens := lower(v_window);
      v_nominal := upper(v_window) - 1;
    end if;
  elsif p_kind in ('sri_gp_collection', 'decimos_request') then
    -- El año en curso: se cumple al empezar.
    v_start := make_date(extract(year from p_period_start)::int, 1, 1);
    v_end := make_date(extract(year from p_period_start)::int, 12, 31);
    v_on := v_start;
    v_param := case p_kind when 'sri_gp_collection' then 'sri_gp_deadline' else 'decimos_request_deadline' end;
    v_nominal := public.legal_month_day(v_param, v_on, 'EC', extract(year from v_start)::int);
  elsif p_kind in ('d13_payment', 'mdt_d13_registration') then
    v_end := (v_start + interval '1 year' - interval '1 day')::date;
    -- El pago vence el mismo año; el registro, al año siguiente.
    v_on := case when p_kind = 'd13_payment' then v_end + 1
                 else make_date(extract(year from v_end)::int + 1, 1, 1) end;
    if p_kind = 'd13_payment' then
      v_param := 'd13_payment_deadline';
      v_nominal := public.legal_month_day(v_param, v_on, 'EC', extract(year from v_end)::int);
    else
      v_param := 'mdt_d13_registration_windows';
      v_window := public.compliance_window(v_param, v_on, 'EC', extract(year from v_end)::int + 1, v_digit);
      v_opens := lower(v_window);
      v_nominal := upper(v_window) - 1;
    end if;
  elsif p_kind in ('d14_payment', 'mdt_d14_registration') then
    v_end := (v_start + interval '1 year' - interval '1 day')::date;
    v_on := v_end + 1;
    if p_kind = 'd14_payment' then
      v_param := 'd14_payment_deadline';
      v_nominal := public.legal_month_day(v_param, v_on, 'EC-' || p_region, extract(year from v_end)::int);
    else
      v_param := 'mdt_d14_registration_windows';
      v_window := public.compliance_window(v_param, v_on, 'EC-' || p_region, extract(year from v_end)::int, v_digit);
      v_opens := lower(v_window);
      v_nominal := upper(v_window) - 1;
    end if;
  elsif p_kind in ('iess_entry', 'mdt_worker_registration', 'iess_exit', 'iess_salary_change', 'mdt_finiquito',
                   'decimos_request_hire', 'liquidation_payment') then
    -- Un evento: el periodo es el día del evento.
    v_end := v_start;
    v_on := v_start;
    if p_kind = 'decimos_request_hire' then
      -- Los días desde el ingreso (el mismo parámetro de G12 para validar
      -- el pedido), contados desde el día siguiente.
      v_param := 'decimos_request_days';
      v_nominal := v_start + public.legal_num(v_param, v_on)::int;
    elsif p_kind = 'iess_entry' then
      v_param := 'iess_entry_notice_days';
      v_nominal := v_start + (public.legal_num(v_param, v_on)::int - 1);
    elsif p_kind = 'mdt_worker_registration' then
      v_param := 'mdt_worker_registration_months';
      v_nominal := (v_start + make_interval(months => public.legal_num(v_param, v_on)::int))::date;
    elsif p_kind = 'mdt_finiquito' then
      v_param := 'finiquito_registration_days';
      v_nominal := v_start + public.legal_num(v_param, v_on)::int;
    elsif p_kind = 'liquidation_payment' then
      -- Pagarla directo o, si no se ubica a la persona, consignarla en
      -- línea (15 + 15 días; critic-5).
      v_param := 'liquidation_payment_days';
      v_nominal := v_start + public.legal_num(v_param, v_on)::int;
    else
      v_param := 'iess_novelty_business_days';
      v_nominal := public.add_business_days(v_start, public.legal_num(v_param, v_on)::int, v_scope);
    end if;
  else
    raise exception 'Obligación desconocida: %.', p_kind using errcode = 'P0001';
  end if;

  v_due := public.compliance_shift(v_nominal, v_shift, v_scope);
  v_full := public.legal_param_full(v_param, v_on,
              case when p_kind in ('d14_payment', 'mdt_d14_registration') then 'EC-' || p_region else 'EC' end);
  -- Si la fecha se movió con una regla de traslado provisional, la fecha
  -- también es provisional.
  if v_sparam is not null and v_due <> v_nominal then
    v_sfull := public.legal_param_full(v_sparam, v_on, 'EC');
  end if;
  return jsonb_build_object(
    'period_start', v_start, 'period_end', v_end, 'opens_on', v_opens,
    'nominal_due_on', v_nominal, 'due_on', v_due,
    'rule', jsonb_build_object(
      'param', v_param, 'param_version', v_full->'id',
      'provisional', coalesce((v_full->>'provisional')::boolean, false)
                     or coalesce((v_sfull->>'provisional')::boolean, false),
      'shift_param', case when v_sfull is not null then v_sparam end,
      'shift_param_version', v_sfull->'id',
      'digit', v_digit, 'shift', v_shift, 'shifted', v_due <> v_nominal,
      'scope', v_scope,
      'holidays_loaded', case when v_shift = 'none' and p_kind not in ('iess_exit', 'iess_salary_change') then true
                              else public.holidays_loaded(v_due, v_scope) end,
      'special', v_special and p_kind = 'sri_withholding',
      'galapagos', v_le.domicile_region = 'insular' and not v_special and p_kind = 'sri_withholding',
      'semiannual', v_rimpe and p_kind = 'sri_withholding'));
end $$;
revoke all on function public.compliance_dates(text, uuid, text, date, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 7) Generar el calendario (idempotente)
-- ---------------------------------------------------------------------
create or replace function public.compliance_start_on()
returns date
language sql stable security definer
set search_path = public
as $$
  select start_on from public.compliance_settings where tenant_id = public.current_tenant_id();
$$;
revoke all on function public.compliance_start_on() from public, anon, authenticated;

-- Los contratos de una persona: el vigente y los anteriores (cada salida
-- que no se canceló, con el ingreso que guardó su liquidación).
create or replace function public.employee_contracts(p_employee uuid)
returns table (c_from date, c_to date)
language sql stable security definer
set search_path = public
as $$
  select e.hired_on, coalesce(e.terminated_on, 'infinity'::date) from public.employees e where e.id = p_employee
  union
  select (t.snapshot->>'hired_on')::date, t.terminated_on
    from public.employee_terminations t
   where t.employee_id = p_employee and t.status <> 'cancelled' and t.snapshot ? 'hired_on';
$$;
revoke all on function public.employee_contracts(uuid) from public, anon, authenticated;

-- Con qué RUC y en qué región estuvo cada persona del negocio, y entre qué
-- fechas: sus contratos cruzados con su historia de sucursales (G09). Lo
-- de antes de un cambio es lo que la sucursal tenía entonces; lo vigente,
-- la ficha (revisión de G14a, critic-1).
create or replace function public.staff_spans(p_tenant uuid)
returns table (employee_id uuid, legal_entity_id uuid, labor_region text, span_from date, span_to date)
language sql stable security definer
set search_path = public
as $$
  with seg as (
    select h.employee_id, h.legal_entity_id, h.labor_region,
           coalesce(lag(h.valid_until) over (partition by h.employee_id order by h.valid_until) + 1,
                    '-infinity'::date) as s_from,
           h.valid_until as s_to
      from public.employee_branch_history h
     where h.tenant_id = p_tenant
    union all
    select e.id, b.legal_entity_id, b.labor_region,
           coalesce((select max(h.valid_until) + 1 from public.employee_branch_history h where h.employee_id = e.id),
                    '-infinity'::date),
           'infinity'::date
      from public.employees e join public.branches b on b.id = e.branch_id
     where e.tenant_id = p_tenant
  )
  select seg.employee_id, seg.legal_entity_id, seg.labor_region,
         greatest(c.c_from, seg.s_from), least(c.c_to, seg.s_to)
    from seg cross join lateral public.employee_contracts(seg.employee_id) c
   where greatest(c.c_from, seg.s_from) <= least(c.c_to, seg.s_to);
$$;
revoke all on function public.staff_spans(uuid) from public, anon, authenticated;

-- ¿Este RUC tuvo personal en el periodo (y en esa región, si se pide)?
create or replace function public.entity_has_staff(p_entity uuid, p_from date, p_to date, p_region text default null)
returns boolean
language sql stable security definer
set search_path = public
as $$
  -- Los roles dicen qué RUC pagó cada mes (y la región, su ámbito), aunque
  -- la ficha cambie después; sin rol, la historia de cada persona.
  select exists (select 1 from public.payroll_slips s
                   join public.payroll_runs r on r.id = s.run_id
                   join public.branches b on b.id = s.branch_id
                  where r.tenant_id = (select le.tenant_id from public.legal_entities le where le.id = p_entity)
                    and r.period between date_trunc('month', p_from)::date and p_to
                    and public.slip_legal_entity(s.id) = p_entity
                    and (p_region is null
                         or coalesce(nullif(substr(s.snapshot->>'labor_scope', 4), ''), b.labor_region) = p_region))
      or exists (select 1
                   from public.staff_spans((select le.tenant_id from public.legal_entities le where le.id = p_entity)) x
                  where x.legal_entity_id = p_entity and (p_region is null or x.labor_region = p_region)
                    and x.span_from <= p_to and x.span_to >= p_from);
$$;
revoke all on function public.entity_has_staff(uuid, date, date, text) from public, anon, authenticated;

-- ¿Alguien del RUC (y de la región) acumula ese décimo en el periodo? Con
-- todos en mensual no hay un pago aparte (el décimo ya va en cada rol).
create or replace function public.entity_accumulates(p_entity uuid, p_which text, p_from date, p_to date,
                                                     p_region text default null)
returns boolean
language sql stable security definer
set search_path = public
as $$
  -- Lo provisionado en los roles de ese RUC (y región), aunque la persona
  -- haya pasado después a mensual o a otro RUC; sin rol, la ficha de quien
  -- estuvo en ese RUC en el periodo (critic-1).
  select exists (select 1 from public.payroll_slips s
                   join public.payroll_runs r on r.id = s.run_id
                   join public.branches b on b.id = s.branch_id
                   join public.payroll_lines l on l.slip_id = s.id
                  where r.tenant_id = (select le.tenant_id from public.legal_entities le where le.id = p_entity)
                    and r.period between date_trunc('month', p_from)::date and p_to
                    and public.slip_legal_entity(s.id) = p_entity
                    and (p_region is null
                         or coalesce(nullif(substr(s.snapshot->>'labor_scope', 4), ''), b.labor_region) = p_region)
                    and l.concept = p_which || '_provision')
      or exists (select 1
                   from public.staff_spans((select le.tenant_id from public.legal_entities le where le.id = p_entity)) x
                   join public.employee_payroll ep on ep.employee_id = x.employee_id
                  where x.legal_entity_id = p_entity and (p_region is null or x.labor_region = p_region)
                    and x.span_from <= p_to and x.span_to >= p_from
                    -- Quien tiene roles en el periodo lo dicen sus roles (hist-8).
                    and not exists (select 1 from public.payroll_slips s2 join public.payroll_runs r2 on r2.id = s2.run_id
                                     where s2.employee_id = x.employee_id
                                       and r2.period between date_trunc('month', p_from)::date and p_to)
                    and ((p_which = 'd13' and ep.d13_mode = 'accumulated')
                         or (p_which = 'd14' and ep.d14_mode = 'accumulated')));
$$;
revoke all on function public.entity_accumulates(uuid, text, date, date, text) from public, anon, authenticated;

-- Guarda una obligación: nueva, con sus fechas al día si sigue pendiente,
-- o de vuelta a pendiente si el sistema la había retirado y vuelve a
-- corresponder (critic-3). Lo hecho y lo que alguien marcó «no aplica» no
-- se tocan.
create or replace function public.compliance_upsert(p_kind text, p_entity uuid, p_region text,
                                                    p_employee uuid, p_dates jsonb)
returns uuid
language plpgsql security definer
set search_path = public
as $$
declare v_id uuid;
begin
  insert into public.compliance_obligations (kind, legal_entity_id, region, employee_id, period_start, period_end,
    opens_on, nominal_due_on, due_on, rule, event)
  values (p_kind, p_entity, p_region, p_employee, (p_dates->>'period_start')::date, (p_dates->>'period_end')::date,
    (p_dates->>'opens_on')::date, (p_dates->>'nominal_due_on')::date, (p_dates->>'due_on')::date, p_dates->'rule',
    coalesce(p_dates->'event', '{}'::jsonb))
  on conflict on constraint compliance_obligations_key do update
     set period_end = excluded.period_end, opens_on = excluded.opens_on,
         nominal_due_on = excluded.nominal_due_on, due_on = excluded.due_on, rule = excluded.rule,
         status = 'pending',
         note = case when compliance_obligations.auto_retired then null else compliance_obligations.note end,
         -- Mientras está pendiente, el evento se pone al día (hist-3).
         event = excluded.event,
         status_at = case when compliance_obligations.auto_retired then now()
                          else compliance_obligations.status_at end,
         auto_retired = false,
         updated_at = now()
   where (compliance_obligations.status = 'pending'
          and (compliance_obligations.due_on, compliance_obligations.nominal_due_on, compliance_obligations.rule,
               compliance_obligations.opens_on, compliance_obligations.period_end, compliance_obligations.event)
              is distinct from (excluded.due_on, excluded.nominal_due_on, excluded.rule, excluded.opens_on,
                                excluded.period_end, excluded.event))
      or (compliance_obligations.status = 'not_applicable' and compliance_obligations.auto_retired);
  select o.id into v_id from public.compliance_obligations o
   where o.tenant_id = public.current_tenant_id() and o.kind = p_kind and o.legal_entity_id = p_entity
     and o.period_start = (p_dates->>'period_start')::date and o.region is not distinct from p_region
     and o.employee_id is not distinct from p_employee;
  -- Una declaración calculada antes de que existiera su obligación queda
  -- ligada ahora (decl-6, ui-1).
  if p_employee is null then
    update public.compliance_filings f set obligation_id = v_id
     where f.tenant_id = public.current_tenant_id() and f.obligation_id is null and f.kind = p_kind
       and f.legal_entity_id = p_entity and f.period_start = (p_dates->>'period_start')::date
       and f.region is not distinct from p_region;
    -- Si ya se presentó, la obligación nace hecha con la presentación.
    update public.compliance_obligations o
       set status = 'done', done_on = f.filed_on, reference = f.filed_reference, receipt_id = f.receipt_id,
           note = format('Presentada con la declaración (versión %s).', f.version), status_at = now(), updated_at = now()
      from (select * from public.compliance_filings
             where obligation_id = v_id and status in ('filed', 'closed') order by version desc limit 1) f
     where o.id = v_id and o.status = 'pending';
  end if;
  return v_id;
end $$;
revoke all on function public.compliance_upsert(text, uuid, text, uuid, jsonb) from public, anon, authenticated;

-- Lo pendiente que ya no corresponde (dejó de haber personal, cambió la
-- fecha del evento o se canceló): se borra si nada lo respalda; si tiene un
-- comprobante (aunque esté subiendo o descartado: la clave foránea no deja
-- borrarlo) o una declaración, queda «no aplica» como retiro del sistema,
-- sin atraso ni avisos (fechas-10), y revive si vuelve a corresponder
-- (critic-3). Un aviso de cambio de sueldo no se borra nunca: solo nace
-- con el cambio (seg-1). Lo que está en los cuatro ojos (revisado o
-- aprobado) no se retira solo, como en compliance_set_status.
create or replace function public.compliance_retire(p_ids uuid[], p_note text)
returns void
language plpgsql security definer
set search_path = public
as $$
begin
  update public.compliance_obligations o
     set status = 'not_applicable', note = p_note, auto_retired = true, status_at = now(), status_by = null,
         updated_at = now()
   where o.id = any (p_ids) and o.status = 'pending'
     and not exists (select 1 from public.compliance_filings f
                      where f.obligation_id = o.id and f.status in ('reviewed', 'approved'))
     and (o.kind = 'iess_salary_change'
          or exists (select 1 from public.compliance_receipts r where r.obligation_id = o.id)
          or exists (select 1 from public.compliance_filings f where f.obligation_id = o.id));
  delete from public.compliance_obligations o
   where o.id = any (p_ids) and o.status = 'pending' and o.kind <> 'iess_salary_change'
     and not exists (select 1 from public.compliance_receipts r where r.obligation_id = o.id)
     and not exists (select 1 from public.compliance_filings f where f.obligation_id = o.id);
end $$;
revoke all on function public.compliance_retire(uuid[], text) from public, anon, authenticated;

-- Las obligaciones periódicas de los RUC que vencen entre dos fechas. Una
-- pendiente que ya no corresponde (cambió el régimen, dejó de haber
-- personal, cambió la fecha de inicio) se quita si no tiene comprobante ni
-- declaración; lo hecho o marcado «no aplica» no se toca nunca.
create or replace function public.compliance_sync(p_from date, p_to date)
returns int
language plpgsql security definer
set search_path = public
as $$
declare
  c_lookback_months  constant int := 8;
  c_max_span_days    constant int := 800;
  -- Lo más que un evento tarda en vencer (el registro en el SUT: un mes) y
  -- un margen: los eventos de ese lapso se vuelven a calcular.
  c_event_lookback   constant int := 62;
  v_start   date := public.compliance_start_on();
  v_from    date;
  v_le      record;
  v_kind    text;
  v_region  text;
  v_m       date;
  v_y       int;
  v_d       jsonb;
  v_keep    jsonb := '[]'::jsonb;
  v_count   int := 0;
  v_d13     int;
  v_d14     int;
  v_emp     uuid;
  v_o       record;
  v_ent     uuid;
  v_gone    uuid[];
begin
  if v_start is null or p_from is null or p_to is null then
    return 0;
  end if;
  v_from := greatest(p_from, v_start);
  if p_to < v_from or p_to - v_from > c_max_span_days then
    return 0;
  end if;
  for v_le in select le.id from public.legal_entities le
               where le.tenant_id = public.current_tenant_id() and le.ruc is not null loop
    -- Mensuales (y el 103 semestral del RIMPE que regía en el periodo).
    v_m := (date_trunc('month', v_from) - make_interval(months => c_lookback_months))::date;
    while v_m <= p_to loop
      foreach v_kind in array array['payroll_payment', 'iess_contributions', 'sri_withholding'] loop
        continue when v_kind = 'sri_withholding'
                      and (public.legal_entity_tax_profile(v_le.id, v_m)->>'regime') like 'rimpe%'
                      and extract(month from v_m) not in (1, 7);
        v_d := public.compliance_dates(v_kind, v_le.id, null, v_m);
        continue when (v_d->>'due_on')::date not between v_from and p_to;
        continue when not public.entity_has_staff(v_le.id, (v_d->>'period_start')::date, (v_d->>'period_end')::date);
        perform public.compliance_upsert(v_kind, v_le.id, null, null, v_d);
        v_keep := v_keep || jsonb_build_object('k', v_kind, 'e', v_le.id, 'p', v_d->>'period_start', 'r', null);
      end loop;
      v_m := (v_m + interval '1 month')::date;
    end loop;
    -- Anuales: desde el año anterior al inicio (lo que se presenta en enero
    -- del primer año), nunca antes.
    for v_y in greatest(extract(year from v_from)::int - 2, extract(year from v_start)::int - 1)
               .. extract(year from p_to)::int + 1 loop
      foreach v_kind in array array['sri_rdep', 'sri_107', 'sri_gp_collection', 'decimos_request',
                                    'profit_sharing_payment', 'mdt_profit_sharing_registration'] loop
        -- Las utilidades, si ese ejercicio llevaba contabilidad.
        continue when v_kind in ('profit_sharing_payment', 'mdt_profit_sharing_registration')
                      and not public.entity_keeps_books(v_le.id, v_y);
        v_d := public.compliance_dates(v_kind, v_le.id, null, make_date(v_y, 1, 1));
        continue when (v_d->>'due_on')::date not between v_from and p_to;
        -- Lo que vence al empezar el año (SRI-GP, pedido de décimos) pide
        -- personal ese día; lo demás, en el ejercicio (fechas-8).
        if v_kind in ('sri_gp_collection', 'decimos_request') then
          continue when not public.entity_has_staff(v_le.id, (v_d->>'due_on')::date, (v_d->>'due_on')::date);
        else
          continue when not public.entity_has_staff(v_le.id, (v_d->>'period_start')::date, (v_d->>'period_end')::date);
        end if;
        perform public.compliance_upsert(v_kind, v_le.id, null, null, v_d);
        v_keep := v_keep || jsonb_build_object('k', v_kind, 'e', v_le.id, 'p', v_d->>'period_start', 'r', null);
      end loop;
      -- Décimo tercero: de diciembre a noviembre (el mes de inicio es parámetro).
      v_d13 := public.legal_num('d13_period_start_month', make_date(v_y, 1, 1))::int;
      foreach v_kind in array array['d13_payment', 'mdt_d13_registration'] loop
        v_d := public.compliance_dates(v_kind, v_le.id, null, make_date(v_y - 1, v_d13, 1));
        continue when (v_d->>'due_on')::date not between v_from and p_to;
        continue when not public.entity_has_staff(v_le.id, (v_d->>'period_start')::date, (v_d->>'period_end')::date);
        -- El pago aparte, solo si alguien lo acumula.
        continue when v_kind = 'd13_payment'
                      and not public.entity_accumulates(v_le.id, 'd13', (v_d->>'period_start')::date,
                                                        (v_d->>'period_end')::date);
        perform public.compliance_upsert(v_kind, v_le.id, null, null, v_d);
        v_keep := v_keep || jsonb_build_object('k', v_kind, 'e', v_le.id, 'p', v_d->>'period_start', 'r', null);
      end loop;
      -- Décimo cuarto: por cada región con personal (también las que el RUC
      -- tuvo antes: la historia de sucursales).
      for v_region in select b.labor_region from public.branches b where b.legal_entity_id = v_le.id
                      union
                      select h.labor_region from public.employee_branch_history h
                       where h.legal_entity_id = v_le.id loop
        v_d14 := public.legal_num('d14_period_start_month', make_date(v_y, 1, 1), 'EC-' || v_region)::int;
        foreach v_kind in array array['d14_payment', 'mdt_d14_registration'] loop
          v_d := public.compliance_dates(v_kind, v_le.id, v_region, make_date(v_y - 1, v_d14, 1));
          continue when (v_d->>'due_on')::date not between v_from and p_to;
          continue when not public.entity_has_staff(v_le.id, (v_d->>'period_start')::date,
                                                    (v_d->>'period_end')::date, v_region);
          continue when v_kind = 'd14_payment'
                        and not public.entity_accumulates(v_le.id, 'd14', (v_d->>'period_start')::date,
                                                          (v_d->>'period_end')::date, v_region);
          perform public.compliance_upsert(v_kind, v_le.id, v_region, null, v_d);
          v_keep := v_keep || jsonb_build_object('k', v_kind, 'e', v_le.id, 'p', v_d->>'period_start', 'r', v_region);
        end loop;
      end loop;
    end loop;
    v_count := v_count + 1;
  end loop;

  select coalesce(array_agg(o.id), '{}') into v_gone
    from public.compliance_obligations o
   where o.tenant_id = public.current_tenant_id() and o.employee_id is null and o.status = 'pending'
     and o.due_on between v_from and p_to
     and not exists (select 1 from jsonb_array_elements(v_keep) k
                      where k->>'k' = o.kind and (k->>'e')::uuid = o.legal_entity_id
                        and (k->>'p')::date = o.period_start
                        and (k->>'r') is not distinct from o.region);
  perform public.compliance_retire(v_gone,
    'Ya no corresponde (sin personal en el periodo, o cambió la fecha de inicio): tenía un comprobante, por eso no se borra.');

  -- Los eventos de las personas de este lapso se vuelven a calcular: el RUC
  -- o la lista de feriados pudieron llegar después (fechas-3).
  for v_emp in
    select e.id from public.employees e
     where e.tenant_id = public.current_tenant_id()
       and (e.hired_on between v_from - c_event_lookback and p_to
            or e.terminated_on between v_from - c_event_lookback and p_to
            or exists (select 1 from public.employee_terminations t
                        where t.employee_id = e.id and t.status <> 'cancelled'
                          and t.terminated_on between v_from - c_event_lookback and p_to)
            -- Y quien cambió de sucursal en el lapso (hist-2).
            or exists (select 1 from public.employee_branch_history h
                        where h.employee_id = e.id and h.valid_until between v_from - c_event_lookback - 1 and p_to))
  loop
    perform public.compliance_employee_sync(v_emp);
  end loop;
  -- Y los avisos de cambio de sueldo: los pendientes, con sus fechas al
  -- día, y los que se retiraron al mover la fecha de inicio, si vuelven a
  -- vencer desde ella (seg-1).
  for v_o in
    select o.id, o.legal_entity_id, o.employee_id, o.period_start, o.event, o.status
      from public.compliance_obligations o
     where o.tenant_id = public.current_tenant_id() and o.kind = 'iess_salary_change'
       and (o.status = 'pending' or (o.status = 'not_applicable' and o.auto_retired))
       and o.due_on between v_from - c_event_lookback and p_to
  loop
    -- Salió antes de que rigiera el sueldo nuevo: no hay aviso (hist-10).
    if exists (select 1 from public.employees e where e.id = v_o.employee_id
                and e.terminated_on is not null and e.terminated_on <= v_o.period_start) then
      perform public.compliance_retire(array[v_o.id], 'Salió antes de que rigiera el sueldo nuevo.');
      continue;
    end if;
    v_ent := public.employee_entity_on(v_o.employee_id, v_o.period_start);
    v_d := public.compliance_dates('iess_salary_change', v_ent, null, v_o.period_start,
                                   public.holiday_scope(public.employee_branch_on(v_o.employee_id, v_o.period_start)));
    continue when v_d is null or (v_o.status <> 'pending' and (v_d->>'due_on')::date < v_start);
    -- Un traslado con fecha anterior lo pasa al RUC de ese día.
    if v_ent is distinct from v_o.legal_entity_id then
      perform public.compliance_retire(array[v_o.id], 'El aviso pasó al RUC de esa fecha (traslado).');
    end if;
    perform public.compliance_upsert('iess_salary_change', v_ent, null, v_o.employee_id,
                                     v_d || jsonb_build_object('event', v_o.event));
  end loop;
  return v_count;
end $$;
revoke all on function public.compliance_sync(date, date) from public, anon, authenticated;

-- El calendario reciente al día (lo que queda pendiente vive ahí): después
-- de cambiar el régimen, la contabilidad o su historia (hist-7).
create or replace function public.compliance_resync_recent()
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  c_back_days  constant int := 760;
  c_ahead_days constant int := 31;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_start date := public.compliance_start_on();
begin
  if v_start is null then
    return;
  end if;
  perform public.compliance_sync(greatest(v_start, v_today - c_back_days), v_today + c_ahead_days);
end $$;
revoke all on function public.compliance_resync_recent() from public, anon, authenticated;

-- Las obligaciones de los eventos de una persona: cada ingreso (aviso de
-- entrada y registro en el SUT; el vigente, también el pedido de
-- décimos), cada salida (aviso de salida, acta de finiquito y pagar o
-- consignar la liquidación, critic-5) y cada traslado a otro RUC dentro de
-- un contrato (salida de uno y entrada al otro, critic-1). El RUC y los
-- feriados de cada evento son los de esa fecha (la historia de
-- sucursales), no los de hoy. Si el evento cambia o se cancela, la
-- pendiente se ajusta o se retira; si vuelve, revive (critic-3).
create or replace function public.compliance_employee_sync(p_employee uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  c_entry_kinds    constant text[] := array['iess_entry', 'mdt_worker_registration', 'decimos_request_hire'];
  c_exit_kinds     constant text[] := array['iess_exit', 'mdt_finiquito', 'liquidation_payment'];
  -- Un traslado a otro RUC: aviso de salida en uno, y de entrada y registro
  -- en el SUT en el otro (PROBABLE, pregunta 42 de docs/25 §8).
  c_transfer_in    constant text[] := array['iess_entry', 'mdt_worker_registration'];
  c_transfer_out   constant text[] := array['iess_exit'];
  v_start  date := public.compliance_start_on();
  v_e      public.employees%rowtype;
  v_p      public.employee_payroll%rowtype;
  v_kind   text;
  v_keep   text[] := '{}';
  v_ev     record;
  v_d      jsonb;
  v_done   date;
  v_hire   boolean;
  v_gone   uuid[];
begin
  if v_start is null then
    return;
  end if;
  select * into v_e from public.employees where id = p_employee;
  if v_e.id is null then
    return;
  end if;
  select * into v_p from public.employee_payroll where employee_id = p_employee;
  for v_ev in
    select x.what, x.on_date, x.transfer, x.termination_id,
           coalesce(x.entity, public.employee_entity_on(v_e.id, x.on_date)) as entity,
           t.cause, t.status as t_status, t.paid_on,
           public.holiday_scope(public.employee_branch_on(v_e.id, x.on_date)) as scope
      from (
        -- El ingreso vigente.
        select 'entry'::text as what, v_e.hired_on as on_date, false as transfer, null::uuid as termination_id,
               null::uuid as entity
        union all
        -- Cada salida que no se canceló (la vigente y las de contratos
        -- anteriores: reingresar no borra lo que se debe, fechas-2), con el RUC
        -- con que se liquidó, y el ingreso de cada contrato anterior.
        select 'exit', t.terminated_on, false, t.id, public.employee_entity_on(v_e.id, t.terminated_on)
          from public.employee_terminations t
         where t.employee_id = v_e.id and t.status <> 'cancelled'
        union all
        select 'entry', (t.snapshot->>'hired_on')::date, false, null, null
          from public.employee_terminations t
         where t.employee_id = v_e.id and t.status <> 'cancelled' and t.snapshot ? 'hired_on'
        union all
        -- Una salida en la ficha sin su liquidación registrada.
        select 'exit', v_e.terminated_on, false, null, null
         where v_e.terminated_on is not null
           and not exists (select 1 from public.employee_terminations t
                            where t.employee_id = v_e.id and t.status <> 'cancelled'
                              and t.terminated_on = v_e.terminated_on)
        union all
        -- Los traslados a otro RUC dentro de un contrato.
        select tr.what, tr.on_date, true, null, tr.entity
          from (select h.valid_until, h.legal_entity_id as from_entity,
                       coalesce(lead(h.legal_entity_id) over (order by h.valid_until),
                                (select b.legal_entity_id from public.branches b where b.id = v_e.branch_id))
                         as to_entity
                  from public.employee_branch_history h
                 where h.employee_id = v_e.id) s
         cross join lateral (values ('exit', s.valid_until, s.from_entity),
                                    ('entry', s.valid_until + 1, s.to_entity)) tr(what, on_date, entity)
         where s.from_entity <> s.to_entity
           and exists (select 1 from public.employee_contracts(v_e.id) c
                        where s.valid_until >= c.c_from and s.valid_until < c.c_to)
      ) x
      left join public.employee_terminations t on t.id = x.termination_id
     where x.on_date is not null
  loop
    continue when (select ruc from public.legal_entities where id = v_ev.entity) is null;
    v_hire := v_ev.what = 'entry' and not v_ev.transfer and v_ev.on_date = v_e.hired_on;
    foreach v_kind in array case when v_ev.transfer and v_ev.what = 'entry' then c_transfer_in
                                 when v_ev.transfer then c_transfer_out
                                 when v_ev.what = 'entry' then c_entry_kinds
                                 else c_exit_kinds end loop
      -- Quien entra pide los décimos acumulados solo en su ingreso vigente.
      continue when v_kind = 'decimos_request_hire' and not v_hire;
      -- Pagar o consignar, solo si hay una liquidación registrada.
      continue when v_kind = 'liquidation_payment' and v_ev.termination_id is null;
      v_d := public.compliance_dates(v_kind, v_ev.entity, null, v_ev.on_date, v_ev.scope);
      -- La misma regla de las periódicas: cuenta lo que vence desde el inicio
      -- del calendario, aunque el evento sea anterior (fechas-4).
      continue when (v_d->>'due_on')::date < v_start;
      v_d := v_d || jsonb_build_object('event', jsonb_strip_nulls(jsonb_build_object(
        'on', v_ev.on_date, 'cause', case when v_ev.transfer then 'transfer' else v_ev.cause end,
        'base_salary', case when v_hire then v_p.base_salary end,
        'hours_per_week', case when v_hire then v_p.hours_per_week end,
        'contract_type', case when v_hire then v_p.contract_type end)));
      perform public.compliance_upsert(v_kind, v_ev.entity, null, p_employee, v_d);
      v_keep := v_keep || (v_kind || '@' || v_ev.on_date || '@' || v_ev.entity);
      -- Lo que la ficha (del ingreso vigente) o la liquidación pagada ya
      -- dicen que se hizo nace hecho con esa fecha (fechas-7, decl-7).
      v_done := case
        when v_hire then case v_kind when 'iess_entry' then v_p.iess_affiliated_on
                                     when 'mdt_worker_registration' then v_p.mdt_registered_on
                                     else case when v_p.decimos_request_on >= v_e.hired_on
                                               then v_p.decimos_request_on end end
        when v_kind = 'liquidation_payment' and v_ev.t_status = 'paid' then v_ev.paid_on
      end;
      if v_done is not null then
        update public.compliance_obligations
           set status = 'done', done_on = v_done, status_at = now(), updated_at = now(),
               note = case when v_kind = 'liquidation_payment' then 'Liquidación pagada (RRHH → Personal → salida).'
                           else 'Registrado en la ficha del empleado.' end
         where employee_id = p_employee and kind = v_kind and period_start = v_ev.on_date
           and legal_entity_id = v_ev.entity and status = 'pending';
      end if;
    end loop;
  end loop;
  select coalesce(array_agg(o.id), '{}') into v_gone
    from public.compliance_obligations o
   where o.employee_id = p_employee and o.status = 'pending'
     and o.kind = any (c_entry_kinds || c_exit_kinds)
     and not ((o.kind || '@' || o.period_start || '@' || o.legal_entity_id) = any (v_keep));
  perform public.compliance_retire(v_gone,
    'El evento se canceló o cambió de fecha: tenía un comprobante, por eso no se borra.');
end $$;
revoke all on function public.compliance_employee_sync(uuid) from public, anon, authenticated;

create or replace function public.compliance_employees_trigger()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  -- Corregir la fecha de ingreso de alguien activo (no un reingreso) mueve
  -- sus obligaciones de ingreso, hechas o no, en vez de duplicarlas.
  if tg_op = 'UPDATE' and new.hired_on is distinct from old.hired_on
     and old.terminated_on is null and new.terminated_on is null then
    update public.compliance_obligations o
       set period_start = new.hired_on, period_end = new.hired_on, updated_at = now()
     where o.employee_id = new.id and o.period_start = old.hired_on
       and o.kind in ('iess_entry', 'mdt_worker_registration', 'decimos_request_hire')
       and not exists (select 1 from public.compliance_obligations o2
                        where o2.employee_id = new.id and o2.kind = o.kind and o2.period_start = new.hired_on);
  end if;
  perform public.compliance_employee_sync(new.id);
  return null;
end $$;
revoke all on function public.compliance_employees_trigger() from public, anon, authenticated;
drop trigger if exists trg_compliance_employees on public.employees;
create trigger trg_compliance_employees
  after insert or update of hired_on, terminated_on, branch_id, status on public.employees
  for each row execute function public.compliance_employees_trigger();

-- Pagar la liquidación marca hecha «pagar o consignar»; cancelar la salida
-- la retira (la ficha vuelve con su propio trigger). Critic-5.
create or replace function public.compliance_terminations_trigger()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  perform public.compliance_employee_sync(new.employee_id);
  return null;
end $$;
revoke all on function public.compliance_terminations_trigger() from public, anon, authenticated;
drop trigger if exists trg_compliance_terminations on public.employee_terminations;
create trigger trg_compliance_terminations
  after update of status, paid_on on public.employee_terminations
  for each row when (new.status is distinct from old.status or new.paid_on is distinct from old.paid_on)
  execute function public.compliance_terminations_trigger();

-- Una sucursal que pasa a otro RUC o cambia de región: los avisos de quien
-- trabaja en ella se recalculan (después del trigger de G09 que guarda la
-- historia: los triggers corren por nombre; hist-2).
create or replace function public.compliance_branches_trigger()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if new.legal_entity_id is distinct from old.legal_entity_id or new.labor_region is distinct from old.labor_region then
    perform public.compliance_employee_sync(e.id) from public.employees e where e.branch_id = new.id;
  end if;
  return null;
end $$;
revoke all on function public.compliance_branches_trigger() from public, anon, authenticated;
drop trigger if exists trg_compliance_branches on public.branches;
create trigger trg_compliance_branches
  after update of legal_entity_id, labor_region on public.branches
  for each row execute function public.compliance_branches_trigger();

-- La ficha y el calendario dicen lo mismo: una fecha de aviso de entrada o
-- de registro en el SUT puesta en la ficha marca hecha la obligación; un
-- cambio de sueldo crea el aviso al IESS (3 días término).
create or replace function public.compliance_payroll_trigger()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
  v_start  date := public.compliance_start_on();
  v_e      public.employees%rowtype;
  v_entity uuid;
  v_kind   text;
  v_on     date;
  v_d      jsonb;
begin
  if v_start is null then
    return null;
  end if;
  select * into v_e from public.employees where id = new.employee_id;
  foreach v_kind in array array['iess_entry', 'mdt_worker_registration'] loop
    v_on := case v_kind when 'iess_entry' then new.iess_affiliated_on else new.mdt_registered_on end;
    continue when v_on is null;
    continue when tg_op = 'UPDATE' and v_on is not distinct from
      (case v_kind when 'iess_entry' then old.iess_affiliated_on else old.mdt_registered_on end);
    update public.compliance_obligations
       set status = 'done', done_on = v_on, note = 'Registrado en la ficha del empleado.',
           status_at = now(), status_by = auth.uid(), updated_at = now()
     where employee_id = new.employee_id and kind = v_kind and status = 'pending'
       and period_start = v_e.hired_on;
  end loop;
  -- Desde que rige el sueldo nuevo (no antes del ingreso).
  v_on := greatest(coalesce(new.salary_since, v_today), v_e.hired_on);
  -- El RUC y los feriados de ese día (la historia de sucursales).
  v_entity := public.employee_entity_on(new.employee_id, v_on);
  if exists (select 1 from public.compliance_obligations o
              where o.employee_id = new.employee_id and o.kind = 'iess_salary_change' and o.period_start = v_on
                and o.status = 'done') then
    v_on := greatest(v_today, v_on + 1);
    v_entity := public.employee_entity_on(new.employee_id, v_on);
  end if;
  if tg_op = 'UPDATE' and new.base_salary is distinct from old.base_salary and v_on > v_e.hired_on
     and (v_e.terminated_on is null or v_e.terminated_on > v_on)
     and (select ruc from public.legal_entities where id = v_entity) is not null then
    v_d := public.compliance_dates('iess_salary_change', v_entity, null, v_on,
                                   public.holiday_scope(public.employee_branch_on(new.employee_id, v_on)));
    if (v_d->>'due_on')::date >= v_start then
      perform public.compliance_upsert('iess_salary_change', v_entity, null, new.employee_id,
        v_d || jsonb_build_object('event', jsonb_build_object('on', v_on, 'base_salary', new.base_salary,
          'previous_salary', coalesce((select (o.event->>'previous_salary')::numeric
                                         from public.compliance_obligations o
                                        where o.employee_id = new.employee_id and o.kind = 'iess_salary_change'
                                          and o.period_start = v_on and o.status = 'pending'), old.base_salary))));
    end if;
  end if;
  return null;
end $$;
revoke all on function public.compliance_payroll_trigger() from public, anon, authenticated;
drop trigger if exists trg_compliance_payroll on public.employee_payroll;
create trigger trg_compliance_payroll
  after insert or update of base_salary, iess_affiliated_on, mdt_registered_on on public.employee_payroll
  for each row execute function public.compliance_payroll_trigger();

-- ---------------------------------------------------------------------
-- 8) Quién entra: nómina (RRHH o contabilidad) para todo el negocio, los
--    módulos de RRHH y de declaraciones encendidos y la confidencialidad
-- ---------------------------------------------------------------------
create or replace function public.compliance_guard(p_perms text[])
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if not exists (select 1 from unnest(p_perms) k where public.has_tenant_permission(k)) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para las declaraciones.');
  end if;
  if not public.is_module_enabled('module_rrhh') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El módulo de RRHH está apagado (Configuración → Módulos).');
  end if;
  if not public.is_module_enabled('module_declaraciones') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El módulo de declaraciones está apagado (Configuración → Módulos).');
  end if;
  if not public.has_confidentiality() then
    return jsonb_build_object('ok', false, 'error', 'confidentiality_required',
      'message', 'Primero acepta el acuerdo de confidencialidad (LOPDP art. 47.10).');
  end if;
  return null;
end $$;
revoke all on function public.compliance_guard(text[]) from public, anon, authenticated;

-- Los umbrales de los avisos (días antes del vencimiento): una sola fuente
-- para la pantalla y los correos.
create or replace function public.compliance_reminder_thresholds()
returns int[]
language sql immutable
set search_path = ''
as $$
  select array[7, 3, 1];
$$;
revoke all on function public.compliance_reminder_thresholds() from public, anon, authenticated;

-- El umbral en que está una obligación pendiente (null si falta más).
create or replace function public.compliance_threshold(p_days_left int)
returns int
language sql immutable
set search_path = public
as $$
  select min(t) from unnest(public.compliance_reminder_thresholds()) t where p_days_left between 0 and t;
$$;
revoke all on function public.compliance_threshold(int) from public, anon, authenticated;

-- Una obligación para la pantalla (sin datos sensibles: solo el nombre de
-- la persona de un evento). El sueldo y la causa de un aviso van solo en
-- la hoja de datos, que deja huella (critic-6).
create or replace function public.compliance_obligation_json(p_id uuid)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object(
    'id', o.id, 'kind', o.kind, 'authority', k.authority, 'receipt_required', k.receipt = 'required',
    'has_filing', k.has_filing, 'legal_basis', k.legal_basis,
    'legal_entity_id', o.legal_entity_id, 'legal_name', le.legal_name, 'region', o.region,
    'employee_id', o.employee_id,
    'employee_name', case when e.id is not null then e.first_names || ' ' || e.last_names end,
    'period_start', o.period_start, 'period_end', o.period_end, 'opens_on', o.opens_on,
    'nominal_due_on', o.nominal_due_on, 'due_on', o.due_on, 'rule', o.rule,
    'status', o.status, 'done_on', o.done_on, 'reference', o.reference, 'note', o.note,
    'days_left', o.due_on - (now() at time zone 'America/Guayaquil')::date,
    'threshold', case when o.status = 'pending'
                      then public.compliance_threshold(o.due_on - (now() at time zone 'America/Guayaquil')::date) end,
    'overdue', o.status = 'pending' and o.due_on < (now() at time zone 'America/Guayaquil')::date,
    'receipt', (select jsonb_build_object('id', r.id, 'status', r.status, 'file_name', r.file_name)
                  from public.compliance_receipts r where r.id = o.receipt_id),
    'receipts', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'status', r.status, 'file_name', r.file_name,
                                                               'uploaded_at', r.uploaded_at,
                                                               'can_discard', r.used_at is null and o.status = 'pending')
                                          order by r.uploaded_at)
                            from public.compliance_receipts r
                           where r.obligation_id = o.id and r.status in ('pending_scan', 'clean')), '[]'::jsonb),
    'filing', (select jsonb_build_object('id', f.id, 'status', f.status, 'version', f.version)
                 from public.compliance_filings f where f.obligation_id = o.id
                order by f.version desc limit 1),
    'auto_retired', o.auto_retired)
    from public.compliance_obligations o
    join public.compliance_kinds k on k.code = o.kind
    join public.legal_entities le on le.id = o.legal_entity_id
    left join public.employees e on e.id = o.employee_id
   where o.id = p_id;
$$;
revoke all on function public.compliance_obligation_json(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 9) Lecturas: el resumen y el calendario
-- ---------------------------------------------------------------------
create or replace function public.compliance_overview()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.compliance_guard(array['payroll.review', 'payroll.approve']);
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  -- Los ejercicios con su régimen para la pantalla (el 103 semestral).
  c_tax_years_back constant int := 3;
begin
  if v_guard is not null then return v_guard; end if;
  return jsonb_build_object('ok', true,
    'today', v_today,
    'can_review', public.has_tenant_permission('payroll.review'),
    'can_approve', public.has_tenant_permission('payroll.approve'),
    'is_owner', public.is_admin(),
    'thresholds', to_jsonb(public.compliance_reminder_thresholds()),
    'settings', coalesce((select jsonb_build_object('start_on', s.start_on, 'email_reminders', s.email_reminders,
                                                    'last_reminder_at', s.last_reminder_at,
                                                    'last_reminder_ok', s.last_reminder_ok,
                                                    'last_reminder_note', s.last_reminder_note)
                            from public.compliance_settings s where s.tenant_id = public.current_tenant_id()),
                         jsonb_build_object('start_on', null, 'email_reminders', false)),
    -- ¿Hay un correo configurado en Integraciones? (sin él no sale ningún aviso)
    'mail_configured', exists (select 1 from public.integration_secrets i
                                where i.tenant_id = public.current_tenant_id() and i.provider = 'email'),
    'entities', coalesce((select jsonb_agg(jsonb_build_object(
        'id', le.id, 'legal_name', le.legal_name, 'ruc', le.ruc,
        'ninth_digit', case when le.ruc is not null then substr(le.ruc, 9, 1) end,
        'regime', coalesce(le.regime, 'general'), 'keeps_books', le.keeps_books,
        'special_taxpayer', exists (select 1 from public.sri_issuer_settings s
                                     where s.legal_entity_id = le.id and s.special_taxpayer is not null),
        'domicile_region', le.domicile_region, 'domicile_canton', le.domicile_canton,
        -- Las de hoy y las que tuvo antes (la historia; hist-12).
        'regions', coalesce((select jsonb_agg(distinct x.r) from (
                               select b.labor_region as r from public.branches b where b.legal_entity_id = le.id
                               union select h.labor_region from public.employee_branch_history h
                                      where h.legal_entity_id = le.id) x), '[]'::jsonb),
        -- La historia del régimen (critic-2) y el de los últimos ejercicios:
        -- el 103 se rotula con el del periodo (critic-7).
        'tax_history', coalesce((select jsonb_agg(jsonb_build_object(
                           'until_year', extract(year from h.valid_until)::int,
                           'regime', coalesce(h.regime, 'general'), 'keeps_books', coalesce(h.keeps_books, false))
                           order by h.valid_until)
                         from public.legal_entity_tax_history h where h.legal_entity_id = le.id), '[]'::jsonb),
        'tax_years', (select jsonb_object_agg(y::text, public.legal_entity_tax_profile(le.id, make_date(y, 12, 31)))
                        from generate_series(extract(year from v_today)::int - c_tax_years_back,
                                             extract(year from v_today)::int) y))
        order by le.is_default desc, le.legal_name)
      from public.legal_entities le where le.tenant_id = public.current_tenant_id()), '[]'::jsonb),
    'kinds', coalesce((select jsonb_agg(jsonb_build_object('code', k.code, 'authority', k.authority,
        'recurrence', k.recurrence, 'receipt_required', k.receipt = 'required', 'has_filing', k.has_filing,
        'legal_basis', k.legal_basis) order by k.sort_order) from public.compliance_kinds k), '[]'::jsonb),
    'counts', jsonb_build_object(
      'overdue', (select count(*) from public.compliance_obligations o
                   where o.tenant_id = public.current_tenant_id() and o.status = 'pending' and o.due_on < v_today),
      'soon', (select count(*) from public.compliance_obligations o
                where o.tenant_id = public.current_tenant_id() and o.status = 'pending'
                  and public.compliance_threshold(o.due_on - v_today) is not null)));
end $$;
revoke all on function public.compliance_overview() from public, anon;
grant execute on function public.compliance_overview() to authenticated;

-- El calendario entre dos fechas (o de un año), con lo atrasado aparte. Lo
-- genera al día antes de leer (por eso no es «stable»).
create or replace function public.compliance_calendar(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_days constant int := 400;
  v_guard jsonb := public.compliance_guard(array['payroll.review', 'payroll.approve']);
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_year  int := public.try_int(p->>'year');
  v_from  date := public.try_date(p->>'from');
  v_to    date := public.try_date(p->>'to');
  v_ent   uuid := public.try_uuid(p->>'legal_entity_id');
begin
  if v_guard is not null then return v_guard; end if;
  if v_year is not null then
    if v_year not between 2016 and 2100 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige un año válido.');
    end if;
    v_from := make_date(v_year, 1, 1);
    v_to := make_date(v_year, 12, 31);
  end if;
  if v_from is null or v_to is null or v_to < v_from or v_to - v_from > c_max_days then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige un rango de fechas de hasta un año.');
  end if;
  if public.compliance_start_on() is null then
    return jsonb_build_object('ok', true, 'needs_start', true, 'items', '[]'::jsonb, 'overdue', '[]'::jsonb);
  end if;
  perform public.compliance_sync(v_from, v_to);
  -- Lo de hoy también, para que lo atrasado y lo próximo estén al día.
  perform public.compliance_sync(v_today - 31, v_today + 31);
  return jsonb_build_object('ok', true, 'needs_start', false, 'from', v_from, 'to', v_to,
    'items', coalesce((select jsonb_agg(public.compliance_obligation_json(o.id) order by o.due_on, k.sort_order, o.id)
                         from public.compliance_obligations o join public.compliance_kinds k on k.code = o.kind
                        where o.tenant_id = public.current_tenant_id() and o.due_on between v_from and v_to
                          and (v_ent is null or o.legal_entity_id = v_ent)), '[]'::jsonb),
    'overdue', coalesce((select jsonb_agg(public.compliance_obligation_json(o.id) order by o.due_on, k.sort_order, o.id)
                           from public.compliance_obligations o join public.compliance_kinds k on k.code = o.kind
                          where o.tenant_id = public.current_tenant_id() and o.status = 'pending'
                            and o.due_on < v_today and (v_ent is null or o.legal_entity_id = v_ent)), '[]'::jsonb));
end $$;
revoke all on function public.compliance_calendar(jsonb) from public, anon;
grant execute on function public.compliance_calendar(jsonb) to authenticated;

create or replace function public.compliance_obligation_detail(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.compliance_guard(array['payroll.review', 'payroll.approve']);
  v_id    uuid := public.try_uuid(p->>'id');
begin
  if v_guard is not null then return v_guard; end if;
  if not exists (select 1 from public.compliance_obligations where id = v_id and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa obligación no existe.');
  end if;
  return jsonb_build_object('ok', true, 'obligation', public.compliance_obligation_json(v_id));
end $$;
revoke all on function public.compliance_obligation_detail(jsonb) from public, anon;
grant execute on function public.compliance_obligation_detail(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 10) «Hecho», «no aplica» y «reabrir»
-- ---------------------------------------------------------------------
create or replace function public.compliance_mark_done(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- Un aviso puede adelantarse un poco a su evento (el aviso de entrada se
  -- puede hacer antes del primer día); más, no.
  c_event_back_days constant int := 60;
  c_note_min        constant int := 5;
  v_guard   jsonb := public.compliance_guard(array['payroll.review', 'payroll.approve']);
  v_today   date := (now() at time zone 'America/Guayaquil')::date;
  v_o       public.compliance_obligations%rowtype;
  v_kind    public.compliance_kinds%rowtype;
  v_on      date := coalesce(public.try_date(p->>'done_on'), (now() at time zone 'America/Guayaquil')::date);
  v_ref     text := nullif(btrim(coalesce(p->>'reference', '')), '');
  v_note    text := nullif(btrim(coalesce(p->>'note', '')), '');
  v_receipt uuid := public.try_uuid(p->>'receipt_id');
  v_rstatus text;
  v_min     date;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_o from public.compliance_obligations
   where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id() for update;
  if v_o.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa obligación no existe.');
  end if;
  if v_o.employee_id is not null and public.is_own_employee(v_o.employee_id) then
    return public.own_employee_refusal();
  end if;
  if v_o.status <> 'pending' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ya está marcada: reábrela primero.');
  end if;
  select * into v_kind from public.compliance_kinds where code = v_o.kind;
  -- Lo que tiene declaración pasa por los cuatro ojos: se da por hecho al
  -- marcarla presentada. Presentada por fuera del sistema, lo dice
  -- contabilidad con una nota (decl-5).
  if v_kind.has_filing and not (public.has_tenant_permission('payroll.approve')
                                and char_length(coalesce(v_note, '')) >= c_note_min) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esta obligación se da por hecha al marcar presentada su declaración (cuatro ojos). Si se presentó por fuera del sistema, contabilidad la marca con una nota que lo explique.');
  end if;
  -- La fecha según el tipo (fechas-11): desde que abre la ventana del
  -- ministerio; lo que declara un periodo, después de que termina; lo demás,
  -- desde su periodo (un aviso, con un margen antes del evento).
  v_min := case when v_o.opens_on is not null then v_o.opens_on
                when v_o.kind in ('sri_withholding', 'iess_contributions', 'sri_rdep', 'sri_107') then v_o.period_end + 1
                when v_kind.recurrence = 'event' then v_o.period_start - c_event_back_days
                else v_o.period_start end;
  if v_on > v_today or v_on < v_min then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('La fecha en que se hizo va desde el %s y no puede ser futura.', to_char(v_min, 'DD/MM/YYYY')));
  end if;
  if v_ref is not null and char_length(v_ref) not between 3 and 120 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La referencia va de 3 a 120 caracteres.');
  end if;
  if v_note is not null and char_length(v_note) > 500 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La nota va hasta 500 caracteres.');
  end if;
  if v_receipt is not null then
    -- El comprobante bloqueado: nadie lo descarta mientras se marca (decl-12).
    select r.status into v_rstatus from public.compliance_receipts r
     where r.id = v_receipt and r.obligation_id = v_o.id for share;
    if v_rstatus is null or v_rstatus not in ('pending_scan', 'clean') then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Ese comprobante no es de esta obligación.');
    end if;
  end if;
  if v_kind.receipt = 'required' and v_receipt is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Esta obligación se marca hecha con su comprobante: súbelo primero.');
  end if;
  update public.compliance_obligations set status = 'done', done_on = v_on, reference = v_ref, note = v_note,
         receipt_id = v_receipt, status_at = now(), status_by = auth.uid(), updated_at = now()
   where id = v_o.id;
  if v_receipt is not null then
    update public.compliance_receipts set used_at = coalesce(used_at, now()) where id = v_receipt;
  end if;
  -- La ficha dice lo mismo que el calendario (del ingreso vigente), sin
  -- pisar una fecha que ya tenga y sin volver vieja la nómina (decl-7, decl-9).
  if v_o.kind in ('iess_entry', 'mdt_worker_registration')
     and v_o.period_start = (select hired_on from public.employees where id = v_o.employee_id) then
    update public.employee_payroll
       set iess_affiliated_on = case when v_o.kind = 'iess_entry' then coalesce(iess_affiliated_on, v_on)
                                     else iess_affiliated_on end,
           mdt_registered_on = case when v_o.kind = 'mdt_worker_registration' then coalesce(mdt_registered_on, v_on)
                                    else mdt_registered_on end
     where employee_id = v_o.employee_id;
  end if;
  perform public.log_audit('payroll.compliance.done', 'compliance_obligation', v_o.id::text,
    jsonb_build_object('kind', v_o.kind, 'period_start', v_o.period_start, 'done_on', v_on,
                       'receipt', v_receipt is not null, 'outside_filing', v_kind.has_filing));
  return jsonb_build_object('ok', true, 'obligation', public.compliance_obligation_json(v_o.id));
end $$;
revoke all on function public.compliance_mark_done(jsonb) from public, anon;
grant execute on function public.compliance_mark_done(jsonb) to authenticated;

-- «No aplica» (con motivo) y «reabrir» (con motivo): la historia queda en
-- la bitácora; reabrir no cambia las fechas de la ficha.
create or replace function public.compliance_set_status(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.compliance_guard(array['payroll.review', 'payroll.approve']);
  v_o      public.compliance_obligations%rowtype;
  v_action text := p->>'action';
  v_reason text := btrim(coalesce(p->>'reason', ''));
begin
  if v_guard is not null then return v_guard; end if;
  if v_action is null or v_action not in ('not_applicable', 'reopen') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Acción no válida.');
  end if;
  select * into v_o from public.compliance_obligations
   where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id() for update;
  if v_o.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa obligación no existe.');
  end if;
  if v_o.employee_id is not null and public.is_own_employee(v_o.employee_id) then
    return public.own_employee_refusal();
  end if;
  if char_length(v_reason) not between 5 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe el motivo (de 5 a 300 caracteres).');
  end if;
  if exists (select 1 from public.compliance_filings f where f.obligation_id = v_o.id and f.status in ('filed', 'closed'))
     or (v_action = 'not_applicable'
         and exists (select 1 from public.compliance_filings f where f.obligation_id = v_o.id
                                                                 and f.status in ('reviewed', 'approved'))) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Su declaración ya está en revisión o presentada: si hay que cambiar algo, devuélvela o corrígela.');
  end if;
  if v_action = 'not_applicable' then
    if v_o.status <> 'pending' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo una pendiente se marca «no aplica».');
    end if;
    update public.compliance_obligations set status = 'not_applicable', note = v_reason, auto_retired = false,
           status_at = now(), status_by = auth.uid(), updated_at = now()
     where id = v_o.id;
  else
    if v_o.status = 'pending' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa obligación ya está pendiente.');
    end if;
    update public.compliance_obligations set status = 'pending', done_on = null, reference = null, note = null,
           receipt_id = null, auto_retired = false, status_at = now(), status_by = auth.uid(), updated_at = now()
     where id = v_o.id;
  end if;
  perform public.log_audit('payroll.compliance.' || v_action, 'compliance_obligation', v_o.id::text,
    jsonb_build_object('kind', v_o.kind, 'period_start', v_o.period_start, 'from', v_o.status, 'reason', v_reason));
  return jsonb_build_object('ok', true, 'obligation', public.compliance_obligation_json(v_o.id));
end $$;
revoke all on function public.compliance_set_status(jsonb) from public, anon;
grant execute on function public.compliance_set_status(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 11) Ajustes: desde cuándo, los correos y el domicilio de cada RUC
-- ---------------------------------------------------------------------
create or replace function public.save_compliance_settings(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- Lo de G07 rige desde 2016: el calendario mira hasta dos años atrás.
  c_first_year constant int := 2018;
  -- Los eventos que pueden vencer desde la fecha de inicio (el SUT: un mes).
  c_event_lookback constant int := 62;
  -- Lo de hoy, como el job diario (compliance_daily).
  c_sync_back_days  constant int := 31;
  c_sync_ahead_days constant int := 400;
  -- La bitácora guarda la cantidad y los primeros ids (su detalle tiene un
  -- tope de tamaño).
  c_audit_ids constant int := 20;
  v_guard jsonb := public.compliance_guard(array['payroll.approve']);
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_start date;
  v_mail  boolean;
  v_old   date;
  v_gone  uuid[];
begin
  if v_guard is not null then return v_guard; end if;
  v_start := public.try_date(p->>'start_on');
  v_old := public.compliance_start_on();
  -- Un valor que no es sí o no se dice, no revienta (seg-7).
  if coalesce(p->>'email_reminders', 'false') not in ('true', 'false') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Los correos de aviso van con sí o no.');
  end if;
  v_mail := coalesce(p->>'email_reminders', 'false') = 'true';
  -- Desde una fecha que ya pasó (D36): una futura borraría lo pendiente y
  -- apagaría los avisos (seg-1).
  if v_start is null or extract(year from v_start) < c_first_year or v_start > v_today then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Elige desde qué fecha el sistema lleva el calendario (desde %s y hasta hoy).', c_first_year));
  end if;
  -- Adelantarla deja fuera lo que el sistema ya llevaba: solo el dueño.
  if v_old is not null and v_start > v_old and not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Adelantar la fecha de inicio quita del calendario lo pendiente de antes: lo hace el dueño.');
  end if;
  -- Lo pendiente de antes de la nueva fecha ya no se lleva aquí (lo hecho
  -- se conserva; lo que tiene comprobante o declaración queda «no aplica»).
  -- Si eso quita algo, se confirma primero diciendo cuánto (seg-1).
  select coalesce(array_agg(o.id), '{}') into v_gone from public.compliance_obligations o
   where o.tenant_id = public.current_tenant_id() and o.status = 'pending' and o.due_on < v_start;
  if cardinality(v_gone) > 0 and coalesce(p->>'confirm', 'false') <> 'true' then
    return jsonb_build_object('ok', false, 'error', 'needs_confirmation', 'pending', cardinality(v_gone),
      'message', format('Con esa fecha salen del calendario %s obligaciones pendientes (%s ya vencidas). Confirma para seguir.',
                        cardinality(v_gone),
                        (select count(*) from public.compliance_obligations o
                          where o.id = any (v_gone) and o.due_on < v_today)));
  end if;
  insert into public.compliance_settings (tenant_id, start_on, email_reminders, updated_at, updated_by)
  values (public.current_tenant_id(), v_start, v_mail, now(), auth.uid())
  on conflict (tenant_id) do update set start_on = excluded.start_on, email_reminders = excluded.email_reminders,
    updated_at = now(), updated_by = auth.uid();
  perform public.compliance_retire(v_gone, 'Quedó antes de la fecha de inicio del calendario.');
  -- Lo de la ley desde la nueva fecha, ya (el calendario no espera al día
  -- siguiente), y los eventos que vencen desde ella.
  perform public.compliance_sync(greatest(v_start, v_today - c_sync_back_days), v_today + c_sync_ahead_days);
  perform public.compliance_employee_sync(e.id) from public.employees e
   where e.tenant_id = public.current_tenant_id()
     and (e.hired_on >= v_start - c_event_lookback or e.terminated_on >= v_start - c_event_lookback
          or exists (select 1 from public.employee_branch_history h
                      where h.employee_id = e.id and h.valid_until >= v_start - c_event_lookback - 1));
  perform public.log_audit('payroll.compliance.settings', 'compliance_settings', public.current_tenant_id()::text,
    jsonb_build_object('start_on', v_start, 'previous_start_on', v_old, 'email_reminders', v_mail,
                       'removed', cardinality(v_gone), 'removed_ids', to_jsonb(v_gone[1:c_audit_ids]),
                       'removed_ids_truncated', cardinality(v_gone) > c_audit_ids));
  return jsonb_build_object('ok', true, 'removed', cardinality(v_gone));
end $$;
revoke all on function public.save_compliance_settings(jsonb) from public, anon;
grant execute on function public.save_compliance_settings(jsonb) to authenticated;

create or replace function public.save_compliance_entity(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.compliance_guard(array['payroll.approve']);
  v_id     uuid := public.try_uuid(p->>'legal_entity_id');
  v_region text := p->>'domicile_region';
  v_canton text := nullif(lower(btrim(coalesce(p->>'domicile_canton', ''))), '');
begin
  if v_guard is not null then return v_guard; end if;
  if not exists (select 1 from public.legal_entities where id = v_id and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese RUC no existe.');
  end if;
  if v_region is null or v_region not in ('sierra', 'amazonia', 'costa', 'insular') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige la región del domicilio tributario.');
  end if;
  if v_canton is not null and v_canton !~ '^[a-z_]{2,40}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El cantón va en minúsculas, sin tildes ni espacios (por ejemplo, quito).');
  end if;
  update public.legal_entities set domicile_region = v_region, domicile_canton = v_canton, updated_at = now()
   where id = v_id;
  perform public.log_audit('payroll.compliance.domicile', 'legal_entity', v_id::text,
    jsonb_build_object('region', v_region, 'canton', v_canton));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.save_compliance_entity(jsonb) from public, anon;
grant execute on function public.save_compliance_entity(jsonb) to authenticated;

-- El dueño corrige la historia del régimen de un RUC: «hasta el ejercicio
-- AAAA rigió tal régimen y contabilidad», o quita ese tramo; con motivo y
-- en la bitácora (revisión de G14a, critic-2). El ejercicio en curso lo
-- dice la ficha del RUC (Gerencia → Sucursales). Lo hecho y lo presentado
-- no cambian; lo pendiente de esos ejercicios se recalcula.
create or replace function public.save_entity_tax_history(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_first_year constant int := 2016;
  c_reason_min constant int := 5;
  c_reason_max constant int := 300;
  v_year_now int := extract(year from (now() at time zone 'America/Guayaquil'))::int;
  v_le       public.legal_entities%rowtype;
  v_year     int := public.try_int(p->>'until_year');
  v_regime   text := coalesce(nullif(p->>'regime', ''), 'general');
  v_reason   text := btrim(coalesce(p->>'reason', ''));
  v_delete   boolean := coalesce(p->>'delete', 'false') = 'true';
  v_old      jsonb;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'La historia del régimen la corrige el dueño.');
  end if;
  select * into v_le from public.legal_entities
   where id = public.try_uuid(p->>'legal_entity_id') and tenant_id = public.current_tenant_id();
  if v_le.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese RUC no existe.');
  end if;
  if v_year is null or v_year < c_first_year or v_year >= v_year_now then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Elige un ejercicio de %s a %s (el de este año lo dice la ficha del RUC).',
                        c_first_year, v_year_now - 1));
  end if;
  if char_length(v_reason) not between c_reason_min and c_reason_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Escribe el motivo (de %s a %s caracteres).', c_reason_min, c_reason_max));
  end if;
  if not v_delete and (v_regime not in ('general', 'rimpe_emprendedor', 'rimpe_popular')
                       or jsonb_typeof(p->'keeps_books') is distinct from 'boolean') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el régimen y si llevaba contabilidad.');
  end if;
  select jsonb_build_object('regime', h.regime, 'keeps_books', h.keeps_books) into v_old
    from public.legal_entity_tax_history h
   where h.legal_entity_id = v_le.id and h.valid_until = make_date(v_year, 12, 31);
  if v_delete then
    if v_old is null then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'No hay un tramo hasta ese ejercicio.');
    end if;
    delete from public.legal_entity_tax_history
     where legal_entity_id = v_le.id and valid_until = make_date(v_year, 12, 31);
  else
    insert into public.legal_entity_tax_history (tenant_id, legal_entity_id, valid_until, regime, keeps_books,
                                                 recorded_by)
    values (v_le.tenant_id, v_le.id, make_date(v_year, 12, 31), v_regime, (p->>'keeps_books')::boolean, auth.uid())
    on conflict (legal_entity_id, valid_until) do update
       set regime = excluded.regime, keeps_books = excluded.keeps_books, recorded_at = now(),
           recorded_by = auth.uid();
  end if;
  perform public.log_audit('branch.tax_history_saved', 'legal_entity', v_le.id::text,
    jsonb_build_object('until_year', v_year, 'before', v_old, 'reason', v_reason,
                       'after', case when v_delete then null
                                     else jsonb_build_object('regime', v_regime,
                                                             'keeps_books', (p->>'keeps_books')::boolean) end));
  -- El calendario de ese ejercicio y del siguiente, y lo reciente, al día (hist-7).
  perform public.compliance_sync(make_date(v_year, 1, 1), make_date(v_year + 1, 12, 31));
  perform public.compliance_resync_recent();
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.save_entity_tax_history(jsonb) from public, anon;
grant execute on function public.save_entity_tax_history(jsonb) to authenticated;

-- La hoja de datos de un aviso (entrada, salida, cambio de sueldo, registro
-- en el SUT, finiquito): lo que se copia en el portal, en su orden. Ver los
-- datos de una persona deja huella.
create or replace function public.compliance_data_sheet(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.compliance_guard(array['payroll.review', 'payroll.approve']);
  v_o     public.compliance_obligations%rowtype;
  v_t     public.employee_terminations%rowtype;
  v_out   jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_o from public.compliance_obligations
   where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id();
  if v_o.id is null or v_o.employee_id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa obligación no tiene hoja de datos.');
  end if;
  if v_o.kind in ('iess_exit', 'mdt_finiquito', 'liquidation_payment') then
    select * into v_t from public.employee_terminations t
     where t.employee_id = v_o.employee_id and t.terminated_on = v_o.period_start and t.status <> 'cancelled'
     order by t.created_at desc limit 1;
  end if;
  select jsonb_build_object(
      'kind', v_o.kind, 'event_on', v_o.period_start, 'due_on', v_o.due_on,
      'employer', (select jsonb_build_object('legal_name', le2.legal_name, 'ruc', le2.ruc)
                     from public.legal_entities le2 where le2.id = v_o.legal_entity_id),
      'branch', b.name, 'labor_region', b.labor_region,
      'id_type', e.id_type, 'id_number', e.id_number, 'first_names', e.first_names, 'last_names', e.last_names,
      'birth_date', e.birth_date,
      -- El ingreso de un aviso de entrada es el del evento (también el de un
      -- traslado a otro RUC, critic-1).
      -- Una salida (de este contrato o de uno anterior) con los datos de su
      -- liquidación (hist-11); un aviso pendiente, con la ficha de hoy.
      'hired_on', case when v_o.kind in ('iess_entry', 'mdt_worker_registration') then v_o.period_start
                       else coalesce((v_t.snapshot->>'hired_on')::date, e.hired_on) end,
      'terminated_on', case when v_o.kind in ('iess_exit', 'mdt_finiquito', 'liquidation_payment')
                            then v_o.period_start else e.terminated_on end,
      'position', coalesce(v_t.snapshot->>'position', jp.name), 'sectoral_code', jp.sectoral_code,
      'base_salary', coalesce((v_t.snapshot->>'base_salary')::numeric,
                              case when v_o.status = 'done' then (v_o.event->>'base_salary')::numeric end,
                              ep.base_salary),
      'previous_salary', (v_o.event->>'previous_salary')::numeric,
      'contract_type', coalesce(v_t.snapshot->>'contract_type',
                                case when v_o.status = 'done' then v_o.event->>'contract_type' end, ep.contract_type),
      'hours_per_week', coalesce((v_t.snapshot->>'hours_per_week')::numeric,
                                 case when v_o.status = 'done' then (v_o.event->>'hours_per_week')::numeric end,
                                 ep.hours_per_week),
      'termination_cause', coalesce(v_o.event->>'cause',
                             (select t.cause from public.employee_terminations t
                               where t.employee_id = e.id and t.terminated_on = v_o.period_start
                                 and t.status <> 'cancelled' order by t.created_at desc limit 1)))
    into v_out
    from public.employees e
    -- La sucursal de ese día (la historia de traslados), no la de hoy.
    join public.branches b on b.id = public.employee_branch_on(e.id, v_o.period_start)
    left join public.job_positions jp on jp.id = e.position_id
    left join public.employee_payroll ep on ep.employee_id = e.id
   where e.id = v_o.employee_id;
  perform public.log_audit('payroll.compliance.sheet', 'compliance_obligation', v_o.id::text,
    jsonb_build_object('kind', v_o.kind, 'employee', v_o.employee_id));
  return jsonb_build_object('ok', true, 'sheet', v_out);
end $$;
revoke all on function public.compliance_data_sheet(jsonb) from public, anon;
grant execute on function public.compliance_data_sheet(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 12) Comprobantes (el camino de G10: la Edge Function `compliance-files`
--     firma la subida y la lectura solo después de que la base diga sí)
-- ---------------------------------------------------------------------
create or replace function public.compliance_receipt_prepare(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_bytes constant int := 10485760;
  v_guard  jsonb := public.compliance_guard(array['payroll.review', 'payroll.approve']);
  v_obl    uuid := public.try_uuid(p->>'obligation_id');
  v_filing uuid := public.try_uuid(p->>'filing_id');
  v_mime   text := coalesce(p->>'mime', '');
  v_size   int := public.try_int(p->>'size');
  v_name   text := left(regexp_replace(btrim(coalesce(p->>'file_name', '')), '[^A-Za-z0-9._ -]', '_', 'g'), 120);
  v_emp    uuid;
  v_id     uuid := gen_random_uuid();
  v_path   text;
begin
  if v_guard is not null then return v_guard; end if;
  if num_nonnulls(v_obl, v_filing) <> 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige la obligación o la declaración.');
  end if;
  if v_obl is not null then
    select employee_id into v_emp from public.compliance_obligations
     where id = v_obl and tenant_id = public.current_tenant_id() and status = 'pending';
    if not found then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'El comprobante se sube a una obligación pendiente (reábrela si ya estaba hecha).');
    end if;
    if v_emp is not null and public.is_own_employee(v_emp) then
      return public.own_employee_refusal();
    end if;
  elsif not exists (select 1 from public.compliance_filings
                     where id = v_filing and tenant_id = public.current_tenant_id() and status = 'approved') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'El comprobante se sube a una declaración aprobada, antes de marcarla presentada.');
  end if;
  if v_mime not in ('application/pdf', 'image/jpeg', 'image/png') or v_size is null
     or v_size not between 1 and c_max_bytes or char_length(v_name) < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Solo PDF, JPEG o PNG de hasta 10 MB.');
  end if;
  v_path := public.current_tenant_id() || '/' || case when v_obl is not null then 'obligations/' || v_obl
                                                        else 'filings/' || v_filing end
            || '/' || v_id
            || case v_mime when 'application/pdf' then '.pdf' when 'image/jpeg' then '.jpg' else '.png' end;
  insert into public.compliance_receipts (id, obligation_id, filing_id, file_path, file_name, mime, size_bytes, uploaded_by)
  values (v_id, v_obl, v_filing, v_path, v_name, v_mime, v_size, auth.uid());
  return jsonb_build_object('ok', true, 'id', v_id, 'path', v_path);
end $$;
revoke all on function public.compliance_receipt_prepare(jsonb) from public, anon;
grant execute on function public.compliance_receipt_prepare(jsonb) to authenticated;

create or replace function public.compliance_receipt_finalize_authorize(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.compliance_guard(array['payroll.review', 'payroll.approve']);
  v_r     public.compliance_receipts%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_r from public.compliance_receipts
   where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id();
  if v_r.id is null or v_r.status <> 'uploading' or v_r.uploaded_by is distinct from auth.uid() then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese comprobante no está esperando su archivo.');
  end if;
  return jsonb_build_object('ok', true, 'path', v_r.file_path, 'mime', v_r.mime);
end $$;
revoke all on function public.compliance_receipt_finalize_authorize(jsonb) from public, anon;
grant execute on function public.compliance_receipt_finalize_authorize(jsonb) to authenticated;

-- El resultado de la revisión del archivo (solo service_role).
create or replace function public.compliance_receipt_finalize(p_id uuid, p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_ok boolean := coalesce((p->>'ok')::boolean, false);
begin
  update public.compliance_receipts set
    status = case when v_ok then 'pending_scan' else 'deleted' end,
    sha256 = case when v_ok then lower(p->>'sha256') end,
    size_bytes = coalesce(public.try_int(p->>'size'), size_bytes),
    status_note = left(p->>'note', 300),
    deleted_at = case when v_ok then null else now() end,
    file_removed_at = case when v_ok or not coalesce((p->>'removed')::boolean, false) then null else now() end
  where id = p_id and status = 'uploading';
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese comprobante ya se cerró.');
  end if;
  insert into public.audit_log (actor, action, target_type, target_id, detail)
  values ((select uploaded_by from public.compliance_receipts where id = p_id),
          case when v_ok then 'payroll.compliance.receipt_uploaded' else 'payroll.compliance.receipt_rejected' end,
          'compliance_receipt', p_id::text, jsonb_build_object('note', left(p->>'note', 120)));
  return jsonb_build_object('ok', true, 'id', p_id, 'status', case when v_ok then 'pending_scan' else 'deleted' end);
end $$;
revoke all on function public.compliance_receipt_finalize(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.compliance_receipt_finalize(uuid, jsonb) to service_role;

-- Interino hasta DR37 (antivirus): el dueño lo revisa y lo libera.
create or replace function public.compliance_receipt_release(p jsonb)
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
      'message', 'Mientras no haya antivirus (DR37), solo el dueño libera un comprobante.');
  end if;
  if char_length(v_note) not between 5 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe cómo lo revisaste.');
  end if;
  update public.compliance_receipts set status = 'clean', released_by = auth.uid(), released_at = now(),
    status_note = v_note
   where id = v_id and status = 'pending_scan' and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese comprobante no está en revisión.');
  end if;
  perform public.log_audit('payroll.compliance.receipt_released', 'compliance_receipt', v_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.compliance_receipt_release(jsonb) from public, anon;
grant execute on function public.compliance_receipt_release(jsonb) to authenticated;

-- Abrir: liberado y con un motivo; deja huella. La URL dura 60 s.
create or replace function public.compliance_receipt_open(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.compliance_guard(array['payroll.review', 'payroll.approve']);
  v_r      public.compliance_receipts%rowtype;
  v_reason text := btrim(coalesce(p->>'reason', ''));
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_r from public.compliance_receipts
   where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id();
  if v_r.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese comprobante no existe.');
  end if;
  if v_r.status <> 'clean' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese comprobante todavía no está liberado (en revisión) o ya no existe.');
  end if;
  if char_length(v_reason) not between 5 and 200 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe para qué necesitas abrirlo.');
  end if;
  perform public.log_audit('payroll.compliance.receipt_opened', 'compliance_receipt', v_r.id::text,
    jsonb_build_object('reason', v_reason));
  return jsonb_build_object('ok', true, 'path', v_r.file_path);
end $$;
revoke all on function public.compliance_receipt_open(jsonb) from public, anon;
grant execute on function public.compliance_receipt_open(jsonb) to authenticated;

-- Descartar uno subido por error: no si ya respalda una obligación hecha o
-- una declaración presentada.
create or replace function public.compliance_receipt_discard(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.compliance_guard(array['payroll.review', 'payroll.approve']);
  v_r      public.compliance_receipts%rowtype;
  v_reason text := btrim(coalesce(p->>'reason', ''));
  v_emp    uuid;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_r from public.compliance_receipts
   where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id() for update;
  if v_r.id is null or v_r.status = 'deleted' then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese comprobante no existe.');
  end if;
  select employee_id into v_emp from public.compliance_obligations where id = v_r.obligation_id;
  if v_emp is not null and public.is_own_employee(v_emp) then
    return public.own_employee_refusal();
  end if;
  if exists (select 1 from public.compliance_obligations where receipt_id = v_r.id)
     or exists (select 1 from public.compliance_filings where receipt_id = v_r.id)
     or exists (select 1 from public.compliance_filings f where f.id = v_r.filing_id and f.status in ('filed', 'closed')) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese comprobante respalda algo marcado o presentado: se conserva como evidencia.');
  end if;
  -- Uno que ya fue evidencia (se reabrió lo que respaldaba) lo descarta
  -- solo el dueño, con motivo (seg-5).
  if v_r.used_at is not null and not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Ese comprobante ya respaldó algo: solo el dueño lo descarta.');
  end if;
  if char_length(v_reason) not between 5 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe por qué lo descartas (de 5 a 300 caracteres).');
  end if;
  update public.compliance_receipts set status = 'deleted', deleted_at = now(), status_note = v_reason where id = v_r.id;
  perform public.log_audit('payroll.compliance.receipt_discarded', 'compliance_receipt', v_r.id::text,
    jsonb_build_object('reason', v_reason));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.compliance_receipt_discard(jsonb) from public, anon;
grant execute on function public.compliance_receipt_discard(jsonb) to authenticated;

-- Para receipt-cleanup: los descartados que siguen en Storage (solo
-- service_role). Los vigentes se conservan 7 años (docs/02, conservación;
-- la purga queda pendiente, como la de las nóminas).
create or replace function public.compliance_receipts_to_remove(p_limit int)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'path', r.file_path)), '[]'::jsonb)
    from (select x.id, x.file_path from public.compliance_receipts x
           where x.file_removed_at is null
             and (x.status = 'deleted' or (x.status = 'uploading' and x.uploaded_at < now() - interval '1 day'))
             and not exists (select 1 from public.compliance_obligations o where o.receipt_id = x.id)
             and not exists (select 1 from public.compliance_filings f where f.receipt_id = x.id)
           order by coalesce(x.deleted_at, x.uploaded_at) limit greatest(1, least(p_limit, 500))) r;
$$;
revoke all on function public.compliance_receipts_to_remove(int) from public, anon, authenticated;
grant execute on function public.compliance_receipts_to_remove(int) to service_role;

create or replace function public.compliance_receipts_mark_removed(p_ids uuid[])
returns int
language plpgsql security definer
set search_path = public
as $$
declare v_n int;
begin
  update public.compliance_receipts
     set file_removed_at = now(), status = 'deleted', deleted_at = coalesce(deleted_at, now()),
         status_note = coalesce(status_note, 'La subida no terminó en un día: se borró.')
   where id = any (p_ids) and file_removed_at is null
     and (status = 'deleted' or (status = 'uploading' and uploaded_at < now() - interval '1 day'));
  get diagnostics v_n = row_count;
  return v_n;
end $$;
revoke all on function public.compliance_receipts_mark_removed(uuid[]) from public, anon, authenticated;
grant execute on function public.compliance_receipts_mark_removed(uuid[]) to service_role;

-- ---------------------------------------------------------------------
-- 13) Los resúmenes: retenciones (103) y planilla del IESS, de las
--     nóminas cerradas del RUC. Las filas llevan cédula y montos: solo por
--     RPC y con permiso de nómina.
-- ---------------------------------------------------------------------
-- Las nóminas de un rango: cada mes con la suya, cerrada.
create or replace function public.compliance_runs_blockers(p_from date, p_to date, p_entity uuid default null)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(case when r.id is null then format('No hay nómina de %s.', to_char(m, 'YYYY-MM'))
                                 else format('La nómina de %s no está cerrada.', to_char(m, 'YYYY-MM')) end
                            order by m), '[]'::jsonb)
    from generate_series(p_from, p_to, interval '1 month') m
    left join public.payroll_runs r on r.tenant_id = public.current_tenant_id() and r.period = m::date
   where (r.id is null or r.status <> 'closed')
     and (p_entity is null or r.id is not null
          or public.entity_has_staff(p_entity, m::date, (m + interval '1 month' - interval '1 day')::date));
$$;
revoke all on function public.compliance_runs_blockers(date, date, uuid) from public, anon, authenticated;


-- 103: por persona, lo ganado (materia gravada), el aporte personal, la
-- base del impuesto y lo retenido en el periodo.
create or replace function public.compliance_withholding_dataset(p_entity uuid, p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_rows   jsonb;
  v_totals jsonb;
  v_warn   jsonb := '[]'::jsonb;
begin
  with s as (
    select sl.employee_id, sl.gross, sl.taxable, sl.income_tax,
           (select coalesce(sum(l.amount), 0) from public.payroll_lines l
             where l.slip_id = sl.id and l.concept = 'iess_personal') as iess_personal
      from public.payroll_slips sl
      join public.payroll_runs r on r.id = sl.run_id
     where r.tenant_id = public.current_tenant_id() and r.period between p_from and p_to
       and public.slip_legal_entity(sl.id) = p_entity
  ), per as (
    select s.employee_id, count(*) as months, sum(s.gross) as gross, sum(s.iess_personal) as iess_personal,
           sum(s.taxable) as taxable, sum(s.income_tax) as income_tax
      from s group by s.employee_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'employee_id', per.employee_id, 'id_type', e.id_type, 'id_number', e.id_number,
           'last_names', e.last_names, 'first_names', e.first_names, 'months', per.months,
           'gross', per.gross, 'iess_personal', per.iess_personal, 'taxable', per.taxable,
           'income_tax', per.income_tax) order by e.last_names, e.first_names, e.id), '[]'::jsonb),
         jsonb_build_object(
           'employees', count(*), 'with_tax', count(*) filter (where per.income_tax > 0),
           'gross', coalesce(sum(per.gross), 0), 'iess_personal', coalesce(sum(per.iess_personal), 0),
           'taxable', coalesce(sum(per.taxable), 0), 'income_tax', coalesce(sum(per.income_tax), 0))
    into v_rows, v_totals
    from per join public.employees e on e.id = per.employee_id;
  -- Lo que se paga fuera del rol también es ingreso gravado del IR: las
  -- vacaciones de una liquidación y las utilidades (decl-3). Su base y su
  -- retención se revisan con el contador; los avisos entran en la huella.
  select coalesce(jsonb_agg(to_jsonb(format('La liquidación de %s %s pagó vacaciones: su impuesto se revisa con el contador.',
                                            e.first_names, e.last_names)) order by t.paid_on), '[]'::jsonb)
    into v_warn
    from public.employee_terminations t
    join public.employees e on e.id = t.employee_id
   where t.tenant_id = public.current_tenant_id() and t.status = 'paid' and t.paid_on between p_from and p_to
     and t.snapshot->>'ruc' = (select ruc from public.legal_entities where id = p_entity)
     and exists (select 1 from public.employee_termination_lines l
                  where l.termination_id = t.id and l.concept in ('vacation_unused', 'vacation_proportional'));
  select v_warn || coalesce(jsonb_agg(to_jsonb(format(
           'Se pagaron utilidades del ejercicio %s (%s personas, %s): son ingreso gravado; revisa la base y la retención con el contador.',
           pr.fiscal_year, (select count(*) from public.profit_sharing_lines pl where pl.run_id = pr.id),
           pr.participation_total)) order by pr.paid_on), '[]'::jsonb)
    into v_warn
    from public.profit_sharing_runs pr
   where pr.tenant_id = public.current_tenant_id() and pr.legal_entity_id = p_entity and pr.status = 'paid'
     and pr.paid_on between p_from and p_to;
  -- Las utilidades pagadas en el periodo, aparte (no se suman a la base).
  v_totals := v_totals || jsonb_build_object('profit_sharing_paid',
    coalesce((select sum(pl.share_total) from public.profit_sharing_lines pl
               join public.profit_sharing_runs pr on pr.id = pl.run_id
              where pr.tenant_id = public.current_tenant_id() and pr.legal_entity_id = p_entity
                and pr.status = 'paid' and pr.paid_on between p_from and p_to), 0));
  if (v_totals->>'employees')::int = 0 then
    v_warn := v_warn || to_jsonb('Este RUC no tiene roles de pago en el periodo.'::text);
  end if;
  return jsonb_build_object('rows', v_rows, 'totals', v_totals,
                            'blockers', public.compliance_runs_blockers(p_from, p_to, p_entity), 'warnings', v_warn);
end $$;
revoke all on function public.compliance_withholding_dataset(uuid, date, date) from public, anon, authenticated;

-- Planilla del IESS: por persona, la materia gravada, los aportes
-- (personal, patronal, IECE y SECAP), los fondos de reserva que van al IESS
-- y las novedades del mes, que se avisan (critic-4).
create or replace function public.compliance_iess_dataset(p_entity uuid, p_month date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_rows   jsonb;
  v_totals jsonb;
  v_warn   jsonb := '[]'::jsonb;
  v_end    date := (p_month + interval '1 month' - interval '1 day')::date;
begin
  with s as (
    select sl.employee_id, sl.gross,
           coalesce(sum(l.amount) filter (where l.concept = 'salary'), 0) as salary,
           coalesce(sum(l.amount) filter (where l.concept = 'iess_personal'), 0) as iess_personal,
           coalesce(sum(l.amount) filter (where l.concept = 'iess_employer'), 0) as iess_employer,
           coalesce(sum(l.amount) filter (where l.concept = 'iece'), 0) as iece,
           coalesce(sum(l.amount) filter (where l.concept = 'secap'), 0) as secap,
           coalesce(sum(l.amount) filter (where l.concept = 'reserve_fund_iess'), 0) as reserve_fund_iess
      from public.payroll_slips sl
      join public.payroll_runs r on r.id = sl.run_id
      left join public.payroll_lines l on l.slip_id = sl.id
     where r.tenant_id = public.current_tenant_id() and r.period = p_month
       and public.slip_legal_entity(sl.id) = p_entity
     group by sl.id, sl.employee_id, sl.gross
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'employee_id', s.employee_id, 'id_type', e.id_type, 'id_number', e.id_number,
           'last_names', e.last_names, 'first_names', e.first_names, 'gross', s.gross,
           'iess_personal', s.iess_personal, 'iess_employer', s.iess_employer, 'iece', s.iece, 'secap', s.secap,
           'contributions', s.iess_personal + s.iess_employer + s.iece + s.secap,
           'reserve_fund_iess', s.reserve_fund_iess,
           -- Las novedades: lo pagado además del sueldo y los días sin sueldo.
           'extra_pay', round(s.gross - s.salary, 2),
           'unpaid_days', public.unpaid_leave_units(s.employee_id, p_month, v_end))
           order by e.last_names, e.first_names, e.id), '[]'::jsonb),
         jsonb_build_object(
           'employees', count(*), 'gross', coalesce(sum(s.gross), 0),
           'iess_personal', coalesce(sum(s.iess_personal), 0), 'iess_employer', coalesce(sum(s.iess_employer), 0),
           'iece', coalesce(sum(s.iece), 0), 'secap', coalesce(sum(s.secap), 0),
           'contributions', coalesce(sum(s.iess_personal + s.iess_employer + s.iece + s.secap), 0),
           'reserve_fund_iess', coalesce(sum(s.reserve_fund_iess), 0))
    into v_rows, v_totals
    from s join public.employees e on e.id = s.employee_id;
  if (v_totals->>'employees')::int = 0 then
    v_warn := v_warn || to_jsonb('Este RUC no tiene roles de pago en el mes.'::text);
  end if;
  -- La planilla del IESS sale del sueldo registrado: las horas, recargos y
  -- bonos del mes y los días sin sueldo se registran como novedad en su
  -- portal antes de que la genere (critic-4; el plazo, pregunta 41 de
  -- docs/25 §8).
  select v_warn || coalesce(jsonb_agg(to_jsonb(format(
           'Novedad del IESS de %s %s: %s. Regístrala en el portal del IESS antes de que genere la planilla.',
           r.v->>'first_names', r.v->>'last_names',
           concat_ws(' y ',
             case when (r.v->>'extra_pay')::numeric > 0
                  then format('%s pagados además del sueldo (horas, recargos o bonos)', r.v->>'extra_pay') end,
             case when (r.v->>'unpaid_days')::numeric > 0
                  then format('%s días sin sueldo', trim_scale((r.v->>'unpaid_days')::numeric)) end)))
           order by r.n), '[]'::jsonb)
    into v_warn
    from jsonb_array_elements(v_rows) with ordinality as r(v, n)
   where (r.v->>'extra_pay')::numeric > 0 or (r.v->>'unpaid_days')::numeric > 0;
  return jsonb_build_object('rows', v_rows, 'totals', v_totals,
                            'blockers', public.compliance_runs_blockers(p_month, p_month, p_entity), 'warnings', v_warn);
end $$;
revoke all on function public.compliance_iess_dataset(uuid, date) from public, anon, authenticated;

-- El periodo de una declaración (el 103 del RIMPE es semestral) y sus
-- datos, con la huella para saber si algo cambió después de calcular.
create or replace function public.compliance_filing_period(p_kind text, p_entity uuid, p_start date,
                                                           p_region text default null)
returns daterange
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_semester_months constant int := 6;
  v_rimpe boolean;
begin
  if p_start is null or p_start <> date_trunc('month', p_start)::date then
    return null;
  end if;
  v_rimpe := (public.legal_entity_tax_profile(p_entity, p_start)->>'regime') like 'rimpe%';
  if p_kind = 'sri_withholding' and v_rimpe then
    if extract(month from p_start) not in (1, 7) then
      return null;
    end if;
    return daterange(p_start, (p_start + make_interval(months => c_semester_months))::date, '[)');
  end if;
  if p_kind in ('sri_withholding', 'iess_contributions') and p_region is null then
    return daterange(p_start, (p_start + interval '1 month')::date, '[)');
  end if;
  return null;
end $$;
revoke all on function public.compliance_filing_period(text, uuid, date, text) from public, anon, authenticated;

create or replace function public.compliance_filing_dataset(p_kind text, p_entity uuid, p_start date,
                                                            p_region text default null, p_end date default null)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_period daterange := case when p_end is not null then daterange(p_start, p_end + 1, '[)')
                             else public.compliance_filing_period(p_kind, p_entity, p_start, p_region) end;
  v_data   jsonb;
begin
  if v_period is null then
    return null;
  end if;
  v_data := case p_kind
              when 'sri_withholding' then public.compliance_withholding_dataset(p_entity, lower(v_period), upper(v_period) - 1)
              when 'iess_contributions' then public.compliance_iess_dataset(p_entity, lower(v_period))
            end;
  if v_data is null then
    return null;
  end if;
  return v_data || jsonb_build_object('period_start', lower(v_period), 'period_end', upper(v_period) - 1,
                                      'fingerprint', md5(v_data::text));
end $$;
revoke all on function public.compliance_filing_dataset(text, uuid, date, text, date) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 14) Calcular, avanzar, corregir y leer una declaración
-- ---------------------------------------------------------------------
-- Guarda los datos calculados en una declaración en borrador.
create or replace function public.compliance_filing_store(p_id uuid, p_data jsonb)
returns void
language plpgsql security definer
set search_path = public
as $$
begin
  update public.compliance_filings f set totals = p_data->'totals', blockers = p_data->'blockers',
         warnings = p_data->'warnings', inputs_fingerprint = p_data->>'fingerprint',
         calculated_at = now(), calculated_by = auth.uid(),
         obligation_id = coalesce(f.obligation_id, (
           select o.id from public.compliance_obligations o
            where o.tenant_id = f.tenant_id and o.kind = f.kind and o.legal_entity_id = f.legal_entity_id
              and o.period_start = f.period_start and o.region is not distinct from f.region and o.employee_id is null))
   where f.id = p_id and f.status = 'draft';
  -- El archivo que se generó antes era de otros datos: se vuelve a generar
  -- con los nuevos (revisión de G14b, seg-2).
  insert into public.compliance_filing_payloads (filing_id, tenant_id, dataset)
  values (p_id, public.current_tenant_id(), jsonb_build_object('rows', p_data->'rows'))
  on conflict (filing_id) do update set dataset = excluded.dataset, content = null, content_sha256 = null;
end $$;
revoke all on function public.compliance_filing_store(uuid, jsonb) from public, anon, authenticated;

create or replace function public.compliance_filing_calculate(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.compliance_guard(array['payroll.review']);
  v_kind   text := p->>'kind';
  v_entity uuid := public.try_uuid(p->>'legal_entity_id');
  v_start  date := public.try_date(p->>'period_start');
  v_region text := nullif(p->>'region', '');
  v_last   public.compliance_filings%rowtype;
  v_data   jsonb;
  v_id     uuid;
begin
  if v_guard is not null then return v_guard; end if;
  if v_kind is null or not exists (select 1 from public.compliance_kinds k where k.code = v_kind and k.has_filing) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa declaración no se calcula aquí.');
  end if;
  if not exists (select 1 from public.legal_entities where id = v_entity and tenant_id = public.current_tenant_id()
                    and ruc is not null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige un RUC con su número (Configuración → Negocio).');
  end if;
  if v_region is not null and v_region not in ('sierra', 'amazonia', 'costa', 'insular') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige una región válida.');
  end if;
  select * into v_last from public.compliance_filings
   where tenant_id = public.current_tenant_id() and kind = v_kind and legal_entity_id = v_entity
     and period_start = v_start and region is not distinct from v_region
   order by version desc limit 1 for update;
  if v_last.status in ('reviewed', 'approved') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ya está revisada: devuélvela para recalcular.');
  end if;
  if v_last.status in ('filed', 'closed') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ya se presentó: si hay que corregir algo, usa «Corregir» (otra versión).');
  end if;
  -- Un borrador se recalcula con su periodo guardado; uno nuevo, con el del
  -- régimen que regía (decl-1).
  v_data := public.compliance_filing_dataset(v_kind, v_entity, v_start, v_region, v_last.period_end);
  if v_data is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el periodo de la declaración (el mes, o el semestre si el RUC era RIMPE).');
  end if;
  -- La obligación del calendario, si ya existe (si no, se liga al crearse).
  perform public.compliance_sync(v_start, (v_data->>'period_end')::date + 1);
  if v_last.id is null then
    begin
      insert into public.compliance_filings (kind, legal_entity_id, region, period_start, period_end, obligation_id)
      values (v_kind, v_entity, v_region, v_start, (v_data->>'period_end')::date,
              (select o.id from public.compliance_obligations o
                where o.tenant_id = public.current_tenant_id() and o.kind = v_kind and o.legal_entity_id = v_entity
                  and o.period_start = v_start and o.region is not distinct from v_region and o.employee_id is null))
      returning id into v_id;
    exception when unique_violation then
      return jsonb_build_object('ok', false, 'error', 'conflict', 'message', 'Otra persona la está calculando: recarga.');
    end;
  else
    v_id := v_last.id;
  end if;
  perform public.compliance_filing_store(v_id, v_data);
  perform public.log_audit('payroll.filing.calculate', 'compliance_filing', v_id::text,
    jsonb_build_object('kind', v_kind, 'period_start', v_start, 'region', v_region));
  return jsonb_build_object('ok', true, 'id', v_id, 'period_start', v_start);
end $$;
revoke all on function public.compliance_filing_calculate(jsonb) from public, anon;
grant execute on function public.compliance_filing_calculate(jsonb) to authenticated;

create or replace function public.compliance_filing_advance(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_action  text := p->>'action';
  v_guard   jsonb;
  v_f       public.compliance_filings%rowtype;
  v_today   date := (now() at time zone 'America/Guayaquil')::date;
  v_reason  text := btrim(coalesce(p->>'reason', ''));
  v_ref     text := btrim(coalesce(p->>'reference', ''));
  v_note    text := nullif(btrim(coalesce(p->>'note', '')), '');
  v_on      date := coalesce(public.try_date(p->>'filed_on'), (now() at time zone 'America/Guayaquil')::date);
  v_receipt uuid := public.try_uuid(p->>'receipt_id');
  v_data    jsonb;
  v_decl    jsonb := '{}'::jsonb;
  v_diff    jsonb := '{}'::jsonb;
  v_contrib numeric;
  v_funds   numeric;
begin
  v_guard := case v_action
               when 'review' then public.compliance_guard(array['payroll.review'])
               when 'approve' then public.compliance_guard(array['payroll.approve'])
               when 'file' then public.compliance_guard(array['payroll.approve'])
               when 'close' then public.compliance_guard(array['payroll.approve'])
               else public.compliance_guard(array['payroll.review', 'payroll.approve']) end;
  if v_guard is not null then return v_guard; end if;
  if v_action is null or v_action not in ('review', 'approve', 'file', 'close', 'return', 'discard') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Acción no válida.');
  end if;
  select * into v_f from public.compliance_filings
   where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id() for update;
  if v_f.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa declaración no existe.');
  end if;
  -- Nada avanza si la nómina cambió después de calcular. (Presentar no se
  -- frena: registra lo que ya se presentó en el portal con lo aprobado.)
  if (v_action = 'review' and v_f.status = 'draft') or (v_action = 'approve' and v_f.status = 'reviewed') then
    v_data := public.compliance_filing_dataset(v_f.kind, v_f.legal_entity_id, v_f.period_start, v_f.region,
                                               v_f.period_end);
    if v_data is null or v_data->>'fingerprint' is distinct from v_f.inputs_fingerprint then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', case when v_action = 'review' then 'Cambió la nómina después de calcular: recalcula la declaración.'
                        else 'Cambió la nómina después de calcular: devuélvela y recalcúlala.' end);
    end if;
  end if;
  if v_action = 'discard' then
    -- Una corrección que todavía es borrador se descarta (la presentada
    -- sigue vigente).
    if v_f.status <> 'draft' or v_f.version = 1 then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Solo se descarta una corrección en borrador.');
    end if;
    if char_length(v_reason) not between 3 and 300 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El motivo va de 3 a 300 caracteres.');
    end if;
    if exists (select 1 from public.compliance_receipts r where r.filing_id = v_f.id) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Tiene un comprobante subido: descártalo primero.');
    end if;
    perform public.log_audit('payroll.filing.discard', 'compliance_filing', v_f.id::text,
      jsonb_build_object('kind', v_f.kind, 'period_start', v_f.period_start, 'version', v_f.version, 'reason', v_reason));
    delete from public.compliance_filings where id = v_f.id;
    return jsonb_build_object('ok', true, 'id', v_f.supersedes_id);
  end if;
  if v_action = 'review' then
    if v_f.status <> 'draft' or v_f.calculated_at is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se revisa una declaración calculada en borrador.');
    end if;
    if jsonb_array_length(v_f.blockers) > 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Hay problemas que impiden revisarla: ' || (v_f.blockers->>0)
                   || case when jsonb_array_length(v_f.blockers) > 1
                           then format(' (y %s más).', jsonb_array_length(v_f.blockers) - 1) else '' end);
    end if;
    update public.compliance_filings set status = 'reviewed', reviewed_at = now(), reviewed_by = auth.uid() where id = v_f.id;
  elsif v_action = 'approve' then
    if v_f.status <> 'reviewed' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Primero RRHH revisa la declaración.');
    end if;
    if v_f.reviewed_by = auth.uid() then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'Quien revisó la declaración no puede aprobarla: la aprueba otra persona (contabilidad).');
    end if;
    if v_today <= v_f.period_end then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Se aprueba cuando el periodo ya terminó.');
    end if;
    if jsonb_array_length(v_f.blockers) > 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Hay problemas que impiden aprobarla.');
    end if;
    update public.compliance_filings set status = 'approved', approved_at = now(), approved_by = auth.uid() where id = v_f.id;
  elsif v_action = 'file' then
    if v_f.status <> 'approved' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se marca presentada una declaración aprobada.');
    end if;
    if char_length(v_ref) not between 3 and 120 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Escribe el número de la declaración o del comprobante (de 3 a 120 caracteres).');
    end if;
    if v_on > v_today or v_on <= v_f.period_end then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La fecha de presentación va después del periodo y no puede ser futura.');
    end if;
    -- El comprobante bloqueado: nadie lo descarta mientras se presenta.
    perform 1 from public.compliance_receipts r
     where r.id = v_receipt and r.filing_id = v_f.id and r.status in ('pending_scan', 'clean') for share;
    if v_receipt is null or not found then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Sube el comprobante de la presentación antes de marcarla presentada.');
    end if;
    if v_f.kind = 'iess_contributions' then
      v_contrib := public.try_numeric(p #>> '{declared,contributions}');
      v_funds := coalesce(public.try_numeric(p #>> '{declared,reserve_funds}'), 0);
      if v_contrib is null or v_contrib < 0 or v_funds < 0 then
        return jsonb_build_object('ok', false, 'error', 'invalid_input',
          'message', 'Escribe el total de la planilla de aportes que dice el comprobante del IESS.');
      end if;
      v_decl := jsonb_build_object('contributions', round(v_contrib, 2), 'reserve_funds', round(v_funds, 2));
      v_diff := jsonb_build_object(
        'contributions', round(v_contrib, 2) - (v_f.totals->>'contributions')::numeric,
        'reserve_funds', round(v_funds, 2) - (v_f.totals->>'reserve_fund_iess')::numeric);
      if ((v_diff->>'contributions')::numeric <> 0 or (v_diff->>'reserve_funds')::numeric <> 0)
         and (v_note is null or char_length(v_note) < 5) then
        return jsonb_build_object('ok', false, 'error', 'invalid_input',
          'message', 'El comprobante no cuadra con la nómina: explica la diferencia en la nota.');
      end if;
    end if;
    if v_note is not null and char_length(v_note) > 500 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La nota va hasta 500 caracteres.');
    end if;
    -- Lo que se presenta es el archivo de lo aprobado (D38; seg-3).
    if (select k.has_file from public.compliance_kinds k where k.code = v_f.kind)
       and not exists (select 1 from public.compliance_filing_payloads pl
                        where pl.filing_id = v_f.id and pl.content_sha256 is not null) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Genera el archivo del sistema antes de marcarla presentada: es el que se sube al portal.');
    end if;
    v_f.obligation_id := coalesce(v_f.obligation_id, (
      select o.id from public.compliance_obligations o
       where o.tenant_id = v_f.tenant_id and o.kind = v_f.kind and o.legal_entity_id = v_f.legal_entity_id
         and o.period_start = v_f.period_start and o.region is not distinct from v_f.region and o.employee_id is null));
    -- Un registro del ministerio se presenta desde que abre su ventana, como
    -- «hecho» en el calendario (revisión de G14b, critic-4).
    if v_on < coalesce((select o.opens_on from public.compliance_obligations o where o.id = v_f.obligation_id), v_on) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', format('La fecha de presentación va desde que abre la ventana del portal (%s).',
                          to_char((select o.opens_on from public.compliance_obligations o where o.id = v_f.obligation_id),
                                  'DD/MM/YYYY')));
    end if;
    update public.compliance_filings set status = 'filed', filed_at = now(), filed_by = auth.uid(), filed_on = v_on,
           filed_reference = v_ref, filed_note = v_note, receipt_id = v_receipt, declared = v_decl, differences = v_diff,
           obligation_id = v_f.obligation_id
     where id = v_f.id;
    update public.compliance_receipts set used_at = coalesce(used_at, now()) where id = v_receipt;
    -- La obligación del calendario queda hecha con la presentación; una
    -- corrección presentada pone su referencia y su comprobante.
    update public.compliance_obligations set status = 'done', done_on = case when status = 'pending' then v_on else done_on end,
           reference = v_ref, note = format('Presentada con la declaración (versión %s).', v_f.version),
           receipt_id = v_receipt, status_at = now(), status_by = auth.uid(), updated_at = now()
     where id = v_f.obligation_id and (status = 'pending' or (status = 'done' and v_f.version > 1));
  elsif v_action = 'close' then
    if v_f.status <> 'filed' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Solo se cierra una declaración presentada.');
    end if;
    update public.compliance_filings set status = 'closed', closed_at = now(), closed_by = auth.uid() where id = v_f.id;
  else
    if v_f.status not in ('reviewed', 'approved') then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Solo se devuelve una declaración revisada o aprobada; una presentada ya no cambia.');
    end if;
    if char_length(v_reason) not between 3 and 300 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El motivo va de 3 a 300 caracteres.');
    end if;
    update public.compliance_filings set status = 'draft', reviewed_at = null, reviewed_by = null,
           approved_at = null, approved_by = null where id = v_f.id;
    update public.compliance_filing_payloads set content = null, content_sha256 = null where filing_id = v_f.id;
  end if;
  perform public.log_audit('payroll.filing.' || v_action, 'compliance_filing', v_f.id::text,
    jsonb_build_object('kind', v_f.kind, 'period_start', v_f.period_start, 'version', v_f.version)
    || case when v_action = 'return' then jsonb_build_object('reason', v_reason)
            when v_action = 'file' then jsonb_build_object('reference', v_ref, 'differences', v_diff)
            else '{}'::jsonb end);
  return jsonb_build_object('ok', true, 'id', v_f.id);
end $$;
revoke all on function public.compliance_filing_advance(jsonb) from public, anon;
grant execute on function public.compliance_filing_advance(jsonb) to authenticated;

-- Una corrección (declaración sustitutiva): otra versión en borrador que
-- reemplaza a la presentada, que queda igual.
create or replace function public.compliance_filing_correct(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.compliance_guard(array['payroll.review']);
  v_f      public.compliance_filings%rowtype;
  v_reason text := btrim(coalesce(p->>'reason', ''));
  v_data   jsonb;
  v_id     uuid;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_f from public.compliance_filings
   where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id() for update;
  if v_f.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa declaración no existe.');
  end if;
  if v_f.status not in ('filed', 'closed') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se corrige una declaración presentada; antes, recalcúlala.');
  end if;
  if exists (select 1 from public.compliance_filings f
              where f.tenant_id = v_f.tenant_id and f.kind = v_f.kind and f.legal_entity_id = v_f.legal_entity_id
                and f.period_start = v_f.period_start and f.region is not distinct from v_f.region
                and f.version > v_f.version) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ya hay una versión más nueva.');
  end if;
  if char_length(v_reason) not between 5 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe por qué se corrige (de 5 a 300 caracteres).');
  end if;
  -- La corrección es del mismo periodo presentado (decl-1).
  v_data := public.compliance_filing_dataset(v_f.kind, v_f.legal_entity_id, v_f.period_start, v_f.region,
                                             v_f.period_end);
  if v_data is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'No se pudo volver a calcular ese periodo.');
  end if;
  insert into public.compliance_filings (kind, legal_entity_id, region, period_start, period_end, version,
    supersedes_id, correction_reason, obligation_id)
  values (v_f.kind, v_f.legal_entity_id, v_f.region, v_f.period_start, v_f.period_end, v_f.version + 1,
    v_f.id, v_reason, v_f.obligation_id)
  returning id into v_id;
  perform public.compliance_filing_store(v_id, v_data);
  perform public.log_audit('payroll.filing.correct', 'compliance_filing', v_id::text,
    jsonb_build_object('kind', v_f.kind, 'period_start', v_f.period_start, 'supersedes', v_f.id, 'reason', v_reason));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.compliance_filing_correct(jsonb) from public, anon;
grant execute on function public.compliance_filing_correct(jsonb) to authenticated;

create or replace function public.compliance_filings_list(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.compliance_guard(array['payroll.review', 'payroll.approve']);
  v_kind  text := p->>'kind';
  v_year  int := public.try_int(p->>'year');
begin
  if v_guard is not null then return v_guard; end if;
  return jsonb_build_object('ok', true,
    'can_review', public.has_tenant_permission('payroll.review'),
    'can_approve', public.has_tenant_permission('payroll.approve'),
    'filings', coalesce((select jsonb_agg(jsonb_build_object(
        'id', f.id, 'kind', f.kind, 'legal_entity_id', f.legal_entity_id, 'legal_name', le.legal_name,
        'period_start', f.period_start, 'period_end', f.period_end, 'version', f.version, 'status', f.status,
        'totals', f.totals, 'blockers', jsonb_array_length(f.blockers), 'warnings', jsonb_array_length(f.warnings),
        'filed_on', f.filed_on, 'filed_reference', f.filed_reference, 'supersedes_id', f.supersedes_id,
        'superseded', exists (select 1 from public.compliance_filings n
                               where n.supersedes_id = f.id and n.status in ('filed', 'closed')),
        'correction_in_progress', exists (select 1 from public.compliance_filings n
                                           where n.supersedes_id = f.id and n.status not in ('filed', 'closed')),
        'region', f.region)
        order by f.period_start desc, f.kind, f.version desc)
      from public.compliance_filings f join public.legal_entities le on le.id = f.legal_entity_id
     where f.tenant_id = public.current_tenant_id()
       and (v_kind is null or f.kind = v_kind)
       and (v_year is null or extract(year from f.period_end) = v_year)), '[]'::jsonb));
end $$;
revoke all on function public.compliance_filings_list(jsonb) from public, anon;
grant execute on function public.compliance_filings_list(jsonb) to authenticated;

-- Las filas llevan cédulas y montos de cada persona: leerlas deja huella
-- (seg-5). Lo de salud (la discapacidad, la enfermedad catastrófica, la
-- persona a quien se sustituye) solo lo ve quien tiene hr.sensitive (seg-1);
-- el archivo sí lo lleva (lo pide la ley) y generarlo pide motivo.
create or replace function public.compliance_filing_detail(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_sensitive constant text[] := array['disabilityType', 'disabilityPct', 'disabledIdType', 'disabledId',
                                       'catastrophic', 'exoDiscap', 'disability'];
  v_guard jsonb := public.compliance_guard(array['payroll.review', 'payroll.approve']);
  v_f     public.compliance_filings%rowtype;
  v_data  jsonb;
  v_rows  jsonb;
  v_sens  boolean := public.is_admin() or public.has_tenant_permission('hr.sensitive');
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_f from public.compliance_filings
   where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id();
  if v_f.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa declaración no existe.');
  end if;
  -- ¿Cambió algo después de calcular? (solo mientras se puede recalcular).
  if v_f.status in ('draft', 'reviewed', 'approved') then
    v_data := public.compliance_filing_dataset(v_f.kind, v_f.legal_entity_id, v_f.period_start, v_f.region,
                                               v_f.period_end);
  end if;
  select coalesce(jsonb_agg(case when v_sens then r else r - c_sensitive end order by n), '[]'::jsonb) into v_rows
    from public.compliance_filing_payloads pl, jsonb_array_elements(coalesce(pl.dataset->'rows', '[]'::jsonb))
         with ordinality as x(r, n)
   where pl.filing_id = v_f.id;
  if jsonb_array_length(v_rows) > 0 then
    perform public.log_audit('payroll.filing.rows_read', 'compliance_filing', v_f.id::text,
      jsonb_build_object('kind', v_f.kind, 'rows', jsonb_array_length(v_rows), 'sensitive', v_sens));
  end if;
  return jsonb_build_object('ok', true,
    'can_review', public.has_tenant_permission('payroll.review'),
    'can_approve', public.has_tenant_permission('payroll.approve'),
    'filing', to_jsonb(v_f) - 'tenant_id' || jsonb_build_object(
      'legal_name', (select legal_name from public.legal_entities where id = v_f.legal_entity_id),
      'ruc', (select ruc from public.legal_entities where id = v_f.legal_entity_id),
      'stale', v_data is not null and v_data->>'fingerprint' is distinct from v_f.inputs_fingerprint,
      'reviewed_by_me', v_f.reviewed_by = auth.uid(),
      -- La huella del archivo generado (G14b), si lo hay.
      'file_sha256', (select content_sha256 from public.compliance_filing_payloads where filing_id = v_f.id),
      -- Desde cuándo se puede presentar (la ventana del ministerio; critic-4).
      'opens_on', (select o.opens_on from public.compliance_obligations o
                    where o.id = v_f.obligation_id
                       or (v_f.obligation_id is null and o.tenant_id = v_f.tenant_id and o.kind = v_f.kind
                           and o.legal_entity_id = v_f.legal_entity_id and o.period_start = v_f.period_start
                           and o.region is not distinct from v_f.region and o.employee_id is null)
                    order by o.id = v_f.obligation_id desc nulls last limit 1)),
    'rows', v_rows,
    'receipts', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'status', r.status, 'file_name', r.file_name,
                                                               'uploaded_at', r.uploaded_at,
                                                               'can_discard', r.used_at is null
                                                                 and v_f.status not in ('filed', 'closed'))
                                          order by r.uploaded_at)
                            from public.compliance_receipts r
                           where r.filing_id = v_f.id and r.status in ('pending_scan', 'clean')), '[]'::jsonb),
    'versions', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'version', f.version, 'status', f.status,
                                                               'filed_on', f.filed_on) order by f.version)
                            from public.compliance_filings f
                           where f.tenant_id = v_f.tenant_id and f.kind = v_f.kind
                             and f.legal_entity_id = v_f.legal_entity_id and f.period_start = v_f.period_start
                             and f.region is not distinct from v_f.region), '[]'::jsonb));
end $$;
revoke all on function public.compliance_filing_detail(jsonb) from public, anon;
grant execute on function public.compliance_filing_detail(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 15) Recordatorios por correo (7, 3 y 1 días antes), una vez cada uno y
--     sin datos personales: el tipo, el RUC, la fecha y cuántas personas
--     (D37). A quién: el dueño y quien tiene nómina para todo el negocio.
-- ---------------------------------------------------------------------
-- ¿Esa persona tiene el permiso, por sus roles permanentes vigentes, en
-- todas las sucursales del negocio? (D31 para otra cuenta que la de la
-- sesión; la misma regla de role_permission_branches, G07).
create or replace function public.user_covers_tenant(p_user uuid, p_key text)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists (select 1 from public.branches where tenant_id = public.current_tenant_id())
     and not exists (select 1 from public.branches b
                      where b.tenant_id = public.current_tenant_id()
                        and not (b.id = any (public.role_permission_branches_for(p_user, p_key))));
$$;
revoke all on function public.user_covers_tenant(uuid, text) from public, anon, authenticated;

create or replace function public.compliance_reminder_recipients()
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(distinct u.email), '[]'::jsonb)
    from auth.users u
   where u.email is not null and u.deleted_at is null
     and (exists (select 1 from public.profiles pr where pr.id = u.id and pr.role = 'admin')
          or exists (select 1 from public.profiles pr
                       join public.staff_members sm on sm.user_id = pr.id and sm.status = 'active'
                      where pr.id = u.id and pr.role = 'personal' and sm.tenant_id = public.current_tenant_id()
                        and (public.user_covers_tenant(u.id, 'payroll.review')
                             or public.user_covers_tenant(u.id, 'payroll.approve'))));
$$;
revoke all on function public.compliance_reminder_recipients() from public, anon, authenticated;

-- ¿Hay algún recordatorio por mandar? (para no despertar la función en vano)
create or replace function public.compliance_reminders_pending()
returns boolean
language sql stable security definer
set search_path = public
as $$
  select coalesce((select email_reminders from public.compliance_settings
                    where tenant_id = public.current_tenant_id()), false)
     and public.is_module_enabled('module_rrhh') and public.is_module_enabled('module_declaraciones')
     and exists (select 1 from public.compliance_obligations o
                  where o.tenant_id = public.current_tenant_id() and o.status = 'pending'
                    and public.compliance_threshold(o.due_on - (now() at time zone 'America/Guayaquil')::date) is not null
                    and not exists (select 1 from public.compliance_reminders_sent s
                                     where s.obligation_id = o.id
                                       and s.threshold = public.compliance_threshold(
                                             o.due_on - (now() at time zone 'America/Guayaquil')::date)));
$$;
revoke all on function public.compliance_reminders_pending() from public, anon, authenticated;

-- Lo que hay que avisar hoy (solo service_role, para compliance-reminders).
create or replace function public.compliance_reminders_due(p_limit int)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_today date := (now() at time zone 'America/Guayaquil')::date;
begin
  if not public.compliance_reminders_pending() then
    return jsonb_build_object('items', '[]'::jsonb, 'recipients', '[]'::jsonb);
  end if;
  return jsonb_build_object(
    'business', coalesce((select le.legal_name from public.legal_entities le
                           where le.tenant_id = public.current_tenant_id() and le.is_default), ''),
    'recipients', public.compliance_reminder_recipients(),
    'items', coalesce((select jsonb_agg(x order by x->>'due_on', x->>'kind') from (
        select jsonb_build_object('obligation_id', o.id, 'kind', o.kind, 'legal_name', le.legal_name,
                                  'due_on', o.due_on, 'days_left', o.due_on - v_today,
                                  'threshold', public.compliance_threshold(o.due_on - v_today),
                                  'per_person', o.employee_id is not null) as x
          from public.compliance_obligations o
          join public.legal_entities le on le.id = o.legal_entity_id
         where o.tenant_id = public.current_tenant_id() and o.status = 'pending'
           and public.compliance_threshold(o.due_on - v_today) is not null
           and not exists (select 1 from public.compliance_reminders_sent s
                            where s.obligation_id = o.id and s.threshold = public.compliance_threshold(o.due_on - v_today))
         order by o.due_on
         limit greatest(1, least(p_limit, 500))) t), '[]'::jsonb));
end $$;
revoke all on function public.compliance_reminders_due(int) from public, anon, authenticated;
grant execute on function public.compliance_reminders_due(int) to service_role;

create or replace function public.compliance_reminders_mark_sent(p_items jsonb)
returns int
language plpgsql security definer
set search_path = public
as $$
declare v_n int;
begin
  insert into public.compliance_reminders_sent (obligation_id, threshold)
  select (i->>'obligation_id')::uuid, (i->>'threshold')::int
    from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) i
   where public.try_uuid(i->>'obligation_id') is not null and public.try_int(i->>'threshold') is not null
     and exists (select 1 from public.compliance_obligations o where o.id = (i->>'obligation_id')::uuid)
  on conflict do nothing;
  get diagnostics v_n = row_count;
  return v_n;
end $$;
revoke all on function public.compliance_reminders_mark_sent(jsonb) from public, anon, authenticated;
grant execute on function public.compliance_reminders_mark_sent(jsonb) to service_role;

-- El resultado de un envío (solo service_role): cuántos salieron y por qué
-- no, sin las direcciones.
create or replace function public.compliance_reminders_record(p jsonb)
returns void
language plpgsql security definer
set search_path = public
as $$
begin
  update public.compliance_settings
     set last_reminder_at = now(), last_reminder_ok = coalesce((p->>'ok')::boolean, false),
         last_reminder_note = left(nullif(btrim(coalesce(p->>'note', '')), ''), 300)
   where tenant_id = public.current_tenant_id();
end $$;
revoke all on function public.compliance_reminders_record(jsonb) from public, anon, authenticated;
grant execute on function public.compliance_reminders_record(jsonb) to service_role;

-- Cada día: el calendario un año adelante y, si hay qué avisar, la función
-- de los correos.
create or replace function public.compliance_daily()
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  c_back_days  constant int := 31;
  c_ahead_days constant int := 400;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
begin
  if public.compliance_start_on() is null then
    return;
  end if;
  perform public.compliance_sync(v_today - c_back_days, v_today + c_ahead_days);
  perform public.jobs_dispatch('compliance-reminders');
end $$;
revoke all on function public.compliance_daily() from public, anon, authenticated;

-- jobs_dispatch (G10) también despierta compliance-reminders, y
-- receipt-cleanup por los comprobantes descartados de G14.
create or replace function public.jobs_dispatch(p_function text)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_base  text;
  v_token text;
begin
  if p_function not in ('sri-invoices', 'receipt-cleanup', 'compliance-reminders') then
    return;
  end if;
  -- Solo si hay algo que hacer: la cola del SRI, archivos por borrar o
  -- recordatorios por mandar.
  if p_function = 'sri-invoices' and (not public.is_module_enabled('module_facturacion')
     or cardinality(public.sri_due_invoices(1)) = 0) then
    return;
  end if;
  if p_function = 'receipt-cleanup'
     and not exists (select 1 from public.receipt_cleanup_queue where processed_at is null)
     and jsonb_array_length(public.invoices_expired(1)) = 0
     and jsonb_array_length(public.employee_documents_to_remove(1)) = 0
     and jsonb_array_length(public.compliance_receipts_to_remove(1)) = 0 then
    return;
  end if;
  if p_function = 'compliance-reminders' and not public.compliance_reminders_pending() then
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

-- 08:00 de Quito (13:00 UTC).
do $$
begin
  if exists (select 1 from cron.job where jobname = 'compliance-daily') then
    perform cron.unschedule('compliance-daily');
  end if;
  perform cron.schedule('compliance-daily', '0 13 * * *', $c$select public.compliance_daily()$c$);
end $$;
