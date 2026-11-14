-- =====================================================================
-- G14b · Anexo RDEP, formulario 107 y CSV de Salarios en Línea (R27;
-- docs/21 G14, docs/25 §5.5).
--
-- Lo que se presenta una vez al año (o por periodo de décimos y de
-- utilidades), preparado con las nóminas cerradas:
--   · employee_tax_years: por persona y año, el desglose de la proyección de
--     gastos personales (SRI-GP) y lo que trae de antes del sistema con este
--     mismo empleador (lo ganado, el aporte, los décimos, los fondos y lo
--     retenido);
--   · rdep_dataset: cada casilla del anexo RDEP («Esquema RDEP 2023») con
--     las mismas reglas del IR de la nómina (ir_exemptions e
--     ir_personal_expense_rebate, compartidas con G12);
--   · el formulario 107 de cada persona sale de la misma fila congelada: lo
--     imprime RRHH y cada persona ve el suyo en Mi ficha cuando contabilidad
--     aprueba el anexo;
--   · mdt_dataset: las filas del CSV de décimo tercero, décimo cuarto y
--     utilidades para Salarios en Línea. El encabezado es el del archivo de
--     ejemplo que el contador baja del portal (compliance_templates): no se
--     publica fuera y no se inventa;
--   · las cuatro declaraciones pasan por los mismos cuatro ojos de G14a. El
--     archivo (el XML comprimido o el CSV) lo arma la Edge Function
--     `compliance-files` con los datos congelados que entrega la base;
--     generarlo pide un motivo y deja huella, y la base guarda su huella
--     SHA-256 (y el contenido) hasta que se presenta.
-- Lo que la ley no aclara queda marcado como PROBABLE para el contador
-- (qué rubros de la liquidación van en cada casilla, pregunta 39 de
-- docs/25 §8).
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Los datos del IR de cada año: el desglose del SRI-GP y lo de antes del
--    sistema con este empleador
-- ---------------------------------------------------------------------
create table if not exists public.employee_tax_years (
  employee_id           uuid not null references public.employees(id) on delete cascade,
  tenant_id             uuid not null default public.current_tenant_id()
                        references public.tenants(id) on delete cascade,
  year                  int not null check (year between 2016 and 2100),
  gp_housing            numeric(12,2) not null default 0 check (gp_housing >= 0),
  gp_health             numeric(12,2) not null default 0 check (gp_health >= 0),
  gp_education          numeric(12,2) not null default 0 check (gp_education >= 0),
  gp_food               numeric(12,2) not null default 0 check (gp_food >= 0),
  gp_clothing           numeric(12,2) not null default 0 check (gp_clothing >= 0),
  gp_tourism            numeric(12,2) not null default 0 check (gp_tourism >= 0),
  opening_gross         numeric(12,2) not null default 0 check (opening_gross >= 0),
  opening_other_taxable numeric(12,2) not null default 0 check (opening_other_taxable >= 0),
  opening_iess          numeric(12,2) not null default 0 check (opening_iess >= 0),
  opening_d13           numeric(12,2) not null default 0 check (opening_d13 >= 0),
  opening_d14           numeric(12,2) not null default 0 check (opening_d14 >= 0),
  opening_reserve       numeric(12,2) not null default 0 check (opening_reserve >= 0),
  opening_withheld      numeric(12,2) not null default 0 check (opening_withheld >= 0),
  -- Lo de otros empleadores y la proyección de gastos de la ficha cuando la
  -- ficha pasa a otro año (el anexo de ese año los lee de aquí; rdep-2).
  other_income          numeric(12,2) not null default 0 check (other_income >= 0),
  other_iess            numeric(12,2) not null default 0 check (other_iess >= 0),
  other_withheld        numeric(12,2) not null default 0 check (other_withheld >= 0),
  projection_total      numeric(12,2) check (projection_total is null or projection_total >= 0),
  updated_at            timestamptz not null default now(),
  updated_by            uuid,
  primary key (employee_id, year)
);
alter table public.employee_tax_years add column if not exists other_income numeric(12,2) not null default 0
  check (other_income >= 0);
alter table public.employee_tax_years add column if not exists other_iess numeric(12,2) not null default 0
  check (other_iess >= 0);
alter table public.employee_tax_years add column if not exists other_withheld numeric(12,2) not null default 0
  check (other_withheld >= 0);
alter table public.employee_tax_years add column if not exists projection_total numeric(12,2)
  check (projection_total is null or projection_total >= 0);
comment on table public.employee_tax_years is
  'G14b: por persona y año, el desglose de la proyección de gastos personales (SRI-GP) y lo de antes del sistema con este empleador (para el anexo RDEP y el 107).';
alter table public.employee_tax_years enable row level security;
revoke all on public.employee_tax_years from anon;
revoke insert, update, delete, truncate on public.employee_tax_years from authenticated;
drop policy if exists employee_tax_years_read on public.employee_tax_years;
create policy employee_tax_years_read on public.employee_tax_years for select to authenticated using (
  tenant_id = public.current_tenant_id() and (select public.has_confidentiality())
  and ((select public.has_tenant_permission('payroll.review'))
       or (select public.has_tenant_permission('payroll.approve'))));

-- Cuando la ficha pasa a otro año del IR, lo de otros empleadores y la
-- proyección de gastos del año que termina se guardan en ese año: el anexo
-- de ese año los lee de aquí y no de la ficha de hoy (rdep-2).
create or replace function public.employee_tax_year_archive_trigger()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if old.ir_year is not null and new.ir_year is distinct from old.ir_year then
    insert into public.employee_tax_years (employee_id, tenant_id, year, other_income, other_iess, other_withheld,
                                           projection_total, updated_at, updated_by)
    select old.employee_id, e.tenant_id, old.ir_year, coalesce(old.ir_other_income, 0), coalesce(old.ir_other_iess, 0),
           coalesce(old.ir_other_withheld, 0), old.ir_personal_expenses, now(), auth.uid()
      from public.employees e where e.id = old.employee_id
    on conflict (employee_id, year) do update
       set other_income = excluded.other_income, other_iess = excluded.other_iess,
           other_withheld = excluded.other_withheld, projection_total = excluded.projection_total,
           updated_at = now(), updated_by = auth.uid();
  end if;
  return null;
end $$;
revoke all on function public.employee_tax_year_archive_trigger() from public, anon, authenticated;
drop trigger if exists trg_employee_tax_year_archive on public.employee_payroll;
create trigger trg_employee_tax_year_archive
  after update of ir_year on public.employee_payroll
  for each row execute function public.employee_tax_year_archive_trigger();

-- Las claves de los montos del año (una sola lista para guardar y leer).
create or replace function public.employee_tax_year_keys()
returns text[]
language sql immutable
set search_path = ''
as $$
  select array['gp_housing', 'gp_health', 'gp_education', 'gp_food', 'gp_clothing', 'gp_tourism',
               'opening_gross', 'opening_other_taxable', 'opening_iess', 'opening_d13', 'opening_d14',
               'opening_reserve', 'opening_withheld', 'other_income', 'other_iess', 'other_withheld'];
$$;
revoke all on function public.employee_tax_year_keys() from public, anon, authenticated;

-- Guardar los datos de un año (RRHH; lo propio, otra persona, D35). El total
-- de gastos personales de la ficha (G09, el que usa la nómina) es la suma
-- del desglose cuando el año es el de la ficha.
create or replace function public.save_employee_tax_year(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_amount constant numeric := 1000000;
  c_first_year constant int := 2016;
  v_guard jsonb := public.rrhh_guard('hr.manage');
  v_emp   uuid := public.try_uuid(p->>'employee_id');
  v_year  int := public.try_int(p->>'year');
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_k     text;
  v_v     numeric;
  v_vals  jsonb := '{}'::jsonb;
  v_old   jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if not exists (select 1 from public.employees where id = v_emp and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe.');
  end if;
  if public.is_own_employee(v_emp) then
    return public.own_employee_refusal();
  end if;
  if v_year is null or v_year < c_first_year or v_year > extract(year from v_today)::int then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige un año que ya empezó.');
  end if;
  -- Lo de un año ya presentado en el anexo no cambia (se corrige el anexo).
  if exists (select 1 from public.compliance_filings f
               join public.compliance_filing_payloads pl on pl.filing_id = f.id
              where f.tenant_id = public.current_tenant_id() and f.kind = 'sri_rdep'
                and f.period_start = make_date(v_year, 1, 1) and f.status in ('approved', 'filed', 'closed')
                and f.version = (select max(f2.version) from public.compliance_filings f2
                                  where f2.tenant_id = f.tenant_id and f2.kind = f.kind
                                    and f2.legal_entity_id = f.legal_entity_id and f2.period_start = f.period_start)
                and exists (select 1 from jsonb_array_elements(pl.dataset->'rows') r
                             where (r->>'employee_id')::uuid = v_emp)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'El anexo RDEP de ese año ya está aprobado o presentado: para cambiar estos datos, devuélvelo o corrígelo.');
  end if;
  foreach v_k in array public.employee_tax_year_keys() loop
    if p ? v_k and jsonb_typeof(p->v_k) not in ('number', 'string', 'null') then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Los valores van en números.');
    end if;
    v_v := coalesce(public.try_numeric(p->>v_k), 0);
    if v_v < 0 or v_v > c_max_amount or v_v <> round(v_v, 2) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Los valores van de 0 hacia arriba, con dos decimales como máximo.');
    end if;
    v_vals := v_vals || jsonb_build_object(v_k, v_v);
  end loop;
  -- Del año en curso de la ficha, lo de otros empleadores es el de la ficha
  -- (lo usa la nómina): aquí solo se copia; el de un año pasado se escribe
  -- aquí (rdep-2).
  if exists (select 1 from public.employee_payroll where employee_id = v_emp and ir_year = v_year) then
    select v_vals || jsonb_build_object('other_income', ep.ir_other_income, 'other_iess', ep.ir_other_iess,
                                        'other_withheld', ep.ir_other_withheld)
      into v_vals from public.employee_payroll ep where ep.employee_id = v_emp;
  end if;
  select to_jsonb(t) - array['employee_id', 'tenant_id', 'year', 'updated_at', 'updated_by'] into v_old
    from public.employee_tax_years t where employee_id = v_emp and year = v_year;
  insert into public.employee_tax_years (employee_id, year, gp_housing, gp_health, gp_education, gp_food, gp_clothing,
    gp_tourism, opening_gross, opening_other_taxable, opening_iess, opening_d13, opening_d14, opening_reserve,
    opening_withheld, other_income, other_iess, other_withheld, updated_at, updated_by)
  values (v_emp, v_year,
    (v_vals->>'gp_housing')::numeric, (v_vals->>'gp_health')::numeric, (v_vals->>'gp_education')::numeric,
    (v_vals->>'gp_food')::numeric, (v_vals->>'gp_clothing')::numeric, (v_vals->>'gp_tourism')::numeric,
    (v_vals->>'opening_gross')::numeric, (v_vals->>'opening_other_taxable')::numeric,
    (v_vals->>'opening_iess')::numeric, (v_vals->>'opening_d13')::numeric, (v_vals->>'opening_d14')::numeric,
    (v_vals->>'opening_reserve')::numeric, (v_vals->>'opening_withheld')::numeric,
    (v_vals->>'other_income')::numeric, (v_vals->>'other_iess')::numeric, (v_vals->>'other_withheld')::numeric,
    now(), auth.uid())
  on conflict (employee_id, year) do update set
    gp_housing = excluded.gp_housing, gp_health = excluded.gp_health, gp_education = excluded.gp_education,
    gp_food = excluded.gp_food, gp_clothing = excluded.gp_clothing, gp_tourism = excluded.gp_tourism,
    opening_gross = excluded.opening_gross, opening_other_taxable = excluded.opening_other_taxable,
    opening_iess = excluded.opening_iess, opening_d13 = excluded.opening_d13, opening_d14 = excluded.opening_d14,
    opening_reserve = excluded.opening_reserve, opening_withheld = excluded.opening_withheld,
    other_income = excluded.other_income, other_iess = excluded.other_iess, other_withheld = excluded.other_withheld,
    updated_at = now(), updated_by = auth.uid();
  -- La proyección de la ficha es la suma del desglose (una sola fuente),
  -- salvo que el desglose venga vacío: entonces no se toca (rdep-3).
  if (v_vals->>'gp_housing')::numeric + (v_vals->>'gp_health')::numeric + (v_vals->>'gp_education')::numeric
     + (v_vals->>'gp_food')::numeric + (v_vals->>'gp_clothing')::numeric + (v_vals->>'gp_tourism')::numeric > 0 then
    update public.employee_payroll
       set ir_personal_expenses = (v_vals->>'gp_housing')::numeric + (v_vals->>'gp_health')::numeric
                                  + (v_vals->>'gp_education')::numeric + (v_vals->>'gp_food')::numeric
                                  + (v_vals->>'gp_clothing')::numeric + (v_vals->>'gp_tourism')::numeric,
           updated_at = now()
     where employee_id = v_emp and ir_year = v_year;
  end if;
  perform public.log_audit('payroll.tax_year_saved', 'employee', v_emp::text,
    jsonb_build_object('year', v_year, 'before', v_old, 'after', v_vals));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.save_employee_tax_year(jsonb) from public, anon;
grant execute on function public.save_employee_tax_year(jsonb) to authenticated;

-- Los datos de un año de una persona, para el formulario (RRHH o nómina).
create or replace function public.employee_tax_year_detail(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.rrhh_guard('hr.manage');
  v_emp   uuid := public.try_uuid(p->>'employee_id');
  v_year  int := public.try_int(p->>'year');
  v_row   jsonb;
  v_ficha boolean;
begin
  if v_guard is not null then
    v_guard := public.rrhh_guard('payroll.review');
    if v_guard is not null then
      v_guard := public.rrhh_guard('payroll.approve');
    end if;
  end if;
  if v_guard is not null then return v_guard; end if;
  if not exists (select 1 from public.employees where id = v_emp and tenant_id = public.current_tenant_id())
     or v_year is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe.');
  end if;
  select to_jsonb(t) - array['tenant_id'] into v_row
    from public.employee_tax_years t where employee_id = v_emp and year = v_year;
  -- Del año en curso de la ficha, lo de otros empleadores es el de la ficha:
  -- el formulario lo muestra sin dejar cambiarlo (rdep-2).
  v_ficha := exists (select 1 from public.employee_payroll where employee_id = v_emp and ir_year = v_year);
  if v_ficha then
    select coalesce(v_row, '{}'::jsonb) || jsonb_build_object('other_income', ep.ir_other_income,
             'other_iess', ep.ir_other_iess, 'other_withheld', ep.ir_other_withheld)
      into v_row from public.employee_payroll ep where ep.employee_id = v_emp;
  end if;
  return jsonb_build_object('ok', true, 'year', v_year, 'data', v_row, 'other_from_ficha', v_ficha,
    'ficha', (select jsonb_build_object('ir_year', ir_year, 'ir_personal_expenses', ir_personal_expenses)
                from public.employee_payroll where employee_id = v_emp));
end $$;
revoke all on function public.employee_tax_year_detail(jsonb) from public, anon;
grant execute on function public.employee_tax_year_detail(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 2) El anexo RDEP de un RUC y un año: una fila por persona con cada casilla
--    del esquema, de las nóminas cerradas del año (y lo de antes del
--    sistema), con las mismas reglas del IR que la nómina (G12).
-- ---------------------------------------------------------------------
create or replace function public.rdep_dataset(p_entity uuid, p_year int)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max_id_chars constant int := 13;
  v_from   date := make_date(p_year, 1, 1);
  v_to     date := make_date(p_year, 12, 31);
  v_le     public.legal_entities%rowtype;
  v_first  date;
  v_rows   jsonb := '[]'::jsonb;
  v_block  jsonb := '[]'::jsonb;
  v_warn   jsonb := '[]'::jsonb;
  v_e      record;
  v_t      public.employee_tax_years%rowtype;
  v_p      public.employee_payroll%rowtype;
  v_s      public.employee_sensitive%rowtype;
  v_sl     record;
  v_ot     record;
  v_term   jsonb;
  v_ex     jsonb;
  v_reb    jsonb;
  v_ir_ok  boolean;
  v_name   text;
  v_suel   numeric; v_sob numeric; v_part numeric; v_int numeric; v_d13 numeric; v_d14 numeric; v_fr numeric;
  v_sd     numeric; v_otros numeric; v_ing numeric; v_iess numeric; v_iess_o numeric; v_gp numeric;
  v_ex_dis numeric; v_ex_ter numeric; v_net numeric; v_base numeric; v_tax numeric; v_rebate numeric;
  v_ret    numeric; v_ret_o numeric;
  v_branch uuid;
  v_estab  text;
  v_dis    text;
  v_here_from  date;
  v_first_slip date;
  v_opening    boolean;
  v_consol     boolean;
  v_proj       numeric;
  v_min_pct    numeric := (select min((x->>'from_pct')::numeric)
                             from jsonb_array_elements(public.legal_param('ir_disability_exemption_table', v_to)) x);
begin
  select * into v_le from public.legal_entities where id = p_entity and tenant_id = public.current_tenant_id();
  if v_le.id is null then
    return null;
  end if;
  if v_le.ruc is null or v_le.ruc !~ '^[0-9]{13}$' or right(v_le.ruc, 3) <> '001' then
    v_block := v_block || to_jsonb('El RUC del anexo tiene que tener 13 dígitos y terminar en 001 (el de la matriz).'::text);
  end if;
  -- Los meses desde la primera nómina del año tienen que estar cerrados; lo
  -- de antes del sistema llega como saldo inicial de cada persona (y si
  -- falta, se bloquea por persona; revisión de G14b, rdep-1).
  select min(period) into v_first from public.payroll_runs
   where tenant_id = public.current_tenant_id() and period between v_from and v_to;
  if v_first is null then
    v_warn := v_warn || to_jsonb(format('No hay nóminas de %s en el sistema: el anexo sale solo con los saldos de antes del sistema.', p_year));
  else
    v_block := v_block || public.compliance_runs_blockers(v_first, make_date(p_year, 12, 1), p_entity);
  end if;

  for v_e in
    select e.* from public.employees e
     where e.tenant_id = public.current_tenant_id()
       and (exists (select 1 from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
                     where s.employee_id = e.id and r.status = 'closed' and r.period between v_from and v_to
                       and public.slip_legal_entity(s.id) = p_entity)
            -- La liquidación, del RUC del día de la salida (la historia; mdt-4).
            or exists (select 1 from public.employee_terminations t
                        where t.employee_id = e.id and t.status = 'paid' and t.paid_on between v_from and v_to
                          and public.employee_entity_on(e.id, t.terminated_on) = p_entity)
            or exists (select 1 from public.profit_sharing_lines pl join public.profit_sharing_runs pr on pr.id = pl.run_id
                        where pl.employee_id = e.id and pr.legal_entity_id = p_entity and pr.status = 'paid'
                          and pr.paid_on between v_from and v_to)
            -- El saldo de antes del sistema es del RUC donde empezó el año (rdep-4).
            or exists (select 1 from public.employee_tax_years ty
                        where ty.employee_id = e.id and ty.year = p_year
                          and ty.opening_gross + ty.opening_other_taxable + ty.opening_withheld > 0
                          and public.employee_entity_on(e.id, greatest(v_from, e.hired_on)) = p_entity))
     order by e.last_names, e.first_names, e.id
  loop
    select * into v_t from public.employee_tax_years where employee_id = v_e.id and year = p_year;
    select * into v_p from public.employee_payroll where employee_id = v_e.id;
    select * into v_s from public.employee_sensitive where employee_id = v_e.id;
    v_name := v_e.first_names || ' ' || v_e.last_names;
    v_ir_ok := v_p.ir_year = p_year;
    -- Dónde estuvo en el año (la historia): el saldo de antes del sistema es
    -- del RUC donde empezó; el SRI-GP y lo de los otros RUC del negocio, del
    -- RUC donde terminó, que es el que consolidó la retención (rdep-4, rdep-5).
    v_opening := public.employee_entity_on(v_e.id, greatest(v_from, coalesce(
                   (select min(c.c_from) from public.employee_contracts(v_e.id) c where c.c_to >= v_from), v_from)))
                 = p_entity;
    v_consol := public.employee_entity_on(v_e.id, least(v_to, coalesce(
                  (select max(c.c_to) from public.employee_contracts(v_e.id) c where c.c_from <= v_to), v_to)))
                = p_entity;
    -- Las nóminas cerradas del año en este RUC: la base del IESS del rol va
    -- en sueldos (suelSal); lo gravado sin aporte, en sobresueldos (rdep-6).
    select coalesce(sum(s.gross), 0) as suel,
           coalesce(sum(s.inc), 0) - coalesce(sum(s.gross), 0) as rest,
           coalesce(sum(s.d13), 0) as d13, coalesce(sum(s.d14), 0) as d14, coalesce(sum(s.prior), 0) as prior,
           coalesce(sum(s.fr), 0) as fr, coalesce(sum(s.iess), 0) as iess, coalesce(sum(s.ret), 0) as ret,
           min(s.period) as first_period
      into v_sl
      from (select s.gross, r.period,
                   coalesce(sum(l.amount) filter (where l.side = 'income'), 0) as inc,
                   coalesce(sum(l.amount) filter (where l.concept in ('d13_monthly', 'd13_accumulated')), 0) as d13,
                   coalesce(sum(l.amount) filter (where l.concept in ('d14_monthly', 'd14_accumulated')), 0) as d14,
                   coalesce(sum(l.amount) filter (where l.concept = 'decimos_prior'), 0) as prior,
                   coalesce(sum(l.amount) filter (where l.concept = 'reserve_fund_monthly'), 0) as fr,
                   coalesce(sum(l.amount) filter (where l.concept = 'iess_personal'), 0) as iess,
                   coalesce(sum(l.amount) filter (where l.concept = 'income_tax'), 0) as ret
              from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
              left join public.payroll_lines l on l.slip_id = s.id
             where s.employee_id = v_e.id and r.status = 'closed' and r.period between v_from and v_to
               and public.slip_legal_entity(s.id) = p_entity
             group by s.id, s.gross, r.period) s;
    -- Los meses de antes del sistema en este RUC: con su saldo (aunque sea
    -- cero), o el anexo sale corto (rdep-1).
    select min(greatest(x.span_from, v_from)) into v_here_from
      from public.staff_spans(public.current_tenant_id()) x
     where x.employee_id = v_e.id and x.legal_entity_id = p_entity and x.span_from <= v_to and x.span_to >= v_from;
    v_first_slip := v_sl.first_period;
    if v_first_slip is not null and v_here_from is not null and date_trunc('month', v_here_from)::date < v_first_slip
       and (v_t.employee_id is null or not v_opening) then
      v_block := v_block || to_jsonb(format('A %s le faltan los meses de antes del sistema (desde el %s): cárgalos en RRHH → Declaraciones → Anexo RDEP, «Lo de antes del sistema», aunque sean cero.',
                                            v_name, to_char(v_here_from, 'DD/MM/YYYY')));
    end if;
    -- Lo de la liquidación pagada en el año (D34): los décimos en su casilla;
    -- las vacaciones y otros ingresos, gravados (sin aporte al IESS); el
    -- desahucio y las indemnizaciones, en «otros ingresos que no son renta
    -- gravada» (PROBABLE, pregunta 39 de docs/25 §8).
    select jsonb_build_object(
             'd13', coalesce(sum(l.amount) filter (where l.concept in ('d13_proportional', 'd13_previous')), 0),
             'd14', coalesce(sum(l.amount) filter (where l.concept in ('d14_proportional', 'd14_previous')), 0),
             'taxable', coalesce(sum(l.amount) filter (where l.concept in ('vacation_unused', 'vacation_proportional',
                                                                            'vacation_art74_surcharge', 'other_income')), 0),
             'exempt', coalesce(sum(l.amount) filter (where l.concept in ('desahucio', 'dismissal_indemnity',
                                                        'ineffective_dismissal_indemnity', 'disability_indemnity')), 0),
             'other', coalesce(sum(l.amount) filter (where l.concept not in ('d13_proportional', 'd13_previous',
                        'd14_proportional', 'd14_previous', 'vacation_unused', 'vacation_proportional',
                        'vacation_art74_surcharge', 'other_income', 'desahucio', 'dismissal_indemnity',
                        'ineffective_dismissal_indemnity', 'disability_indemnity')), 0))
      into v_term
      from public.employee_terminations t join public.employee_termination_lines l on l.termination_id = t.id
     where t.employee_id = v_e.id and t.status = 'paid' and t.paid_on between v_from and v_to
       and public.employee_entity_on(v_e.id, t.terminated_on) = p_entity and l.side = 'income';
    if (v_term->>'other')::numeric > 0 then
      v_block := v_block || to_jsonb(format('La liquidación de %s tiene un rubro que el anexo no sabe dónde poner: revísalo con el contador.', v_name));
    end if;
    -- Las utilidades y el salario digno pagados en el año por este RUC.
    select coalesce(sum(pl.share_total), 0), coalesce(sum(pl.sd_compensation), 0)
      into v_part, v_sd
      from public.profit_sharing_lines pl join public.profit_sharing_runs pr on pr.id = pl.run_id
     where pl.employee_id = v_e.id and pr.legal_entity_id = p_entity and pr.status = 'paid'
       and pr.paid_on between v_from and v_to;

    v_suel := round(v_sl.suel + case when v_opening then coalesce(v_t.opening_gross, 0) else 0 end, 2);
    v_sob := round(greatest(0, v_sl.rest - v_sl.d13 - v_sl.d14 - v_sl.prior - v_sl.fr)
                   + case when v_opening then coalesce(v_t.opening_other_taxable, 0) else 0 end
                   + (v_term->>'taxable')::numeric, 2);
    -- Lo de otros empleadores: del año del anexo (la ficha si sigue en ese
    -- año; si no, lo que se guardó de ese año; rdep-2).
    v_int := case when v_ir_ok then coalesce(v_p.ir_other_income, 0) else coalesce(v_t.other_income, 0) end;
    v_iess_o := case when v_ir_ok then coalesce(v_p.ir_other_iess, 0) else coalesce(v_t.other_iess, 0) end;
    v_ret_o := case when v_ir_ok then coalesce(v_p.ir_other_withheld, 0) else coalesce(v_t.other_withheld, 0) end;
    -- Los otros RUC del negocio en el año: el RUC donde terminó los suma como
    -- otro empleador, porque su nómina retuvo con el año completo (rdep-5).
    select coalesce(sum(x.inc - x.excl), 0) as income, coalesce(sum(x.iess), 0) as iess,
           coalesce(sum(x.ret), 0) as ret, count(*) as n
      into v_ot
      from (select coalesce(sum(l.amount) filter (where l.side = 'income'), 0) as inc,
                   coalesce(sum(l.amount) filter (where l.concept in ('d13_monthly', 'd13_accumulated', 'd14_monthly',
                                                                       'd14_accumulated', 'decimos_prior',
                                                                       'reserve_fund_monthly')), 0) as excl,
                   coalesce(sum(l.amount) filter (where l.concept = 'iess_personal'), 0) as iess,
                   coalesce(sum(l.amount) filter (where l.concept = 'income_tax'), 0) as ret
              from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
              left join public.payroll_lines l on l.slip_id = s.id
             where s.employee_id = v_e.id and r.status = 'closed' and r.period between v_from and v_to
               and public.slip_legal_entity(s.id) <> p_entity
             group by s.id) x;
    if v_ot.n > 0 and v_consol then
      v_int := v_int + round(v_ot.income, 2);
      v_iess_o := v_iess_o + round(v_ot.iess, 2);
      v_ret_o := v_ret_o + round(v_ot.ret, 2);
      v_warn := v_warn || to_jsonb(format('%s trabajó en otro RUC del negocio en %s: lo de allá va como otro empleador (la nómina retuvo con el año completo).',
                                          v_name, p_year));
    elsif v_ot.n > 0 then
      v_warn := v_warn || to_jsonb(format('%s terminó %s en otro RUC del negocio: su anexo suma lo de aquí como otro empleador.',
                                          v_name, p_year));
    end if;
    v_d13 := round(v_sl.d13 + v_sl.prior + case when v_opening then coalesce(v_t.opening_d13, 0) else 0 end
                   + (v_term->>'d13')::numeric, 2);
    v_d14 := round(v_sl.d14 + case when v_opening then coalesce(v_t.opening_d14, 0) else 0 end
                   + (v_term->>'d14')::numeric, 2);
    if v_sl.prior > 0 then
      v_warn := v_warn || to_jsonb(format('Los décimos de meses anteriores al sistema de %s (%s) van en el décimo tercero: si alguno era décimo cuarto, ajústalo con el contador.',
                                          v_name, v_sl.prior));
    end if;
    v_fr := round(v_sl.fr + case when v_opening then coalesce(v_t.opening_reserve, 0) else 0 end, 2);
    v_otros := round((v_term->>'exempt')::numeric, 2);
    v_ing := v_suel + v_sob + v_part;
    v_iess := round(v_sl.iess + case when v_opening then coalesce(v_t.opening_iess, 0) else 0 end, 2);
    -- Los gastos personales (SRI-GP) van solo en el RUC que consolidó.
    v_gp := case when v_consol then coalesce(v_t.gp_housing + v_t.gp_health + v_t.gp_education + v_t.gp_food
                                             + v_t.gp_clothing + v_t.gp_tourism, 0) else 0 end;
    v_proj := case when v_ir_ok then v_p.ir_personal_expenses else v_t.projection_total end;
    if v_consol and coalesce(v_proj, 0) > 0 and v_t.employee_id is null then
      v_block := v_block || to_jsonb(format('Falta el desglose de la proyección de gastos personales de %s (%s): RRHH → Declaraciones → Anexo RDEP.',
                                            v_name, p_year));
    elsif v_consol and v_t.employee_id is not null and v_proj is not null and v_gp <> v_proj then
      -- Una sola fuente: el desglose y la proyección de la ficha (rdep-3).
      v_block := v_block || to_jsonb(format('El desglose de gastos personales de %s (%s) no coincide con la proyección de su ficha (%s): corrige uno de los dos.',
                                            v_name, v_gp, v_proj));
    end if;
    -- Exoneraciones (la mayor, como en la nómina; el anexo informa solo esa)
    -- y la rebaja por gastos personales con las cargas al cierre del año.
    v_ex := public.ir_exemptions(v_e.id, v_to, v_to);
    v_ex_ter := (v_ex->>'senior')::numeric;
    v_ex_dis := (v_ex->>'disability')::numeric;
    if v_ex_dis >= v_ex_ter then v_ex_ter := 0; else v_ex_dis := 0; end if;
    v_net := v_ing + v_int - v_iess - v_iess_o;
    -- La exoneración no deja la base negativa: se informa hasta la base.
    v_ex_dis := round(least(v_ex_dis, greatest(0, v_net)), 2);
    v_ex_ter := round(least(v_ex_ter, greatest(0, v_net)), 2);
    v_base := greatest(0, round(v_net - v_ex_dis - v_ex_ter, 2));
    v_tax := public.payroll_income_tax(v_base, v_to);
    v_reb := public.ir_personal_expense_rebate(v_e.id, v_gp, v_from, v_to);
    v_rebate := least(v_tax, (v_reb->>'rebate')::numeric);
    v_ret := round(v_sl.ret + case when v_opening then coalesce(v_t.opening_withheld, 0) else 0 end, 2);
    -- El establecimiento y Galápagos: la sucursal de la persona en ESTE RUC
    -- (el último rol; si no, su último tramo aquí), nunca la de hoy (rdep-11).
    select s.branch_id into v_branch
      from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
     where s.employee_id = v_e.id and r.status = 'closed' and r.period between v_from and v_to
       and public.slip_legal_entity(s.id) = p_entity
     order by r.period desc limit 1;
    if v_branch is null then
      v_branch := public.employee_branch_on(v_e.id, (
        select max(least(x.span_to, v_to)) from public.staff_spans(public.current_tenant_id()) x
         where x.employee_id = v_e.id and x.legal_entity_id = p_entity and x.span_from <= v_to));
    end if;
    select sre.code into v_estab from public.sri_establishments sre
     where sre.branch_id = v_branch and sre.legal_entity_id = p_entity;
    if v_estab is null then
      v_block := v_block || to_jsonb(format('La sucursal de %s en este RUC no tiene código de establecimiento del SRI (Configuración → Facturación).', v_name));
    end if;
    if v_e.id_type = 'pasaporte' and char_length(v_e.id_number) > c_max_id_chars then
      v_block := v_block || to_jsonb(format('El pasaporte de %s pasa de %s caracteres: el anexo no lo admite.', v_name, c_max_id_chars));
    end if;
    v_dis := case when coalesce(v_s.disability_substitute, false) then '03'
                  when coalesce(v_s.disability, false) then '02' else '01' end;
    -- Sin decir qué dato es (la condición de sustituto es de salud; seg-1).
    if (v_dis = '03' and (v_s.substituted_id is null or v_s.substituted_id_type is null))
       or (v_dis <> '01' and coalesce(v_s.disability_pct, 0) < coalesce(v_min_pct, 0)) then
      v_block := v_block || to_jsonb(format('A %s le falta un dato que el anexo pide de sus datos sensibles (RRHH → Personal, datos sensibles).', v_name));
    end if;
    v_rows := v_rows || jsonb_build_object(
      'employee_id', v_e.id,
      'galapagos', (select labor_region from public.branches where id = v_branch) = 'insular',
      'catastrophic', (v_reb->>'special')::boolean,
      'dependents', (v_reb->>'dependents')::int,
      'idType', case v_e.id_type when 'pasaporte' then 'P' else 'C' end, 'id', v_e.id_number,
      'lastNames', v_e.last_names, 'firstNames', v_e.first_names, 'establishment', coalesce(v_estab, ''),
      'disabilityType', v_dis,
      'disabilityPct', case when v_dis = '01' then 0 else round(coalesce(v_s.disability_pct, 0))::int end,
      'disabledIdType', case when v_dis = '03' then case v_s.substituted_id_type when 'pasaporte' then 'P' else 'C' end
                             else 'N' end,
      'disabledId', case when v_dis = '03' then v_s.substituted_id end,
      'amounts', jsonb_build_object(
        'suelSal', v_suel, 'sobSuelComRemu', v_sob, 'partUtil', v_part, 'intGrabGen', v_int, 'impRentEmpl', 0,
        'decimTer', v_d13, 'decimCuar', v_d14, 'fondoReserva', v_fr, 'salarioDigno', v_sd,
        'otrosIngRenGrav', v_otros, 'ingGravConEsteEmpl', v_ing,
        'apoPerIess', v_iess, 'aporPerIessConOtrosEmpls', v_iess_o,
        'deducVivienda', case when v_consol then coalesce(v_t.gp_housing, 0) else 0 end,
        'deducSalud', case when v_consol then coalesce(v_t.gp_health, 0) else 0 end,
        'deducEducartcult', case when v_consol then coalesce(v_t.gp_education, 0) else 0 end,
        'deducAliement', case when v_consol then coalesce(v_t.gp_food, 0) else 0 end,
        'deducVestim', case when v_consol then coalesce(v_t.gp_clothing, 0) else 0 end,
        'deduccionTurismo', case when v_consol then coalesce(v_t.gp_tourism, 0) else 0 end,
        'exoDiscap', v_ex_dis, 'exoTerEd', v_ex_ter, 'basImp', v_base, 'impRentCaus', v_tax,
        'rebajaGastosPersonales', v_rebate, 'impuestoRentaRebajaGastosPersonales', v_tax - v_rebate,
        'valRetAsuOtrosEmpls', v_ret_o, 'valImpAsuEsteEmpl', 0, 'valRet', v_ret));
    if v_ret + v_ret_o < v_tax - v_rebate then
      v_warn := v_warn || to_jsonb(format('A %s se le retuvo %s y su impuesto del año es %s: revisa con el contador (el 107 lo dice).',
                                          v_name, v_ret + v_ret_o, v_tax - v_rebate));
    elsif v_ret + v_ret_o > v_tax - v_rebate then
      v_warn := v_warn || to_jsonb(format('A %s se le retuvo %s, más que su impuesto del año (%s): lo recupera con su declaración.',
                                          v_name, v_ret + v_ret_o, v_tax - v_rebate));
    end if;
  end loop;
  if exists (select 1 from jsonb_array_elements(v_rows) r where (r->'amounts'->>'otrosIngRenGrav')::numeric > 0
                                                            or (r->'amounts'->>'sobSuelComRemu')::numeric > 0) then
    v_warn := v_warn || to_jsonb('Qué rubros de la liquidación van en cada casilla del anexo es PROBABLE (pregunta 39 de docs/25 §8).'::text);
  end if;
  return jsonb_build_object('rows', v_rows, 'blockers', v_block, 'warnings', v_warn,
    'header', jsonb_build_object('ruc', v_le.ruc, 'legal_name', v_le.legal_name, 'year', p_year),
    'totals', jsonb_build_object(
      'employees', jsonb_array_length(v_rows),
      'income', coalesce((select sum((r->'amounts'->>'ingGravConEsteEmpl')::numeric) from jsonb_array_elements(v_rows) r), 0),
      'tax', coalesce((select sum((r->'amounts'->>'impuestoRentaRebajaGastosPersonales')::numeric)
                         from jsonb_array_elements(v_rows) r), 0),
      'withheld', coalesce((select sum((r->'amounts'->>'valRet')::numeric) from jsonb_array_elements(v_rows) r), 0)));
end $$;
revoke all on function public.rdep_dataset(uuid, int) from public, anon, authenticated;

-- El SRI numera los establecimientos por RUC: cada RUC tiene su 001
-- (revisión de G14b, rdep-12). El RUC sale de la sucursal y se mantiene al
-- día si la sucursal cambia de RUC.
alter table public.sri_establishments add column if not exists legal_entity_id uuid
  references public.legal_entities(id) on delete restrict;
update public.sri_establishments e set legal_entity_id = b.legal_entity_id
  from public.branches b where b.id = e.branch_id and e.legal_entity_id is distinct from b.legal_entity_id;
create or replace function public.sri_establishment_entity_trigger()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  new.legal_entity_id := (select b.legal_entity_id from public.branches b where b.id = new.branch_id);
  return new;
end $$;
revoke all on function public.sri_establishment_entity_trigger() from public, anon, authenticated;
drop trigger if exists trg_sri_establishment_entity on public.sri_establishments;
create trigger trg_sri_establishment_entity
  before insert or update of branch_id on public.sri_establishments
  for each row execute function public.sri_establishment_entity_trigger();
create or replace function public.sri_establishment_branch_trigger()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if new.legal_entity_id is distinct from old.legal_entity_id then
    update public.sri_establishments set legal_entity_id = new.legal_entity_id where branch_id = new.id;
  end if;
  return null;
end $$;
revoke all on function public.sri_establishment_branch_trigger() from public, anon, authenticated;
drop trigger if exists trg_sri_establishment_branch on public.branches;
create trigger trg_sri_establishment_branch
  after update of legal_entity_id on public.branches
  for each row execute function public.sri_establishment_branch_trigger();
alter table public.sri_establishments drop constraint if exists sri_establishments_tenant_id_code_key;
create unique index if not exists sri_establishments_entity_code_uidx
  on public.sri_establishments (legal_entity_id, code);

-- ---------------------------------------------------------------------
-- 3) Salarios en Línea: el encabezado del archivo de ejemplo del portal y
--    las filas de décimo tercero, décimo cuarto y utilidades
-- ---------------------------------------------------------------------
-- El encabezado no se publica fuera del portal: lo sube contabilidad (la
-- primera línea del CSV de ejemplo) y el archivo lo copia tal cual. Cada
-- columna se reconoce por su nombre al generar (compliance-files); una que
-- no se reconoce bloquea el archivo.
create table if not exists public.compliance_templates (
  tenant_id   uuid not null default public.current_tenant_id()
              references public.tenants(id) on delete cascade,
  kind        text not null references public.compliance_kinds(code) on delete restrict,
  header_line text not null check (char_length(header_line) between 3 and 2000 and header_line !~ '[\r\n]'),
  file_name   text check (file_name is null or char_length(file_name) <= 120),
  -- Cómo venía escrito el archivo de ejemplo: el CSV sale igual (mdt-6).
  encoding    text not null default 'windows-1252' check (encoding in ('windows-1252', 'utf-8', 'utf-8-bom')),
  uploaded_by uuid,
  uploaded_at timestamptz not null default now(),
  primary key (tenant_id, kind)
);
alter table public.compliance_templates add column if not exists encoding text not null default 'windows-1252'
  check (encoding in ('windows-1252', 'utf-8', 'utf-8-bom'));
comment on table public.compliance_templates is
  'G14b: la primera línea del CSV de ejemplo de Salarios en Línea (el encabezado que el portal no publica fuera), por tipo de registro.';
alter table public.compliance_templates enable row level security;
revoke all on public.compliance_templates from anon;
revoke insert, update, delete, truncate on public.compliance_templates from authenticated;
drop policy if exists compliance_templates_read on public.compliance_templates;
create policy compliance_templates_read on public.compliance_templates for select to authenticated using (
  tenant_id = public.current_tenant_id() and (select public.has_confidentiality())
  and ((select public.has_tenant_permission('payroll.review'))
       or (select public.has_tenant_permission('payroll.approve'))));

create or replace function public.save_compliance_template(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_header constant int := 2000;
  v_guard  jsonb := public.compliance_guard(array['payroll.approve']);
  v_kind   text := p->>'kind';
  v_header text := btrim(coalesce(p->>'header_line', ''), E' \t\r\n﻿');
  v_name   text := left(regexp_replace(btrim(coalesce(p->>'file_name', '')), '[^A-Za-z0-9._ -]', '_', 'g'), 120);
  v_enc    text := coalesce(nullif(p->>'encoding', ''), 'windows-1252');
begin
  if v_guard is not null then return v_guard; end if;
  if v_enc not in ('windows-1252', 'utf-8', 'utf-8-bom') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'No se reconoce cómo está escrito el archivo de ejemplo (UTF-8 o Windows-1252).');
  end if;
  if v_kind is null or v_kind not in ('mdt_d13_registration', 'mdt_d14_registration', 'mdt_profit_sharing_registration') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el registro (décimo tercero, décimo cuarto o utilidades).');
  end if;
  if char_length(v_header) < 3 or char_length(v_header) > c_max_header or v_header ~ '[\r\n]' or v_header !~ ',' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Pega o sube la primera línea del archivo de ejemplo del portal (los nombres de las columnas, separados por comas).');
  end if;
  insert into public.compliance_templates (kind, header_line, file_name, encoding, uploaded_by, uploaded_at)
  values (v_kind, v_header, nullif(v_name, ''), v_enc, auth.uid(), now())
  on conflict (tenant_id, kind) do update set header_line = excluded.header_line, file_name = excluded.file_name,
    encoding = excluded.encoding, uploaded_by = auth.uid(), uploaded_at = now();
  perform public.log_audit('payroll.compliance.template', 'compliance_template', v_kind,
    jsonb_build_object('kind', v_kind, 'encoding', v_enc));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.save_compliance_template(jsonb) from public, anon;
grant execute on function public.save_compliance_template(jsonb) to authenticated;

-- El periodo de un registro del ministerio: el del décimo tercero (de
-- diciembre a noviembre), el del décimo cuarto de la región o el ejercicio
-- de las utilidades. p_start es el primer día del periodo.
create or replace function public.mdt_period(p_kind text, p_start date, p_region text)
returns daterange
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_year_months constant int := 12;
  v_month int;
begin
  if p_start is null or p_start <> date_trunc('month', p_start)::date then
    return null;
  end if;
  v_month := case p_kind
               when 'mdt_d13_registration' then public.legal_num('d13_period_start_month', p_start)::int
               when 'mdt_d14_registration' then
                 case when p_region in ('sierra', 'amazonia', 'costa', 'insular')
                      then public.legal_num('d14_period_start_month', p_start, 'EC-' || p_region)::int end
               when 'mdt_profit_sharing_registration' then 1 end;
  if v_month is null or extract(month from p_start)::int <> v_month then
    return null;
  end if;
  return daterange(p_start, (p_start + make_interval(months => c_year_months))::date, '[)');
end $$;
revoke all on function public.mdt_period(text, date, text) from public, anon, authenticated;

-- Una fila del CSV: los datos de la ficha que el manual pide. La jornada es
-- la del periodo (la del rol o la de la línea de utilidades), no la de hoy
-- (revisión de G14b, mdt-5); sin ella, la de la ficha.
drop function if exists public.mdt_row(uuid, numeric, numeric, boolean, int, numeric);
create or replace function public.mdt_row(p_employee uuid, p_days numeric, p_amount numeric, p_monthly boolean,
                                          p_dependents int, p_weekly numeric, p_hours numeric)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object(
    'employee_id', e.id,
    'idType', case e.id_type when 'pasaporte' then 'P' else 'C' end, 'id', e.id_number,
    'firstNames', e.first_names, 'lastNames', e.last_names, 'gender', e.gender,
    'sectoralCode', jp.sectoral_code, 'days', round(coalesce(p_days, 0)),
    -- Acreditación si la ficha tiene cuenta bancaria; si no, pago directo.
    'paymentType', case when ep.bank_account_last4 is not null then 'A' else 'P' end,
    'partTime', coalesce(p_hours, ep.hours_per_week) < p_weekly,
    'weeklyHours', case when coalesce(p_hours, ep.hours_per_week) < p_weekly
                        then round(coalesce(p_hours, ep.hours_per_week)) else 0 end,
    'disability', coalesce(es.disability, false), 'monthly', coalesce(p_monthly, false),
    'amount', round(coalesce(p_amount, 0), 2), 'dependents', coalesce(p_dependents, 0), 'withheld', 0)
    from public.employees e join public.employee_payroll ep on ep.employee_id = e.id
    left join public.employee_sensitive es on es.employee_id = e.id
    left join public.job_positions jp on jp.id = e.position_id
   where e.id = p_employee;
$$;
revoke all on function public.mdt_row(uuid, numeric, numeric, boolean, int, numeric, numeric) from public, anon, authenticated;

-- ¿Un rol es de este registro? Su RUC y, en el décimo cuarto, su región:
-- los del rol, aunque la sucursal cambie después (sin región, solo el RUC).
create or replace function public.mdt_slip_in_scope(p_slip uuid, p_entity uuid, p_region text)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select public.slip_legal_entity(s.id) = p_entity
         and (p_region is null or coalesce(nullif(substr(s.snapshot->>'labor_scope', 4), ''), b.labor_region) = p_region)
    from public.payroll_slips s join public.branches b on b.id = s.branch_id
   where s.id = p_slip;
$$;
revoke all on function public.mdt_slip_in_scope(uuid, uuid, text) from public, anon, authenticated;

-- Las líneas de décimos de las liquidaciones pagadas de una persona, con el
-- registro al que van: el RUC y la región del día de la salida (la historia,
-- no el texto del RUC; mdt-4) y los meses que cubren (sus fechas; mdt-2).
create or replace function public.mdt_termination_lines(p_employee uuid, p_concepts text[])
returns table (amount numeric, legal_entity_id uuid, labor_region text, covers_from date, covers_to date)
language sql stable security definer
set search_path = public
as $$
  select l.amount,
         coalesce(public.try_uuid(t.snapshot->>'legal_entity_id'), public.employee_entity_on(t.employee_id, t.terminated_on)),
         coalesce(t.snapshot->>'labor_region',
                  (select b.labor_region from public.branches b
                    where b.id = public.employee_branch_on(t.employee_id, t.terminated_on))),
         -- Sin fechas en la línea (una calculada antes de guardarlas): el
         -- periodo de la salida o, si es del anterior, un año antes.
         coalesce((l.meta->>'from')::date, (x.c_to - interval '1 year' + interval '1 day')::date),
         x.c_to
    from public.employee_terminations t join public.employee_termination_lines l on l.termination_id = t.id
   cross join lateral (select coalesce((l.meta->>'to')::date,
                                       case when l.concept in ('d13_previous', 'd14_previous')
                                            then (t.terminated_on - interval '1 year')::date
                                            else t.terminated_on end) as c_to) x
   where t.employee_id = p_employee and t.status = 'paid' and l.concept = any (p_concepts) and l.amount > 0;
$$;
revoke all on function public.mdt_termination_lines(uuid, text[]) from public, anon, authenticated;

-- Las filas del CSV (las columnas que el manual cita; el archivo usa las
-- que traiga el encabezado del portal). Todo sale del periodo y de su
-- historia, no de la ficha de hoy (revisión de G14b, mdt-2 a mdt-5):
--   · los días y el valor, de los roles cerrados de ese RUC (y de esa región
--     en el décimo cuarto) y de las líneas de la liquidación que van a este
--     registro (el RUC y la región del día de la salida; el periodo, el que
--     dicen sus fechas);
--   · la jornada, la del último rol del periodo (en utilidades, la de su
--     línea);
--   · lo que el sistema no vio no se inventa: meses del periodo antes del
--     sistema, «décimos de meses anteriores», o un décimo acumulado que se
--     pagó en otro RUC, otra región u otro periodo bloquean el registro
--     (pregunta 45 de docs/25 §8).
create or replace function public.mdt_dataset(p_kind text, p_entity uuid, p_start date, p_region text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_back_months constant int := 12;
  v_period  daterange := public.mdt_period(p_kind, p_start, p_region);
  v_d13     boolean := p_kind = 'mdt_d13_registration';
  v_region  text := case when p_kind = 'mdt_d14_registration' then p_region end;
  v_from    date;
  v_to      date;
  v_le      public.legal_entities%rowtype;
  v_rows    jsonb := '[]'::jsonb;
  v_block   jsonb := '[]'::jsonb;
  v_warn    jsonb := '[]'::jsonb;
  v_weekly  numeric;
  v_e       record;
  v_s       record;
  v_q       record;
  v_amount  numeric;
  v_hours   numeric;
  v_run     public.profit_sharing_runs%rowtype;
  v_line    public.profit_sharing_lines%rowtype;
  v_pay     text[];
  v_prov    text;
  v_acc     text;
  v_term    text[];
  v_name    text;
  v_here    date;
  v_missing text;
begin
  select * into v_le from public.legal_entities where id = p_entity and tenant_id = public.current_tenant_id();
  if v_period is null or v_le.id is null then
    return null;
  end if;
  v_from := lower(v_period);
  v_to := upper(v_period) - 1;
  v_weekly := public.legal_num('weekly_hours', v_to);
  if v_le.ruc is null or v_le.ruc !~ '^[0-9]{13}$' then
    v_block := v_block || to_jsonb('El RUC del registro tiene que tener 13 dígitos (Configuración → Negocio).'::text);
  end if;
  if not exists (select 1 from public.compliance_templates where tenant_id = public.current_tenant_id() and kind = p_kind) then
    v_block := v_block || to_jsonb('Falta el encabezado del archivo de ejemplo del portal (Declaraciones → Ajustes).'::text);
  end if;

  if p_kind = 'mdt_profit_sharing_registration' then
    select * into v_run from public.profit_sharing_runs
     where tenant_id = public.current_tenant_id() and legal_entity_id = p_entity
       and fiscal_year = extract(year from v_from)::int and status in ('approved', 'paid')
     order by created_at desc limit 1;
    if v_run.id is null then
      v_block := v_block || to_jsonb('Las utilidades de ese ejercicio no están aprobadas (RRHH → Anual y salidas).'::text);
    else
      for v_line in select * from public.profit_sharing_lines where run_id = v_run.id
                     order by snapshot->>'last_names', snapshot->>'first_names', employee_id loop
        v_rows := v_rows || public.mdt_row(v_line.employee_id, v_line.days_worked, v_line.share_total, false,
                                           v_line.dependents, v_weekly,
                                           public.try_numeric(v_line.snapshot->>'hours_per_week'));
      end loop;
    end if;
  else
    v_pay := case when v_d13 then array['d13_monthly', 'd13_accumulated'] else array['d14_monthly', 'd14_accumulated'] end;
    v_prov := case when v_d13 then 'd13_provision' else 'd14_provision' end;
    v_acc := case when v_d13 then 'd13_accumulated' else 'd14_accumulated' end;
    v_term := case when v_d13 then array['d13_proportional', 'd13_previous'] else array['d14_proportional', 'd14_previous'] end;
    v_block := v_block || public.compliance_runs_blockers(
      greatest(v_from, coalesce((select min(period) from public.payroll_runs
                                  where tenant_id = public.current_tenant_id() and period between v_from and v_to), v_from)),
      date_trunc('month', v_to)::date, p_entity);
    for v_e in
      select e.id, e.first_names || ' ' || e.last_names as name from public.employees e
       where e.tenant_id = public.current_tenant_id()
         and (exists (select 1 from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
                       where s.employee_id = e.id and r.status = 'closed' and r.period between v_from and v_to
                         and public.mdt_slip_in_scope(s.id, p_entity, v_region))
              or exists (select 1 from public.mdt_termination_lines(e.id, v_term) t
                          where t.legal_entity_id = p_entity and (v_region is null or t.labor_region = v_region)
                            and t.covers_to between v_from and v_to))
       order by e.last_names, e.first_names, e.id
    loop
      v_name := v_e.name;
      -- Los roles cerrados de este registro: días, valor, si mensualiza y la
      -- jornada del último (y si cambió dentro del periodo).
      select coalesce(sum(s.paid_days), 0) as days,
             coalesce(sum((select coalesce(sum(l.amount), 0) from public.payroll_lines l
                             where l.slip_id = s.id and l.concept = any (v_pay))), 0) as amount,
             coalesce(bool_or(exists (select 1 from public.payroll_lines l
                                       where l.slip_id = s.id and l.concept = v_pay[1])), false) as monthly,
             (array_agg(public.try_numeric(s.snapshot->>'hours_per_week') order by r.period desc))[1] as hours,
             count(distinct s.snapshot->>'hours_per_week') as hours_n,
             min(r.period) as first_period,
             coalesce(sum((select coalesce(sum(l.amount), 0) from public.payroll_lines l
                             where l.slip_id = s.id and l.concept = 'decimos_prior')), 0) as prior
        into v_s
        from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
       where s.employee_id = v_e.id and r.status = 'closed' and r.period between v_from and v_to
         and public.mdt_slip_in_scope(s.id, p_entity, v_region);
      -- Las líneas de la liquidación que van a este registro.
      v_amount := v_s.amount + coalesce((select sum(t.amount) from public.mdt_termination_lines(v_e.id, v_term) t
                                          where t.legal_entity_id = p_entity
                                            and (v_region is null or t.labor_region = v_region)
                                            and t.covers_to between v_from and v_to), 0);
      -- Los meses del periodo en este RUC (y región) antes de su primer rol:
      -- no pasaron por el sistema (mdt-2).
      select min(greatest(x.span_from, v_from)) into v_here
        from public.staff_spans(public.current_tenant_id()) x
       where x.employee_id = v_e.id and x.legal_entity_id = p_entity
         and (v_region is null or x.labor_region = v_region) and x.span_from <= v_to and x.span_to >= v_from;
      if v_here is not null and (v_s.first_period is null or date_trunc('month', v_here)::date < v_s.first_period) then
        v_block := v_block || to_jsonb(format('%s trabajó en este periodo antes del sistema (desde el %s): el archivo saldría con menos días y valor. Este registro hazlo en el portal con el contador.',
                                              v_name, to_char(v_here, 'DD/MM/YYYY')));
      elsif v_s.prior > 0 then
        v_block := v_block || to_jsonb(format('Un rol de %s del periodo tiene «décimos de meses anteriores» (%s): no se sabe a qué décimo ni a qué periodo son. Este registro hazlo en el portal con el contador.',
                                              v_name, v_s.prior));
      end if;
      -- El décimo acumulado: cada mes aprovisionado lo paga la liquidación
      -- que lo cubre o, si no, el primer rol que paga lo acumulado después.
      -- Si lo de este registro se pagó fuera de él, o lo que se pagó aquí
      -- incluye meses de otro RUC, otra región u otro periodo, no se sabe
      -- en qué registro va cada mes (mdt-3).
      select coalesce(bool_or(q.mine and q.payer is null), false) as unpaid,
             coalesce(bool_or((q.mine and not q.payer) or (not q.mine and q.payer)), false) as crossed
        into v_q
        from (select p.here and p.period between v_from and v_to as mine,
                     coalesce(
                       (select t.legal_entity_id is not distinct from p_entity
                               and (v_region is null or t.labor_region is not distinct from v_region)
                               and t.covers_to between v_from and v_to
                          from public.mdt_termination_lines(v_e.id, v_term) t
                         where p.period between date_trunc('month', t.covers_from)::date and t.covers_to
                         order by t.covers_to limit 1),
                       (select n.here and n.period between v_from and v_to
                          from (select r2.period, public.mdt_slip_in_scope(s2.id, p_entity, v_region) as here
                                  from public.payroll_slips s2 join public.payroll_runs r2 on r2.id = s2.run_id
                                 where s2.employee_id = v_e.id and r2.status = 'closed' and r2.period > p.period
                                   and exists (select 1 from public.payroll_lines l
                                                where l.slip_id = s2.id and l.concept = v_acc)
                                 order by r2.period limit 1) n)) as payer
                from (select r1.period, public.mdt_slip_in_scope(s1.id, p_entity, v_region) as here
                        from public.payroll_slips s1 join public.payroll_runs r1 on r1.id = s1.run_id
                       where s1.employee_id = v_e.id and r1.status = 'closed'
                         and r1.period between (v_from - make_interval(months => c_back_months)) and v_to
                         and exists (select 1 from public.payroll_lines l
                                      where l.slip_id = s1.id and l.concept = v_prov)) p) q;
      if v_q.crossed then
        v_block := v_block || to_jsonb(format('El décimo acumulado de %s se pagó en otro RUC, otra región u otro periodo: no se sabe en qué registro va cada mes (pregunta 45 de docs/25 §8). Este registro hazlo en el portal con el contador.',
                                              v_name));
      elsif v_q.unpaid then
        v_block := v_block || to_jsonb(format('%s tiene décimo aprovisionado de este periodo que todavía no se paga (¿falta pagar su liquidación?).',
                                              v_name));
      end if;
      if v_s.hours_n > 1 then
        v_warn := v_warn || to_jsonb(format('%s cambió de jornada en el periodo: el archivo lleva la del último rol (%s horas).',
                                            v_name, trim_scale(v_s.hours)));
      end if;
      v_rows := v_rows || public.mdt_row(v_e.id, v_s.days, v_amount, v_s.monthly, 0, v_weekly, v_s.hours);
    end loop;
  end if;
  if exists (select 1 from jsonb_array_elements(v_rows) r where r->>'gender' is null) then
    v_block := v_block || to_jsonb(format('Falta el género en la ficha de: %s (RRHH → Personal).',
      (select string_agg(r->>'firstNames' || ' ' || (r->>'lastNames'), ', ') from jsonb_array_elements(v_rows) r
        where r->>'gender' is null)));
  end if;
  -- El código sectorial: si el encabezado del portal trae la columna (los
  -- mismos nombres que reconoce compliance-files/mdt-csv.ts), es obligatorio
  -- (mdt-7).
  select string_agg(r->>'firstNames' || ' ' || (r->>'lastNames'), ', ') into v_missing
    from jsonb_array_elements(v_rows) r where r->>'sectoralCode' is null;
  if v_missing is not null
     and exists (select 1 from public.compliance_templates t
                  where t.tenant_id = public.current_tenant_id() and t.kind = p_kind
                    and t.header_line ~* '(^|,)[^,[:alnum:]]*(ocupaci[oóÓ]n|c[oóÓ]digo +sectorial)[^,[:alnum:]]*(,|$)') then
    v_block := v_block || to_jsonb(format('Falta el código sectorial (13 dígitos) del cargo de: %s (RRHH → Personal → Cargos).',
                                          v_missing));
  end if;
  v_warn := v_warn || to_jsonb('El tipo de pago y la discapacidad salen de la ficha de hoy: acreditación si tiene cuenta bancaria, si no, pago directo (PROBABLE).'::text);
  return jsonb_build_object('rows', v_rows, 'blockers', v_block, 'warnings', v_warn,
    'header', jsonb_build_object('ruc', v_le.ruc, 'legal_name', v_le.legal_name, 'kind', p_kind, 'region', p_region,
                                 'period_start', v_from, 'period_end', v_to),
    'totals', jsonb_build_object('employees', jsonb_array_length(v_rows),
      'amount', coalesce((select sum((r->>'amount')::numeric) from jsonb_array_elements(v_rows) r), 0)));
end $$;
revoke all on function public.mdt_dataset(text, uuid, date, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 4) Las cuatro declaraciones nuevas pasan por el flujo de G14a
-- ---------------------------------------------------------------------
update public.compliance_kinds set has_filing = true, has_file = true
 where code in ('sri_rdep', 'mdt_d13_registration', 'mdt_d14_registration', 'mdt_profit_sharing_registration');

-- El periodo: el del 103 o el IESS (G14a), el ejercicio del RDEP o el de un
-- registro del ministerio (el D14, de la región).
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
  if p_kind = 'sri_rdep' then
    if extract(month from p_start) <> 1 or p_region is not null then
      return null;
    end if;
    return daterange(p_start, (p_start + interval '1 year')::date, '[)');
  end if;
  if p_kind like 'mdt\_%' then
    return case when p_kind = 'mdt_d14_registration' or p_region is null
                then public.mdt_period(p_kind, p_start, p_region) end;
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
              when 'sri_rdep' then public.rdep_dataset(p_entity, extract(year from lower(v_period))::int)
              else public.mdt_dataset(p_kind, p_entity, lower(v_period), p_region)
            end;
  if v_data is null then
    return null;
  end if;
  return v_data || jsonb_build_object('period_start', lower(v_period), 'period_end', upper(v_period) - 1,
                                      'fingerprint', md5(v_data::text));
end $$;
revoke all on function public.compliance_filing_dataset(text, uuid, date, text, date) from public, anon, authenticated;

-- El primer día del periodo que termina un año (lo que la pantalla pide:
-- «el año»). El RDEP y las utilidades, el ejercicio; el D13 y el D14, el
-- periodo que se paga ese año.
create or replace function public.compliance_annual_start(p_kind text, p_year int, p_region text)
returns date
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_year_months constant int := 12;
  v_month int;
begin
  if p_year is null or p_year not between 2016 and 2100 then
    return null;
  end if;
  v_month := case p_kind
               when 'sri_rdep' then 1
               when 'mdt_profit_sharing_registration' then 1
               when 'mdt_d13_registration' then public.legal_num('d13_period_start_month', make_date(p_year, 1, 1))::int
               when 'mdt_d14_registration' then
                 case when p_region in ('sierra', 'amazonia', 'costa', 'insular')
                      then public.legal_num('d14_period_start_month', make_date(p_year, 1, 1), 'EC-' || p_region)::int end
             end;
  if v_month is null then
    return null;
  end if;
  return case when v_month = 1 then make_date(p_year, 1, 1)
              else (make_date(p_year, v_month, 1) - make_interval(months => c_year_months))::date end;
end $$;
revoke all on function public.compliance_annual_start(text, int, text) from public, anon, authenticated;

-- Calcular: lo de G14a, y lo anual se pide por año (la pantalla no sabe
-- en qué mes empieza cada periodo: son parámetros legales).
create or replace function public.compliance_filing_calculate(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.compliance_guard(array['payroll.review']);
  v_kind   text := p->>'kind';
  v_entity uuid := public.try_uuid(p->>'legal_entity_id');
  v_region text := nullif(p->>'region', '');
  -- Lo anual (G14b) se pide por año: el periodo que termina ese año.
  v_start  date := coalesce(public.try_date(p->>'period_start'),
                            public.compliance_annual_start(p->>'kind', public.try_int(p->>'year'),
                                                           nullif(p->>'region', '')));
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
      'message', 'Elige el periodo de la declaración: el mes (o el semestre si el RUC era RIMPE), o el año (y la región del décimo cuarto).');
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

-- ---------------------------------------------------------------------
-- 5) El archivo: la Edge Function lo arma con los datos congelados y la
--    base guarda su huella
-- ---------------------------------------------------------------------
-- Lo que necesita el archivo de una declaración aprobada (o presentada):
-- las filas congeladas al calcular, el encabezado del portal (Salarios en
-- Línea) y el nombre. Pide un motivo y deja huella: las filas llevan
-- cédulas y montos. La llama compliance-files con el JWT de quien pide.
create or replace function public.compliance_filing_export(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason_min constant int := 5;
  c_reason_max constant int := 200;
  v_guard  jsonb := public.compliance_guard(array['payroll.review', 'payroll.approve']);
  v_id     uuid := public.try_uuid(p->>'id');
  v_reason text := btrim(coalesce(p->>'reason', ''));
  v_f      public.compliance_filings%rowtype;
  v_le     public.legal_entities%rowtype;
  v_data   jsonb;
  v_header text;
  v_enc    text;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_f from public.compliance_filings where id = v_id and tenant_id = public.current_tenant_id();
  if v_f.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa declaración no existe.');
  end if;
  if not coalesce((select k.has_file from public.compliance_kinds k where k.code = v_f.kind), false) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa declaración no tiene archivo.');
  end if;
  if v_f.status not in ('approved', 'filed', 'closed') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'El archivo sale de una declaración aprobada (cuatro ojos).');
  end if;
  if char_length(v_reason) not between c_reason_min and c_reason_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe para qué generas el archivo.');
  end if;
  select * into v_le from public.legal_entities where id = v_f.legal_entity_id;
  select dataset into v_data from public.compliance_filing_payloads where filing_id = v_f.id;
  -- Presentada, se entrega el archivo guardado tal cual (aunque después
  -- cambien el encabezado del portal, el RUC o el armado; mdt-8).
  if v_f.status in ('filed', 'closed') then
    if not exists (select 1 from public.compliance_filing_payloads pl
                    where pl.filing_id = v_f.id and pl.content is not null) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Esta declaración se presentó sin el archivo del sistema: no hay uno guardado.');
    end if;
    perform public.log_audit('payroll.filing.exported', 'compliance_filing', v_f.id::text,
      jsonb_build_object('kind', v_f.kind, 'reason', v_reason, 'version', v_f.version, 'stored', true));
    return jsonb_build_object('ok', true, 'id', v_f.id, 'kind', v_f.kind, 'status', v_f.status, 'version', v_f.version,
      'ruc', v_le.ruc, 'year', extract(year from v_f.period_end)::int, 'region', v_f.region,
      'period_start', v_f.period_start, 'period_end', v_f.period_end, 'rows', '[]'::jsonb,
      'stored_content', (select content from public.compliance_filing_payloads where filing_id = v_f.id),
      'stored_sha256', (select content_sha256 from public.compliance_filing_payloads where filing_id = v_f.id));
  end if;
  if v_f.kind like 'mdt_%' then
    select header_line, encoding into v_header, v_enc from public.compliance_templates
     where tenant_id = v_f.tenant_id and kind = v_f.kind;
    if v_header is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Falta el encabezado del archivo de ejemplo del portal (Declaraciones → Ajustes).');
    end if;
  end if;
  perform public.log_audit('payroll.filing.exported', 'compliance_filing', v_f.id::text,
    jsonb_build_object('kind', v_f.kind, 'reason', v_reason, 'version', v_f.version));
  return jsonb_build_object('ok', true, 'id', v_f.id, 'kind', v_f.kind, 'status', v_f.status, 'version', v_f.version,
    'ruc', v_le.ruc, 'year', extract(year from v_f.period_end)::int, 'region', v_f.region,
    'period_start', v_f.period_start, 'period_end', v_f.period_end,
    'rows', coalesce(v_data->'rows', '[]'::jsonb), 'header_line', v_header, 'encoding', v_enc,
    'stored_sha256', (select content_sha256 from public.compliance_filing_payloads where filing_id = v_f.id));
end $$;
revoke all on function public.compliance_filing_export(jsonb) from public, anon;
grant execute on function public.compliance_filing_export(jsonb) to authenticated;

-- La huella (y el contenido) del archivo generado: solo service_role (la
-- Edge Function, después de compliance_filing_export). Hasta presentarla se
-- puede volver a generar; presentada, no cambia (compliance_filing_lock).
create or replace function public.compliance_filing_store_file(p_id uuid, p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_content constant int := 20971520;
  v_sha     text := p->>'sha256';
  v_content text := p->>'content';
  v_status  text;
begin
  select status into v_status from public.compliance_filings where id = p_id;
  if v_status is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa declaración no existe.');
  end if;
  if v_sha is null or v_sha !~ '^[0-9a-f]{64}$' or v_content is null or char_length(v_content) > c_max_content then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El archivo no llegó completo.');
  end if;
  if v_status <> 'approved' then
    -- Presentada o cerrada: el archivo tiene que ser el mismo que se guardó.
    if exists (select 1 from public.compliance_filing_payloads where filing_id = p_id and content_sha256 = v_sha) then
      return jsonb_build_object('ok', true, 'same', true);
    end if;
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La declaración ya se presentó con otro archivo: si hay que corregir algo, usa «Corregir».');
  end if;
  update public.compliance_filing_payloads set content = v_content, content_sha256 = v_sha where filing_id = p_id;
  return jsonb_build_object('ok', true, 'same', false);
end $$;
revoke all on function public.compliance_filing_store_file(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.compliance_filing_store_file(uuid, jsonb) to service_role;

-- ---------------------------------------------------------------------
-- 6) El formulario 107: la fila congelada del anexo aprobado
-- ---------------------------------------------------------------------
-- El anexo vigente de un RUC y un año: la última versión aprobada,
-- presentada o cerrada.
create or replace function public.rdep_current_filing(p_entity uuid, p_year int)
returns uuid
language sql stable security definer
set search_path = public
as $$
  select f.id from public.compliance_filings f
   where f.tenant_id = public.current_tenant_id() and f.kind = 'sri_rdep' and f.legal_entity_id = p_entity
     and f.period_start = make_date(p_year, 1, 1) and f.status in ('approved', 'filed', 'closed')
   order by f.version desc limit 1;
$$;
revoke all on function public.rdep_current_filing(uuid, int) from public, anon, authenticated;

-- Un 107: RRHH o contabilidad (con nómina) el de cualquiera; cada persona,
-- solo el suyo (ficha ligada a su cuenta), y solo de un anexo aprobado.
create or replace function public.tax_certificate(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- Sin persona, la propia (Mi ficha).
  v_emp   uuid := coalesce(public.try_uuid(p->>'employee_id'),
                           (select id from public.employees where user_id = auth.uid()
                               and tenant_id = public.current_tenant_id() order by hired_on desc limit 1));
  v_year  int := public.try_int(p->>'year');
  v_guard jsonb;
  v_own   boolean;
  v_out   jsonb := '[]'::jsonb;
  v_le    record;
  v_fid   uuid;
  v_row   jsonb;
  v_f     public.compliance_filings%rowtype;
begin
  if v_year is null or v_emp is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige la persona y el año.');
  end if;
  v_own := exists (select 1 from public.employees where id = v_emp and user_id = auth.uid()
                     and tenant_id = public.current_tenant_id());
  if not v_own then
    v_guard := public.compliance_guard(array['payroll.review', 'payroll.approve']);
    if v_guard is not null then return v_guard; end if;
  elsif not public.is_module_enabled('module_rrhh') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled', 'message', 'El módulo de RRHH está apagado.');
  end if;
  -- Un 107 por cada RUC que le pagó en el año.
  for v_le in select le.* from public.legal_entities le where le.tenant_id = public.current_tenant_id() order by le.legal_name loop
    v_fid := public.rdep_current_filing(v_le.id, v_year);
    continue when v_fid is null;
    select x.value into v_row
      from public.compliance_filing_payloads pl, jsonb_array_elements(pl.dataset->'rows') as x(value)
     where pl.filing_id = v_fid and (x.value->>'employee_id')::uuid = v_emp;
    continue when v_row is null;
    select * into v_f from public.compliance_filings where id = v_fid;
    -- El 107 no lleva la cédula de la persona sustituida (seg-1).
    v_out := v_out || jsonb_build_object('ruc', v_le.ruc, 'legal_name', v_le.legal_name, 'year', v_year,
      'filing_id', v_fid, 'filing_status', v_f.status, 'version', v_f.version,
      'row', v_row - array['employee_id', 'disabledId', 'disabledIdType']);
  end loop;
  if jsonb_array_length(v_out) = 0 then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'No hay un anexo RDEP aprobado de ese año para esa persona.');
  end if;
  if not v_own then
    perform public.log_audit('payroll.tax_certificate_read', 'employee', v_emp::text, jsonb_build_object('year', v_year));
  end if;
  return jsonb_build_object('ok', true, 'certificates', v_out);
end $$;
revoke all on function public.tax_certificate(jsonb) from public, anon;
grant execute on function public.tax_certificate(jsonb) to authenticated;

-- Mi ficha: los años con un 107 disponible.
create or replace function public.my_tax_certificates()
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object('ok', true, 'years', coalesce(jsonb_agg(distinct extract(year from f.period_start)::int), '[]'::jsonb))
    from public.employees e
    join public.compliance_filings f on f.tenant_id = e.tenant_id and f.kind = 'sri_rdep'
                                    and f.status in ('approved', 'filed', 'closed')
                                    -- La versión vigente, la misma que abre el 107 (critic-6).
                                    and f.id = public.rdep_current_filing(f.legal_entity_id,
                                                                          extract(year from f.period_start)::int)
    join public.compliance_filing_payloads pl on pl.filing_id = f.id
   where e.user_id = auth.uid() and e.tenant_id = public.current_tenant_id()
     and public.is_module_enabled('module_rrhh')
     and exists (select 1 from jsonb_array_elements(pl.dataset->'rows') r where (r->>'employee_id')::uuid = e.id);
$$;
revoke all on function public.my_tax_certificates() from public, anon;
grant execute on function public.my_tax_certificates() to authenticated;
