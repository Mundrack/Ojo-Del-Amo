-- =====================================================================
-- Revisión a detalle de la nómina (pedido del dueño, 25-oct; arreglos del
-- 27-oct): F-199 y F-206
--
-- - F-199: la tabla del IR 2026 sembrada en g07 se indexó desde la de 2025
--   y quedó con 5 valores distintos de la oficial (Resolución
--   NAC-DGERCGC25-00000043, 2.º Supl. RO 194 del 30-dic-2025, verificada fila
--   por fila en docs/investigacion/gerencia/nomina-casos-especiales.md §0.1):
--   los límites 46 575 y 109 956 y los impuestos base 4 965, 8 823 y 15 025.
--   La versión oficial reemplaza a la provisional del mismo día, como
--   platform_param_decide: la vieja queda «superseded», las nóminas cerradas
--   guardan su copia y cada negocio recibe el aviso de recalcular las abiertas.
-- - F-206: una jornada parcial es de hasta 36 horas a la semana (Acuerdo
--   MDT-2018-0135, regla 5 de nomina-2026.md; nuevo parámetro
--   part_time_max_weekly_hours): save_employee ya no deja guardar entre 36 y
--   40; y la liquidación ya no dice «13 meses de los últimos 12».
--
-- Idempotente y no destructiva.
-- =====================================================================

-- F-199: la tabla oficial.
do $$
declare
  c_official constant jsonb := '[
    {"from": 0,      "to": 12208,  "base_tax": 0,     "rate": 0},
    {"from": 12208,  "to": 15549,  "base_tax": 0,     "rate": 5},
    {"from": 15549,  "to": 20188,  "base_tax": 167,   "rate": 10},
    {"from": 20188,  "to": 26700,  "base_tax": 631,   "rate": 12},
    {"from": 26700,  "to": 35136,  "base_tax": 1412,  "rate": 15},
    {"from": 35136,  "to": 46575,  "base_tax": 2678,  "rate": 20},
    {"from": 46575,  "to": 62005,  "base_tax": 4965,  "rate": 25},
    {"from": 62005,  "to": 82679,  "base_tax": 8823,  "rate": 30},
    {"from": 82679,  "to": 109956, "base_tax": 15025, "rate": 35},
    {"from": 109956, "to": null,   "base_tax": 24572, "rate": 37}
  ]';
  v_old public.legal_parameter_versions%rowtype;
  v_new uuid;
begin
  select * into v_old from public.legal_parameter_versions
   where key = 'ir_table' and scope = 'EC' and status = 'approved' and applies_from = date '2026-01-01';
  if not found or v_old.value = c_official then
    return;
  end if;
  update public.legal_parameter_versions
     set status = 'superseded',
         decision_note = left(coalesce(decision_note || ' · ', '') || 'F-199: reemplazada por la tabla oficial', 500)
   where id = v_old.id;
  insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, source_url,
                                               evidence_excerpt, justification, status, provisional, decision_note,
                                               approved_at)
  values ('ir_table', 'EC', c_official, date '2026-01-01', v_old.applies_to,
          'Resolución NAC-DGERCGC25-00000043 (2.º Supl. RO 194, 30-dic-2025), art. 36 LRTI',
          'https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=bb7aac3c-251d-4243-9477-10a3ba8e7355&nombre=NAC-DGERCGC25-00000043.pdf',
          'Tabla para personas naturales 2026: 0-12.208 (0 %); 12.208-15.549 (5 %); 15.549-20.188 (167; 10 %); 20.188-26.700 (631; 12 %); 26.700-35.136 (1.412; 15 %); 35.136-46.575 (2.678; 20 %); 46.575-62.005 (4.965; 25 %); 62.005-82.679 (8.823; 30 %); 82.679-109.956 (15.025; 35 %); desde 109.956 (24.572; 37 %).',
          'F-199: la versión sembrada en g07 se indexó desde 2025 y difería en 5 valores; esta es la del texto oficial.',
          'approved', false, 'F-199 (27-oct-2026): la tabla oficial reemplaza a la provisional', now())
  returning id into v_new;
  insert into public.legal_param_notices (tenant_id, version_id)
  select t.id, v_new from public.tenants t
  on conflict do nothing;
end $$;

-- F-206: el tope de la jornada parcial, como parámetro legal con su fuente.
insert into public.legal_parameters (key, label, value_kind, unit, affects)
values ('part_time_max_weekly_hours', 'Jornada parcial permanente: máximo semanal', 'number', 'horas',
        '{horarios,validaciones}')
on conflict (key) do nothing;
insert into public.legal_parameter_versions (key, scope, value, applies_from, legal_basis, status, provisional,
                                             justification, approved_at)
select 'part_time_max_weekly_hours', 'EC', '36'::jsonb, date '2018-06-08',
       'Acuerdo Ministerial MDT-2018-0135, jornada parcial permanente (arts. 4 y 5)', 'approved', true,
       'Regla 5 de docs/investigacion/gerencia/nomina-2026.md: máx. 36 h/semana (texto CONFIRMADO; vigencia del acuerdo PROBABLE, pregunta al contador).',
       now()
 where not exists (select 1 from public.legal_parameter_versions where key = 'part_time_max_weekly_hours');

-- F-206: entre la jornada parcial máxima y la completa no se guarda.
create or replace function public.save_employee(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard    jsonb := public.rrhh_guard('hr.manage');
  v_id       uuid := public.try_uuid(p->>'id');
  v_branch   uuid := public.try_uuid(p->>'branch_id');
  v_birth    date := public.try_date(p->>'birth_date');
  v_hired    date := public.try_date(p->>'hired_on');
  v_id_type  text := coalesce(p->>'id_type', 'cedula');
  v_id_num   text := regexp_replace(coalesce(p->>'id_number', ''), '\s', '', 'g');
  v_salary   numeric := public.try_numeric(p->>'base_salary');
  v_hours    numeric := coalesce(public.try_numeric(p->>'hours_per_week'), 40);
  v_account  text := nullif(regexp_replace(coalesce(p->>'bank_account', ''), '\D', '', 'g'), '');
  v_age      int;
  v_age_now  int;
  v_min      numeric;
  v_warnings jsonb := '[]'::jsonb;
  v_today    date := (now() at time zone 'America/Guayaquil')::date;
  v_user     uuid := public.try_uuid(p->>'user_id');
  v_old      public.employees%rowtype;
  v_d13      text := coalesce(p->>'d13_mode', 'monthly');
  v_d14      text := coalesce(p->>'d14_mode', 'monthly');
  v_request  date := public.try_date(p->>'decimos_request_on');
  v_old_pay  public.employee_payroll%rowtype;
  v_salary_since date;
  v_branch_since date;
  v_branch_floor date;
  v_branch_prev  date;
  v_last_exit    date;
  v_move_entity  boolean;
begin
  if v_guard is not null then return v_guard; end if;
  if v_id is not null then
    select * into v_old from public.employees where id = v_id and tenant_id = public.current_tenant_id();
    select * into v_old_pay from public.employee_payroll where employee_id = v_old.id;
  end if;
  -- La propia ficha (con su sueldo y su IR) la cambia otra persona de RRHH
  -- o el dueño, nunca la misma persona.
  if public.is_own_employee(v_old.id) then
    return public.own_employee_refusal();
  end if;
  if not exists (select 1 from public.branches where id = v_branch and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige la sucursal.');
  end if;
  if v_birth is null or v_hired is null or v_salary is null
     or char_length(btrim(coalesce(p->>'first_names', ''))) < 2 or char_length(btrim(coalesce(p->>'last_names', ''))) < 2 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Faltan nombres, fecha de nacimiento, fecha de ingreso o sueldo.');
  end if;
  if v_id_type = 'cedula' and not public.is_valid_cedula(v_id_num) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La cédula no es válida.');
  end if;
  if v_id_type = 'pasaporte' and v_id_num !~ '^[A-Za-z0-9]{5,20}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El pasaporte no es válido.');
  end if;
  -- Una ficha (nueva o editada) con la cédula de la propia cuenta también es
  -- propia: nadie pone su cédula en una ficha para cambiar su sueldo.
  if not public.is_admin() and public.is_own_id_number(v_id_num) then
    return public.own_employee_refusal();
  end if;
  -- F-206: una jornada parcial es de hasta part_time_max_weekly_hours (36) a la
  -- semana; entre ese tope y la jornada completa no hay jornada válida.
  if v_hours < public.legal_num('weekly_hours', v_today)
     and v_hours > coalesce(public.legal_num('part_time_max_weekly_hours', v_today), v_hours) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Una jornada parcial es de hasta %s horas a la semana; la completa, de %s.',
                        trim_scale(public.legal_num('part_time_max_weekly_hours', v_today)),
                        trim_scale(public.legal_num('weekly_hours', v_today))));
  end if;
  -- Lo que la tabla exige, con un mensaje claro (no un error de la base).
  if v_hours <= 0 or v_hours > public.legal_num('weekly_hours', v_today) or v_salary <= 0 or v_salary > 100000
     or coalesce(public.try_numeric(p->>'ir_personal_expenses'), 0) < 0
     or coalesce(public.try_numeric(p->>'ir_other_income'), 0) < 0
     or coalesce(public.try_numeric(p->>'ir_other_iess'), 0) < 0
     or coalesce(public.try_numeric(p->>'ir_other_withheld'), 0) < 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Revisa las horas (más de 0 y hasta %s a la semana), el sueldo y los valores del IR (sin negativos).',
                        trim_scale(public.legal_num('weekly_hours', v_today))));
  end if;
  if nullif(btrim(coalesce(p->>'phone', '')), '') !~ '^[0-9+ ]{7,20}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El teléfono lleva solo números, espacios y «+» (de 7 a 20).');
  end if;
  if char_length(coalesce(p->>'address', '')) > 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La dirección va hasta 300 caracteres.');
  end if;
  if nullif(lower(btrim(coalesce(p->>'email', ''))), '') !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El correo no es válido.');
  end if;
  -- Edad (Código de la Niñez y Adolescencia): por debajo de la edad mínima
  -- no; los adolescentes, con jornada reducida. Las edades salen de G07.
  v_age := public.age_on(v_birth, v_hired);
  if v_age < public.legal_num('min_work_age', v_hired) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('No se puede contratar a menores de %s años.', trim_scale(public.legal_num('min_work_age', v_hired))));
  end if;
  -- La jornada de un adolescente se mira con su edad de hoy (o al ingresar,
  -- si es futuro): al cumplir la mayoría de edad puede trabajar la semana
  -- completa.
  v_age_now := public.age_on(v_birth, greatest(v_hired, v_today));
  if coalesce(p->>'contract_type', 'indefinido') = 'juvenil'
     and v_age not between public.legal_num('juvenile_contract_min_age', v_hired)
                       and public.legal_num('juvenile_contract_max_age', v_hired) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('El contrato juvenil es de %s a %s años al ingresar.',
                        trim_scale(public.legal_num('juvenile_contract_min_age', v_hired)),
                        trim_scale(public.legal_num('juvenile_contract_max_age', v_hired))));
  end if;
  if v_age_now < public.legal_num('adult_age', v_today) and v_hours > public.legal_num('minor_max_weekly_hours', v_hired) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Un adolescente trabaja como máximo %s horas a la semana.', public.legal_num('minor_max_weekly_hours', v_hired)));
  end if;
  -- El sueldo no baja del SBU proporcional a la jornada, con el SBU que rige
  -- hoy (o al ingreso, si es futuro): al subir el SBU en enero, las fichas
  -- se actualizan.
  v_min := round(public.legal_num('sbu', greatest(v_hired, v_today)) * v_hours
                 / public.legal_num('weekly_hours', greatest(v_hired, v_today)), 2);
  if v_salary < v_min then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('El sueldo no puede ser menor que %s (SBU proporcional a %s horas).', v_min, v_hours));
  end if;
  -- Ligar una cuenta del panel: nadie se liga a sí mismo una ficha (vería
  -- los roles de otra persona) y cambiar una cuenta ya ligada es de quien
  -- administra el personal (G04). Queda en la bitácora (abajo).
  if v_user is not null and v_user = auth.uid() and v_user is distinct from v_old.user_id
     and not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Nadie liga su propia cuenta a una ficha.');
  end if;
  if v_old.user_id is not null and v_user is distinct from v_old.user_id
     and not (public.is_admin() or public.has_tenant_permission('staff.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Cambiar la cuenta ligada a una ficha lo hace quien administra el personal.');
  end if;
  -- Los décimos se acumulan solo con el pedido escrito de la persona.
  if (v_d13 = 'accumulated' or v_d14 = 'accumulated') and v_request is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Para acumular los décimos hace falta la fecha del pedido escrito de la persona.');
  end if;
  -- Una fecha de ingreso que cae en un mes con la nómina ya revisada o cerrada.
  if v_old.id is not null and v_old.hired_on <> v_hired
     and public.payroll_period_locked(least(v_old.hired_on, v_hired), greatest(v_old.hired_on, v_hired)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La nueva fecha de ingreso cae en un mes con la nómina ya revisada o cerrada: devuélvela primero.');
  end if;
  -- La cuenta del panel que se liga debe ser del personal de este negocio.
  if public.try_uuid(p->>'user_id') is not null
     and not exists (select 1 from public.staff_members s
                      where s.user_id = public.try_uuid(p->>'user_id') and s.tenant_id = public.current_tenant_id())
     and not exists (select 1 from public.staff_roles r
                      where r.user_id = public.try_uuid(p->>'user_id') and r.tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa cuenta no es del personal de este negocio.');
  end if;
  if v_account is not null and v_account !~ '^[0-9]{6,20}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La cuenta bancaria tiene de 6 a 20 dígitos.');
  end if;
  v_salary_since := case when v_old_pay.employee_id is null then v_hired
                         else coalesce(public.try_date(p->>'salary_since'), v_today) end;
  if v_old_pay.employee_id is not null and nullif(p->>'salary_since', '') is not null
     and (public.try_date(p->>'salary_since') is null or public.try_date(p->>'salary_since') < v_hired
          or public.try_date(p->>'salary_since') > v_today + 366) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La fecha desde la que rige el sueldo va desde el ingreso y hasta un año adelante.');
  end if;
  -- Un ingreso nuevo no cae dentro de un contrato anterior (hist-15).
  if v_old.id is not null then
    select max(t.terminated_on) into v_last_exit from public.employee_terminations t
     where t.employee_id = v_old.id and t.status <> 'cancelled' and t.terminated_on < coalesce(v_old.terminated_on, 'infinity'::date);
    if v_hired <= v_last_exit then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La fecha del nuevo ingreso va después de la salida anterior.');
    end if;
  end if;
  if nullif(p->>'branch_since', '') is not null and public.try_date(p->>'branch_since') is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La fecha del cambio de sucursal no es válida.');
  end if;
  -- Cambiar de sucursal: desde cuándo (vacío: hoy). La sucursal anterior
  -- queda en la historia hasta el día antes; con la fecha de ingreso es una
  -- corrección (la nueva vale para todo el contrato; también para quien
  -- todavía no ingresa, hist-13). Revisión de G14a, critic-1: el calendario
  -- mira esta historia, no la ficha de hoy.
  if v_old.id is not null and v_branch is distinct from v_old.branch_id then
    v_branch_since := coalesce(public.try_date(p->>'branch_since'),
                               case when v_hired > v_today then v_hired else v_today end);
    if v_branch_since < v_hired or (v_branch_since > v_today and v_branch_since <> v_hired) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La fecha del cambio de sucursal va desde el ingreso hasta hoy.');
    end if;
    select max(h.valid_until) into v_branch_floor from public.employee_branch_history h where h.employee_id = v_old.id;
    if v_branch_since <= v_branch_floor then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', format('Ya hay un cambio de sucursal registrado hasta el %s: elige una fecha posterior.',
                          to_char(v_branch_floor, 'DD/MM/YYYY')));
    end if;
    -- Los meses con la nómina revisada o cerrada ya los pagó la sucursal de
    -- entonces: el traslado no va antes (los roles mandan, D39; critic-1).
    if v_branch_since <= v_today and public.payroll_period_locked(v_branch_since, v_today) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'El cambio de sucursal cae en un mes con la nómina ya revisada o cerrada: elige una fecha posterior o devuélvela primero.');
    end if;
    -- Un traslado a otro RUC rige desde el día 1 de un mes: la nómina no
    -- parte un mes entre dos empleadores (revisión de G14b, hist-1).
    v_move_entity := (select b.legal_entity_id from public.branches b where b.id = v_branch)
                     is distinct from public.employee_entity_on(v_old.id, v_branch_since - 1);
    if v_move_entity and v_branch_since > v_hired and extract(day from v_branch_since) <> 1 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Un traslado a otra empresa (otro RUC) rige desde el día 1 de un mes: la nómina no parte un mes entre dos empleadores.');
    end if;
    -- La sucursal nueva no cambió de RUC ni de región después de esa fecha (hist-14).
    if v_branch_since > v_hired and exists (select 1 from public.branch_assignment_changes c
                                             where c.branch_id = v_branch and c.changed_on > v_branch_since) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Esa sucursal cambió de RUC o de región después de esa fecha: registra el traslado desde ese cambio.');
    end if;
  elsif v_old.id is not null and nullif(p->>'branch_since', '') is not null then
    -- Misma sucursal con fecha: corrige la fecha del último cambio (hist-9).
    select max(h.valid_until) into v_branch_floor from public.employee_branch_history h
     where h.employee_id = v_old.id and h.valid_until >= v_old.hired_on - 1;
    select max(h.valid_until) into v_branch_prev from public.employee_branch_history h
     where h.employee_id = v_old.id and h.valid_until < v_branch_floor;
    v_branch_since := public.try_date(p->>'branch_since');
    if v_branch_floor is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'No hay un cambio de sucursal que corregir en este contrato.');
    end if;
    if v_branch_since - 1 = v_branch_floor then
      v_branch_since := null;
    elsif v_branch_since <= coalesce(v_branch_prev, v_hired - 1) or v_branch_since < v_hired
          or v_branch_since > v_today then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La fecha corregida va después del cambio anterior, desde el ingreso y hasta hoy.');
    elsif public.payroll_period_locked(least(v_branch_since, v_branch_floor + 1),
                                       greatest(v_branch_since, v_branch_floor + 1)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'La fecha corregida mueve meses con la nómina ya revisada o cerrada: devuélvela primero.');
    elsif (select b.legal_entity_id from public.branches b where b.id = v_branch)
            is distinct from (select h.legal_entity_id from public.employee_branch_history h
                               where h.employee_id = v_old.id and h.valid_until = v_branch_floor)
          and v_branch_since > v_hired and extract(day from v_branch_since) <> 1 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Un traslado a otra empresa (otro RUC) rige desde el día 1 de un mes: la nómina no parte un mes entre dos empleadores.');
    else
      update public.employee_branch_history set valid_until = v_branch_since - 1, recorded_at = now(),
             recorded_by = auth.uid()
       where employee_id = v_old.id and valid_until = v_branch_floor;
      perform public.log_audit('hr.branch_since_corrected', 'employee', v_old.id::text,
        jsonb_build_object('from', v_branch_floor + 1, 'to', v_branch_since));
      v_branch_since := null;
    end if;
  end if;
  if nullif(p->>'gender', '') is not null and p->>'gender' not in ('M', 'F') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El género es M o F (como lo pide el ministerio).');
  end if;

  if v_id is null then
    insert into public.employees (branch_id, user_id, first_names, last_names, id_type, id_number, birth_date,
      origin, marital_status, gender, position_id, hired_on, address, email, phone, created_by)
    values (v_branch, public.try_uuid(p->>'user_id'), btrim(p->>'first_names'), btrim(p->>'last_names'),
      v_id_type, v_id_num, v_birth, nullif(btrim(coalesce(p->>'origin', '')), ''), nullif(p->>'marital_status', ''),
      nullif(p->>'gender', ''),
      public.try_uuid(p->>'position_id'), v_hired, nullif(btrim(coalesce(p->>'address', '')), ''),
      nullif(lower(btrim(coalesce(p->>'email', ''))), ''), nullif(btrim(coalesce(p->>'phone', '')), ''), auth.uid())
    returning id into v_id;
  else
    -- La sucursal anterior, hasta el día antes del cambio.
    if v_branch_since is not null then
      insert into public.employee_branch_history (tenant_id, employee_id, branch_id, legal_entity_id, labor_region,
                                                  valid_until, recorded_by)
      select v_old.tenant_id, v_old.id, b.id, b.legal_entity_id, b.labor_region, v_branch_since - 1, auth.uid()
        from public.branches b where b.id = v_old.branch_id
      on conflict (employee_id, valid_until) do nothing;
    end if;
    update public.employees set branch_id = v_branch, user_id = public.try_uuid(p->>'user_id'),
      first_names = btrim(p->>'first_names'), last_names = btrim(p->>'last_names'), id_type = v_id_type,
      id_number = v_id_num, birth_date = v_birth, origin = nullif(btrim(coalesce(p->>'origin', '')), ''),
      marital_status = nullif(p->>'marital_status', ''), gender = nullif(p->>'gender', ''),
      position_id = public.try_uuid(p->>'position_id'),
      hired_on = v_hired, address = nullif(btrim(coalesce(p->>'address', '')), ''),
      email = nullif(lower(btrim(coalesce(p->>'email', ''))), ''), phone = nullif(btrim(coalesce(p->>'phone', '')), ''),
      updated_at = now()
     where id = v_id and tenant_id = public.current_tenant_id() and status = 'active';
    if not found then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe o ya está cerrada.');
    end if;
  end if;

  insert into public.employee_payroll (employee_id, base_salary, contract_type, hours_per_week, efficient_schedule,
    d13_mode, d14_mode, decimos_request_on, reserve_fund_mode, iess_affiliated_on, mdt_registered_on,
    trusted_position, service_charge, bank_name, bank_account_last4, ir_personal_expenses, ir_other_income,
    ir_other_withheld, ir_withholding_agent, ir_other_iess, ir_year, salary_since)
  values (v_id, round(v_salary, 2), coalesce(p->>'contract_type', 'indefinido'), v_hours,
    coalesce((p->>'efficient_schedule')::boolean, false), v_d13,
    v_d14, v_request,
    coalesce(p->>'reserve_fund_mode', 'monthly'), public.try_date(p->>'iess_affiliated_on'),
    public.try_date(p->>'mdt_registered_on'), coalesce((p->>'trusted_position')::boolean, false),
    coalesce((p->>'service_charge')::boolean, true), nullif(btrim(coalesce(p->>'bank_name', '')), ''),
    case when v_account is not null then right(v_account, 4) end,
    coalesce(public.try_numeric(p->>'ir_personal_expenses'), 0), coalesce(public.try_numeric(p->>'ir_other_income'), 0),
    greatest(0, coalesce(public.try_numeric(p->>'ir_other_withheld'), 0)),
    coalesce((p->>'ir_withholding_agent')::boolean, true),
    greatest(0, coalesce(public.try_numeric(p->>'ir_other_iess'), 0)),
    -- El año de los datos del IR lo indica RRHH; sin él, se queda el que
    -- tenía (o el de hoy, en una ficha nueva): guardar otro dato no lo cambia.
    coalesce((case when (p->>'ir_year') ~ '^[0-9]{4}$' then (p->>'ir_year')::int end),
             v_old_pay.ir_year, extract(year from v_today)::int),
    -- Una ficha nueva: el sueldo rige desde el ingreso; uno que cambia,
    -- desde la fecha que dice RRHH (o hoy).
    v_salary_since)
  on conflict (employee_id) do update set
    base_salary = excluded.base_salary, contract_type = excluded.contract_type, hours_per_week = excluded.hours_per_week,
    efficient_schedule = excluded.efficient_schedule, d13_mode = excluded.d13_mode, d14_mode = excluded.d14_mode,
    decimos_request_on = excluded.decimos_request_on, reserve_fund_mode = excluded.reserve_fund_mode,
    iess_affiliated_on = excluded.iess_affiliated_on, mdt_registered_on = excluded.mdt_registered_on,
    trusted_position = excluded.trusted_position, service_charge = excluded.service_charge,
    bank_name = excluded.bank_name,
    bank_account_last4 = coalesce(excluded.bank_account_last4, public.employee_payroll.bank_account_last4),
    ir_personal_expenses = excluded.ir_personal_expenses, ir_other_income = excluded.ir_other_income,
    ir_other_withheld = excluded.ir_other_withheld, ir_withholding_agent = excluded.ir_withholding_agent,
    ir_other_iess = excluded.ir_other_iess, ir_year = excluded.ir_year,
    salary_since = case when public.employee_payroll.base_salary is distinct from excluded.base_salary
                        then excluded.salary_since else public.employee_payroll.salary_since end,
    updated_at = now();
  if v_account is not null then
    insert into public.employee_sensitive (employee_id, bank_account) values (v_id, v_account)
    on conflict (employee_id) do update set bank_account = excluded.bank_account, updated_at = now();
  end if;

  -- Avisos (no bloquean): cuotas de la ley que se cuentan sobre el total.
  if (select count(*) from public.employees where tenant_id = public.current_tenant_id() and status = 'active')
       >= public.legal_num('disability_quota_min_workers', v_today) then
    v_warnings := v_warnings || to_jsonb(format('Con %s o más trabajadores, el %s %% debe ser personas con discapacidad.',
      trim_scale(public.legal_num('disability_quota_min_workers', v_today)),
      trim_scale(public.legal_num('disability_quota_pct', v_today))));
  end if;
  if v_age_now < public.legal_num('adult_age', v_today) then
    v_warnings := v_warnings || to_jsonb('Adolescente: sin jornada nocturna, con jornada y vacaciones propias de su edad.'::text);
  end if;
  -- Una ficha nueva con ingreso en meses de nómina ya cerrada: lo de esos
  -- meses no pasó por el sistema.
  if v_old.id is null and public.payroll_period_locked(v_hired, v_today) then
    v_warnings := v_warnings || to_jsonb('La fecha de ingreso cae en meses con la nómina ya revisada o cerrada: si no se le pagó por fuera, regístralo como ajuste en la nómina siguiente.'::text);
  end if;
  -- Pasar de acumulados a mensuales no borra lo ya provisionado: se paga en
  -- el último mes del periodo (G12).
  if (v_old_pay.d13_mode = 'accumulated' and v_d13 = 'monthly')
     or (v_old_pay.d14_mode = 'accumulated' and v_d14 = 'monthly') then
    v_warnings := v_warnings || to_jsonb('Lo acumulado de los décimos hasta ahora se paga en el último mes de su periodo; desde ahora van en cada rol.'::text);
  end if;
  -- El pedido de acumular los décimos va del 1 al 15 de enero, o en los 15
  -- días desde el ingreso (aviso, no bloquea: puede ser de un año anterior).
  if v_request is not null
     and not (extract(month from v_request) = 1
              and extract(day from v_request) <= public.legal_num('decimos_request_days', v_request))
     and not (v_request between v_hired and v_hired + public.legal_num('decimos_request_days', v_hired)::int) then
    v_warnings := v_warnings || to_jsonb(format(
      'El pedido de acumular los décimos va en los primeros %s días de enero o en los %s días desde el ingreso.',
      trim_scale(public.legal_num('decimos_request_days', v_request)),
      trim_scale(public.legal_num('decimos_request_days', v_hired))));
  end if;
  -- La bitácora guarda el cambio de cuenta y el de sueldo, jornada o contrato.
  perform public.log_audit('hr.employee_saved', 'employee', v_id::text,
    case when v_user is distinct from v_old.user_id
         then jsonb_build_object('user_from', v_old.user_id, 'user_to', v_user) else '{}'::jsonb end
    || case when v_old_pay.employee_id is not null
                 and (v_old_pay.base_salary, v_old_pay.hours_per_week, v_old_pay.contract_type)
                     is distinct from (round(v_salary, 2), v_hours, coalesce(p->>'contract_type', 'indefinido'))
            then jsonb_build_object('salary_from', v_old_pay.base_salary, 'salary_to', round(v_salary, 2),
                                    'hours_from', v_old_pay.hours_per_week, 'hours_to', v_hours,
                                    'contract_from', v_old_pay.contract_type,
                                    'contract_to', coalesce(p->>'contract_type', 'indefinido'))
            else '{}'::jsonb end
    || case when v_branch_since is not null
            then jsonb_build_object('branch_from', v_old.branch_id, 'branch_to', v_branch, 'branch_since', v_branch_since)
            else '{}'::jsonb end);
  return jsonb_build_object('ok', true, 'id', v_id, 'warnings', v_warnings);
exception
  when unique_violation then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Ya hay una ficha con esa identificación.');
  when check_violation then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Algún dato de la ficha no es válido: revisa los campos y vuelve a guardar.');
end $$;
revoke all on function public.save_employee(jsonb) from public, anon;
grant execute on function public.save_employee(jsonb) to authenticated;

-- F-206: el aviso de la liquidación sin «13 meses de los últimos 12».
create or replace function public.termination_compute(p_employee uuid, p_on date, p_cause text, p_opts jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_year_days          constant numeric := 360;
  c_year_months        constant numeric := 12;
  c_month_days         constant numeric := 30;
  c_year_calendar_days constant numeric := 365;
  v_e        public.employees%rowtype;
  v_p        public.employee_payroll%rowtype;
  v_scope    text;
  v_params   jsonb := '{}'::jsonb;
  v_key      text;
  v_d360     int;
  v_years    numeric;
  v_full     int;
  v_r        numeric;
  v_r_source text;
  v_best     numeric;
  v_lines    jsonb := '[]'::jsonb;
  v_notes    jsonb := '[]'::jsonb;
  v_warn     jsonb := '[]'::jsonb;
  v_sbu      numeric;
  v_from     date;
  v_prev_from date;
  v_prev_to  date;
  v_deadline date;
  v_base     numeric;
  v_units    numeric;
  v_amt      numeric;
  v_months   int;
  v_n        numeric;
  v_frac     text;
  v_prorate  text;
  v_d14_start int;
  v_d13_start int;
  v_vac      jsonb;
  v_y        jsonb;
  v_estimated int;
  v_income   numeric;
  v_deduct   numeric;
  v_after    date;
  v_start    date;
  v_base_prev numeric;
  v_units_prev numeric;
  v_closed   text;
begin
  select * into v_e from public.employees where id = p_employee;
  select * into v_p from public.employee_payroll where employee_id = p_employee;
  if v_e.id is null or v_p.employee_id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa ficha no existe o no tiene sueldo.');
  end if;
  if public.termination_options_error(p_opts) is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', public.termination_options_error(p_opts));
  end if;
  -- La región del día de la salida (la historia), no la de hoy: con ella
  -- se cuentan los periodos del décimo cuarto (revisión de G14b, mdt-3).
  v_scope := public.labor_scope(coalesce(public.employee_branch_on(p_employee, p_on), v_e.branch_id));
  foreach v_key in array public.termination_param_keys() loop
    if public.legal_param_full(v_key, p_on, v_scope) is null then
      raise exception 'Falta el parámetro legal % vigente al %.', v_key, p_on using errcode = 'P0001';
    end if;
    v_params := v_params || jsonb_build_object(v_key, public.legal_param_full(v_key, p_on, v_scope));
  end loop;
  v_params := v_params || jsonb_build_object(
    'd14_period_start_month@' || v_scope, public.legal_param_full('d14_period_start_month', p_on, v_scope),
    'd14_payment_deadline@' || v_scope, public.legal_param_full('d14_payment_deadline', p_on, v_scope));
  v_sbu := public.legal_num('sbu', p_on);

  -- Tiempo de servicio (comercial, 360 días al año).
  v_d360 := public.days_360(v_e.hired_on, p_on);
  v_years := round(v_d360 / c_year_days, 4);
  v_full := floor(v_d360 / c_year_days)::int;

  -- Remuneración de referencia (CT arts. 95, 185 y 188): lo ganado en el
  -- último mes completo con rol de los 12 últimos (sin décimos ni fondos);
  -- si no hay, el sueldo de la ficha. Se puede corregir a mano con nota.
  select s.gross into v_r
    from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
   where s.employee_id = p_employee and s.paid_days >= c_month_days
     and r.period > (p_on - interval '12 months')::date and r.period <= p_on
   order by r.period desc limit 1;
  v_r_source := case when v_r is null then 'record' else 'slip' end;
  v_r := coalesce(v_r, v_p.base_salary);
  if public.try_numeric(p_opts->>'reference_override') is not null then
    v_r := round(public.try_numeric(p_opts->>'reference_override'), 2);
    v_r_source := 'override';
    v_notes := v_notes || to_jsonb(format('Remuneración de referencia corregida a mano: %s.', btrim(p_opts->>'override_note')));
  end if;
  -- La mejor remuneración mensual completa de todo el tiempo de servicio
  -- (Ley de las Personas con Discapacidad, art. 56, sin ventana: pregunta 38
  -- de docs/25 §8), nunca menos que R.
  select max(s.gross) into v_best
    from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
   where s.employee_id = p_employee and s.paid_days >= c_month_days
     and r.period >= date_trunc('month', v_e.hired_on::timestamp)::date and r.period <= p_on;
  v_best := greatest(coalesce(v_best, v_r), v_r);

  -- Décimos acumulados (D34): lo aprovisionado desde su último pago, en
  -- cualquier nómina de la persona (también una sin cerrar: esa nómina lo
  -- paga), y como mucho desde el periodo anterior. Un mes con rol cuenta
  -- siempre (está aprovisionado y no se pagó); uno estimado del periodo
  -- anterior, solo si su fecha límite no pasó. Si cambió la región, lo
  -- aprovisionado bajo la anterior también se paga (D32). Que el periodo
  -- anterior ya se pagó por fuera lo declara RRHH (prev_d13_paid).
  v_d13_start := public.legal_num('d13_period_start_month', p_on)::int;
  v_from := make_date(case when extract(month from p_on) >= v_d13_start then extract(year from p_on)::int
                           else extract(year from p_on)::int - 1 end, v_d13_start, 1);
  v_prev_from := (v_from - interval '1 year')::date;
  v_deadline := public.legal_month_day('d13_payment_deadline', p_on, 'EC', extract(year from v_from - 1)::int);
  select (max(r.period) + interval '1 month')::date into v_after
    from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
   where s.employee_id = p_employee and r.period <= p_on
     and exists (select 1 from public.payroll_lines l where l.slip_id = s.id and l.concept = 'd13_accumulated');
  v_start := greatest(v_prev_from, v_e.hired_on, coalesce(v_after, v_prev_from));
  select coalesce(sum((m->>'gross')::numeric) filter (where (m->>'month')::date >= v_from), 0),
         coalesce(sum((m->>'gross')::numeric) filter (where (m->>'month')::date < v_from
                                                         and (m->>'source' = 'slip' or p_on <= v_deadline)), 0)
    into v_base, v_base_prev
    from jsonb_array_elements(public.employee_earnings_months(p_employee, v_start, p_on)) m
   where (m->>'d13_accumulated')::boolean;
  if v_base > 0 then
    v_lines := v_lines || jsonb_build_object('concept', 'd13_proportional', 'base', v_base,
      'amount', round(v_base / c_year_months, 2),
      'formula', format('%s acumulado desde el %s / 12', v_base, to_char(greatest(v_from, v_start), 'DD/MM/YYYY')),
      'meta', jsonb_build_object('from', greatest(v_from, v_start), 'to', p_on));
  end if;
  if v_base_prev > 0 and not coalesce((p_opts->>'prev_d13_paid')::boolean, false) then
    v_lines := v_lines || jsonb_build_object('concept', 'd13_previous', 'base', v_base_prev,
      'amount', round(v_base_prev / c_year_months, 2), 'formula', format('%s del periodo anterior sin pagar / 12', v_base_prev),
      'meta', jsonb_build_object('from', v_start, 'to', v_from - 1));
    v_notes := v_notes || to_jsonb('Incluye décimo tercero de antes del periodo en curso que no consta pagado en el sistema.'::text);
  elsif v_base_prev > 0 then
    v_notes := v_notes || to_jsonb('RRHH declaró pagado por fuera el décimo tercero del periodo anterior.'::text);
  end if;

  -- Décimo cuarto, igual, con el SBU vigente y la región de hoy para el
  -- periodo en curso.
  v_d14_start := public.legal_num('d14_period_start_month', p_on, v_scope)::int;
  v_prorate := public.legal_choice('d14_proration', p_on, 'EC', array['commercial_days', 'calendar_days']);
  v_from := make_date(case when extract(month from p_on) >= v_d14_start then extract(year from p_on)::int
                           else extract(year from p_on)::int - 1 end, v_d14_start, 1);
  v_prev_from := (v_from - interval '1 year')::date;
  v_deadline := public.legal_month_day('d14_payment_deadline', p_on, v_scope, extract(year from v_from)::int);
  select (max(r.period) + interval '1 month')::date into v_after
    from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
   where s.employee_id = p_employee and r.period <= p_on
     and exists (select 1 from public.payroll_lines l where l.slip_id = s.id and l.concept = 'd14_accumulated');
  v_start := greatest(v_prev_from, v_e.hired_on, coalesce(v_after, v_prev_from));
  select coalesce(sum(u) filter (where mo >= v_from), 0),
         coalesce(sum(u) filter (where mo < v_from and (src = 'slip' or p_on <= v_deadline)), 0)
    into v_units, v_units_prev
    from (select (m->>'month')::date as mo, m->>'source' as src,
                 case when v_prorate = 'calendar_days'
                      then ((m->>'to')::date - (m->>'from')::date + 1)
                           * (m->>'paid_days')::numeric / nullif((m->>'days')::numeric, 0) * (m->>'factor')::numeric
                      else (m->>'paid_days')::numeric / c_month_days * (m->>'factor')::numeric end as u
            from jsonb_array_elements(public.employee_earnings_months(p_employee, v_start, p_on)) m
           where (m->>'d14_accumulated')::boolean) x;
  -- Con días de calendario, el divisor es el largo real del periodo (366 si
  -- tiene un 29 de febrero).
  v_amt := round(v_sbu * v_units / case when v_prorate = 'calendar_days'
                                       then ((v_from + interval '1 year')::date - v_from) else c_year_months end, 2);
  if v_amt > 0 then
    v_lines := v_lines || jsonb_build_object('concept', 'd14_proportional', 'quantity', round(v_units, 4), 'amount', v_amt,
      'meta', jsonb_build_object('from', greatest(v_from, v_start), 'to', p_on),
      'formula', case when v_prorate = 'calendar_days'
                      then format('%s × %s días / %s', v_sbu, trim_scale(round(v_units, 4)), (v_from + interval '1 year')::date - v_from)
                      else format('%s × %s meses / 12', v_sbu, trim_scale(round(v_units, 4))) end);
  end if;
  v_amt := round(v_sbu * v_units_prev / case when v_prorate = 'calendar_days'
                                            then (v_from - v_prev_from) else c_year_months end, 2);
  if v_amt > 0 and not coalesce((p_opts->>'prev_d14_paid')::boolean, false) then
    v_lines := v_lines || jsonb_build_object('concept', 'd14_previous', 'quantity', round(v_units_prev, 4), 'amount', v_amt,
      'meta', jsonb_build_object('from', v_start, 'to', v_from - 1),
      'formula', case when v_prorate = 'calendar_days'
                      then format('%s × %s días / %s', v_sbu, trim_scale(round(v_units_prev, 4)), v_from - v_prev_from)
                      else format('%s × %s meses / 12', v_sbu, trim_scale(round(v_units_prev, 4))) end);
    v_notes := v_notes || to_jsonb('Incluye décimo cuarto de antes del periodo en curso que no consta pagado en el sistema.'::text);
  elsif v_amt > 0 then
    v_notes := v_notes || to_jsonb('RRHH declaró pagado por fuera el décimo cuarto del periodo anterior.'::text);
  end if;

  -- Vacaciones no gozadas (por año completo) y proporcionales (el año en curso).
  v_vac := public.employee_vacation_balance(p_employee, p_on);
  v_warn := v_warn || coalesce(v_vac->'warnings', '[]'::jsonb);
  for v_y in select y from jsonb_array_elements(v_vac->'years') y loop
    continue when (v_y->>'unused')::numeric <= 0 or (v_y->>'value')::numeric <= 0;
    v_lines := v_lines || jsonb_build_object(
      'concept', case when (v_y->>'complete')::boolean then 'vacation_unused' else 'vacation_proportional' end,
      'quantity', round((v_y->>'unused')::numeric, 4), 'base', (v_y->>'earnings')::numeric,
      'amount', (v_y->>'value')::numeric,
      'formula', format('%s / %s × %s / %s × %s días', (v_y->>'earnings'), trim_scale(public.legal_num('vacation_divisor', p_on)),
                        trim_scale((v_y->>'entitled')::numeric), trim_scale(public.legal_num('vacation_base_days', p_on)),
                        trim_scale(round((v_y->>'unused')::numeric, 4))),
      'meta', jsonb_build_object('year', (v_y->>'year')::int, 'from', v_y->>'from', 'to', v_y->>'to'));
    if coalesce((p_opts->>'vacation_art74')::boolean, false) and (v_y->>'complete')::boolean then
      v_lines := v_lines || jsonb_build_object('concept', 'vacation_art74_surcharge',
        'amount', round((v_y->>'value')::numeric * public.legal_num('vacation_art74_surcharge_pct', p_on) / 100, 2),
        'formula', format('%s × %s %% (vacaciones negadas, CT art. 74)', (v_y->>'value'),
                          trim_scale(public.legal_num('vacation_art74_surcharge_pct', p_on))),
        'meta', jsonb_build_object('year', (v_y->>'year')::int));
    end if;
  end loop;

  -- Desahucio (CT art. 185): 25 % de la remuneración por año de servicio.
  if p_cause in ('resignation', 'mutual_agreement', 'unjustified_dismissal', 'ineffective_dismissal', 'disability_dismissal') then
    v_frac := public.legal_choice('desahucio_year_fraction', p_on, 'EC', array['complete_years', 'proportional']);
    v_n := case when v_frac = 'proportional' then v_years else v_full end;
    v_amt := round(public.legal_num('desahucio_pct', p_on) / 100 * v_r * v_n, 2);
    if v_amt > 0 then
      v_lines := v_lines || jsonb_build_object('concept', 'desahucio', 'quantity', v_n, 'base', v_r, 'amount', v_amt,
        'formula', format('%s %% × %s × %s años', trim_scale(public.legal_num('desahucio_pct', p_on)), v_r, trim_scale(v_n)));
    elsif v_n = 0 then
      v_notes := v_notes || to_jsonb('Sin desahucio: no hay años completos de servicio.'::text);
    end if;
  end if;
  -- Despido intempestivo (CT art. 188): 3 sueldos hasta 3 años; después, uno
  -- por año (la fracción cuenta como año) hasta 25.
  if p_cause in ('unjustified_dismissal', 'ineffective_dismissal', 'disability_dismissal') then
    v_months := case when v_years <= public.legal_num('dismissal_threshold_years', p_on)
                     then public.legal_num('dismissal_min_salaries', p_on)::int
                     else least(ceil(v_years), public.legal_num('dismissal_max_salaries', p_on))::int end;
    v_lines := v_lines || jsonb_build_object('concept', 'dismissal_indemnity', 'quantity', v_months, 'base', v_r,
      'amount', round(v_months * v_r, 2), 'formula', format('%s sueldos × %s (%s años de servicio)', v_months, v_r, trim_scale(v_years)));
  end if;
  if p_cause = 'ineffective_dismissal' then
    v_n := public.legal_num('ineffective_dismissal_salaries', p_on);
    v_lines := v_lines || jsonb_build_object('concept', 'ineffective_dismissal_indemnity', 'quantity', v_n, 'base', v_r,
      'amount', round(v_n * v_r, 2), 'formula', format('%s sueldos × %s (CT art. 195.3)', trim_scale(v_n), v_r));
    v_warn := v_warn || to_jsonb('Despido ineficaz: que la indemnización general incluya el desahucio es PROBABLE; confírmalo con el abogado.'::text);
  end if;
  if p_cause = 'disability_dismissal' then
    v_n := public.legal_num('disability_dismissal_salaries', p_on);
    v_lines := v_lines || jsonb_build_object('concept', 'disability_indemnity', 'quantity', v_n, 'base', v_best,
      'amount', round(v_n * v_best, 2), 'formula', format('%s × la mejor remuneración %s (Ley de las Personas con Discapacidad, art. 56)', trim_scale(v_n), v_best));
  end if;

  -- Avisos.
  select count(*) into v_estimated
    from jsonb_array_elements(public.employee_earnings_months(p_employee, greatest((p_on - interval '1 year')::date, v_e.hired_on), p_on)) m
   where m->>'source' = 'estimate';
  if v_estimated > 0 then
    v_warn := v_warn || to_jsonb(format('En el último año, %s periodos (meses o partes de mes) no pasaron por la nómina: se estimaron con el sueldo de la ficha.', v_estimated));
  end if;
  -- Una nómina cerrada que le pagó más allá de la salida (uidocs-3): queda en
  -- la liquidación para que quien revisa y quien aprueba lo vean.
  select string_agg(to_char(r.period, 'MM/YYYY'), ', ' order by r.period) into v_closed
    from public.payroll_runs r join public.payroll_slips s on s.run_id = r.id and s.employee_id = p_employee
   where r.status = 'closed'
     and (r.period > date_trunc('month', p_on::timestamp)::date
          or (r.period = date_trunc('month', p_on::timestamp)::date
              and coalesce((s.snapshot->>'terminated_on')::date,
                           (r.period + interval '1 month' - interval '1 day')::date) > p_on));
  if v_closed is not null then
    v_warn := v_warn || to_jsonb(format(
      'Las nóminas cerradas de %s le pagaron más allá de la salida: descuenta lo pagado de más en la liquidación (con su autorización escrita).',
      v_closed));
  end if;
  if not exists (select 1 from public.payroll_runs r join public.payroll_slips s on s.run_id = r.id
                  where s.employee_id = p_employee and r.period = date_trunc('month', p_on::timestamp)::date) then
    v_notes := v_notes || to_jsonb('El sueldo de los días trabajados del último mes va en la nómina de ese mes (todavía no existe).'::text);
  end if;
  if v_p.contract_type <> 'indefinido' then
    v_warn := v_warn || to_jsonb('El contrato no es indefinido: revisa si corresponde otra causa o alguna regla propia del contrato.'::text);
  end if;
  -- Periodo de prueba (CT art. 15): una salida antes se registra como «otra».
  if p_on - v_e.hired_on < public.legal_num('probation_days', p_on) and p_cause <> 'other' then
    v_warn := v_warn || to_jsonb('Salió en el periodo de prueba: normalmente se registra como «otra causa», sin indemnizaciones.'::text);
  end if;
  if public.age_on(v_e.birth_date, p_on) < public.legal_num('adult_age', p_on) then
    v_warn := v_warn || to_jsonb('Es adolescente: revisa las reglas especiales con el contador.'::text);
  end if;
  if v_scope = 'EC-insular' then
    v_warn := v_warn || to_jsonb('Galápagos: el ajuste con el IPCEG no se aplica solo (DUDOSO).'::text);
  end if;
  -- Lo que se guarda no dice si la persona tiene discapacidad (dato de
  -- salud, hr.sensitive): el aviso es el mismo para todo despido; quien
  -- puede ver datos sensibles recibe aparte la pista (termination_sensitive_hint).
  if p_cause = 'unjustified_dismissal' then
    v_warn := v_warn || to_jsonb('Antes de un despido revisa con RRHH los datos sensibles: una protección especial (discapacidad o sustitución) cambia la causa y la indemnización.'::text);
    if exists (select 1 from public.employee_leaves l
                where l.employee_id = p_employee and l.kind in ('maternidad', 'lactancia')
                  and p_on between l.starts_on and l.ends_on) then
      v_warn := v_warn || to_jsonb('La salida cae en una licencia de maternidad o en la lactancia: el despido sería ineficaz (CT art. 195.1); revisa la causa con el abogado.'::text);
    end if;
  end if;
  if p_cause = 'resignation' and public.try_date(p_opts->>'notice_on') is null then
    v_warn := v_warn || to_jsonb('Sin fecha de aviso: el desahucio corresponde a la renuncia con aviso (CT arts. 184 y 185); sin aviso, revisa el art. 190 con el abogado.'::text);
  end if;
  if p_cause = 'resignation' and public.try_date(p_opts->>'notice_on') is not null
     and p_on - public.try_date(p_opts->>'notice_on') < public.legal_num('resignation_notice_days', p_on) then
    v_warn := v_warn || to_jsonb(format('El aviso de la renuncia llegó con menos de %s días (CT art. 184).',
                                        trim_scale(public.legal_num('resignation_notice_days', p_on))));
  end if;
  if v_years >= public.legal_num('employer_pension_full_years', p_on) then
    v_warn := v_warn || to_jsonb(format('Con %s años o más hay jubilación patronal completa (CT art. 216): es un cálculo actuarial aparte.',
                                        trim_scale(public.legal_num('employer_pension_full_years', p_on))));
  elsif v_years >= public.legal_num('employer_pension_partial_years', p_on) and p_cause <> 'resignation' then
    v_warn := v_warn || to_jsonb(format('Con %s años o más, el despido da jubilación patronal proporcional (CT art. 188): es un cálculo actuarial aparte.',
                                        trim_scale(public.legal_num('employer_pension_partial_years', p_on))));
  end if;
  if exists (select 1 from jsonb_array_elements(v_lines) l where l->>'concept' in ('vacation_unused', 'vacation_proportional')) then
    v_notes := v_notes || to_jsonb('Las vacaciones pagadas al salir y la reliquidación del IR van al formulario 107: revísalo con el contador.'::text);
  end if;

  -- Posición y lado de cada rubro (todos son ingresos; los descuentos son manuales).
  select coalesce(jsonb_agg(l || jsonb_build_object('side', 'income', 'position', o) order by o), '[]'::jsonb)
    into v_lines from jsonb_array_elements(v_lines) with ordinality as t(l, o);
  select coalesce(sum((l->>'amount')::numeric), 0) into v_income from jsonb_array_elements(v_lines) l;
  v_deduct := 0;
  return jsonb_build_object('ok', true,
    'service', jsonb_build_object('days_360', v_d360, 'years', v_full, 'years_decimal', v_years,
                                  'from', v_e.hired_on, 'to', p_on),
    'reference_remuneration', v_r, 'reference_source', v_r_source, 'best_remuneration', v_best,
    'lines', v_lines, 'income_total', v_income, 'deduction_total', v_deduct, 'net', v_income - v_deduct,
    'notes', v_notes, 'warnings', v_warn, 'params', v_params);
end $$;
revoke all on function public.termination_compute(uuid, date, text, jsonb) from public, anon, authenticated;
