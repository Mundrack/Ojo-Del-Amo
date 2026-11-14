-- =====================================================================
-- 8.2 · RRHH: lo vencido se anonimiza, no se borra (R6). Pruebas como
-- postgres; cada bloque va en una transacción que se deshace.
--
-- 1) hr_anonymize_expired: con los plazos legales (salud 3 años, ficha 5,
--    nómina 7), anonimiza lo de salud, la ficha, la copia de los datos en
--    roles, salidas y utilidades, y los avisos de la nómina; deja los montos
--    y las fechas; respeta el documento retenido por un juicio; no toca lo
--    vigente; y una segunda corrida no hace nada.
-- 2) Los candados: una ficha anonimizada no se edita (salvo el cargo o la
--    sucursal), lo cerrado no cambia fuera de la conservación y, dentro, solo
--    cambia la copia de los datos; nadie por la API corre estas funciones.
-- 3) La conservación mensual (run_scheduled_retention) lo cuenta en
--    retention_runs.hr_anonymized.
-- Las personas son sintéticas (cédulas que no son de nadie).
-- =====================================================================
\set ON_ERROR_STOP on

-- Lo vencido y lo vigente de cuatro personas, sin disparadores (como los
-- datos de hace años): «vieja» salió hace 8 años (todo vencido), «media»
-- hace 4 (solo salud), «retenida» hace 8 con un documento en juicio y
-- «activa» trabaja hoy.
create or replace function pg_temp.seed() returns jsonb language plpgsql as $$
declare
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_type   uuid := (select id from public.employee_document_types order by code limit 1);
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
  v_old    uuid;
  v_mid    uuid;
  v_hold   uuid;
  v_new    uuid;
  v_e      uuid;
  v_run_old uuid;
  v_run_new uuid;
  v_ps_old uuid;
  v_ps_new uuid;
  v_names  jsonb;
begin
  execute 'set local session_replication_role = replica';
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on, terminated_on,
                                status, retention_until, email, phone, address, gender, marital_status, origin)
  values (v_branch, 'CI Vieja', 'Conservación', '9900000001', '1980-05-17', v_today - interval '12 years',
          v_today - interval '8 years', 'terminated', v_today - interval '3 years', 'vieja@ci.test', '0990000001',
          'Calle sintética 1', 'F', 'casado', 'Quito')
  returning id into v_old;
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on, terminated_on,
                                status, retention_until, phone)
  values (v_branch, 'CI Media', 'Conservación', '9900000002', '1985-03-02', v_today - interval '9 years',
          v_today - interval '4 years', 'terminated', v_today + interval '1 year', '0990000002')
  returning id into v_mid;
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on, terminated_on,
                                status, retention_until, phone)
  values (v_branch, 'CI Retenida', 'Conservación', '9900000003', '1979-11-20', v_today - interval '12 years',
          v_today - interval '8 years', 'terminated', v_today - interval '3 years', '0990000003')
  returning id into v_hold;
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on, phone)
  values (v_branch, 'CI Activa', 'Conservación', '9900000004', '1995-07-09', v_today - interval '2 years', '0990000004')
  returning id into v_new;

  foreach v_e in array array[v_old, v_mid, v_hold, v_new] loop
    insert into public.employee_payroll (employee_id, base_salary, bank_name, bank_account_last4, ir_personal_expenses)
    values (v_e, 600, 'Banco CI', '1234', 3000);
    insert into public.employee_sensitive (employee_id, disability, disability_pct, catastrophic_illness, bank_account,
                                           police_record_verified, police_record_verified_on)
    values (v_e, true, 40, true, '1234567890', true, v_today - interval '9 years');
    insert into public.employee_dependents (employee_id, relationship, birth_date, disability)
    values (v_e, 'hijo', '2010-01-15', true);
    insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, note)
    values (v_e, 'enfermedad', (v_today - interval '9 years')::date, (v_today - interval '9 years')::date + 2,
            'Nota de salud sintética');
    insert into public.employee_requests (employee_id, kind, detail, due_on, answer, answered_at)
    values (v_e, 'correction', 'Corrijan mi dirección, por favor', v_today - interval '9 years', 'Hecho', now());
    insert into public.employee_documents (employee_id, type_id, file_path, file_name, mime, status, medical_from,
                                           medical_to, medical_days, file_removed_at, legal_hold, legal_hold_reason)
    values (v_e, v_type, 'ci-conservacion/' || gen_random_uuid(), 'certificado_' || left(v_e::text, 8) || '.pdf',
            'application/pdf', 'deleted', (v_today - interval '9 years')::date, (v_today - interval '9 years')::date + 2, 3,
            case when v_e = v_hold then null else now() end, v_e = v_hold,
            case when v_e = v_hold then 'Juicio laboral sintético' end);
  end loop;

  -- Una nómina de hace 8 años (vencida) y una de hace 2 meses (vigente).
  insert into public.payroll_runs (period, status, warnings, blockers)
  values (date_trunc('month', v_today - interval '8 years')::date, 'closed',
          '["CI Vieja Conservación: aviso sintético", "CI Retenida Conservación: otro aviso"]', '[]')
  on conflict (tenant_id, period) do update set status = 'closed', warnings = excluded.warnings, blockers = excluded.blockers
  returning id into v_run_old;
  insert into public.payroll_runs (period, status, warnings, blockers)
  values (date_trunc('month', v_today - interval '2 months')::date, 'closed', '["CI Activa Conservación: aviso vigente"]', '[]')
  on conflict (tenant_id, period) do update set status = 'closed', warnings = excluded.warnings, blockers = excluded.blockers
  returning id into v_run_new;
  foreach v_e in array array[v_old, v_hold] loop
    v_names := (select jsonb_build_object('first_names', first_names, 'last_names', last_names, 'id_type', id_type,
                                          'id_number', id_number, 'base_salary', 600, 'branch', 'CI')
                  from public.employees where id = v_e);
    insert into public.payroll_slips (run_id, employee_id, branch_id, snapshot, paid_days, gross, taxable, income_tax,
                                      income_total, deduction_total, net, employer_cost)
    values (v_run_old, v_e, v_branch, v_names, 30, 600, 543.30, 0, 600, 56.70, 543.30, 700);
  end loop;
  insert into public.payroll_slips (run_id, employee_id, branch_id, snapshot, paid_days, gross, taxable, income_tax,
                                    income_total, deduction_total, net, employer_cost)
  select v_run_new, v_new, v_branch,
         jsonb_build_object('first_names', first_names, 'last_names', last_names, 'id_number', id_number),
         30, 600, 543.30, 0, 600, 56.70, 543.30, 700
    from public.employees where id = v_new;

  insert into public.payroll_adjustments (run_id, employee_id, kind, amount, note)
  select v_run_old, id, 'advance', 50, 'Anticipo sintético de ' || first_names
    from public.employees where id in (v_old, v_hold);

  -- Las salidas pagadas: la de hace 8 años vence (7), la de hace 4 no.
  insert into public.employee_terminations (employee_id, terminated_on, cause, cause_note, status, snapshot, net)
  select id, terminated_on, 'resignation', 'Nota de la salida con datos', 'paid',
         jsonb_build_object('first_names', first_names, 'last_names', last_names, 'id_number', id_number,
                            'base_salary', 600),
         1234.56
    from public.employees where id in (v_old, v_mid, v_hold);
  insert into public.employee_termination_lines (termination_id, position, concept, side, amount, formula, note)
  select t.id, 1, 'pending_salary', 'income', 100, 'sintético', 'Nota de la línea con datos'
    from public.employee_terminations t where t.employee_id in (v_old, v_mid, v_hold);

  -- Utilidades pagadas: las de hace 9 ejercicios vencen; las del año pasado no.
  insert into public.profit_sharing_runs (legal_entity_id, fiscal_year, profit_base, profit_source_note, status)
  values (v_entity, extract(year from v_today)::int - 9, 1000, 'Prueba de la conservación', 'paid')
  on conflict (tenant_id, legal_entity_id, fiscal_year) do update set status = 'paid'
  returning id into v_ps_old;
  insert into public.profit_sharing_runs (legal_entity_id, fiscal_year, profit_base, profit_source_note, status)
  values (v_entity, extract(year from v_today)::int - 1, 1000, 'Prueba de la conservación', 'paid')
  on conflict (tenant_id, legal_entity_id, fiscal_year) do update set status = 'paid'
  returning id into v_ps_new;
  insert into public.profit_sharing_lines (run_id, employee_id, snapshot, share_total)
  select v_ps_old, id, jsonb_build_object('first_names', first_names, 'last_names', last_names, 'id_number', id_number), 55.5
    from public.employees where id in (v_old, v_hold);
  insert into public.profit_sharing_lines (run_id, employee_id, snapshot, share_total)
  select v_ps_new, id, jsonb_build_object('first_names', first_names, 'last_names', last_names, 'id_number', id_number), 66.6
    from public.employees where id = v_new;
  execute 'set local session_replication_role = origin';

  return jsonb_build_object('old', v_old, 'mid', v_mid, 'hold', v_hold, 'new', v_new,
    'run_old', v_run_old, 'run_new', v_run_new, 'ps_old', v_ps_old, 'ps_new', v_ps_new);
end $$;

-- ---------------------------------------------------------------------
-- 1) Lo vencido se anonimiza; lo vigente y lo retenido, no
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_ids  jsonb := pg_temp.seed();
  v_old  uuid := (v_ids->>'old')::uuid;
  v_mid  uuid := (v_ids->>'mid')::uuid;
  v_hold uuid := (v_ids->>'hold')::uuid;
  v_new  uuid := (v_ids->>'new')::uuid;
  v_r    jsonb;
  v_e    public.employees%rowtype;
  v_s    public.employee_sensitive%rowtype;
  v_id   uuid;
  v_snap jsonb;
begin
  v_r := public.hr_anonymize_expired();
  if (v_r->>'employees')::int < 1 or (v_r->>'health')::int < 2 or (v_r->>'slips')::int < 1
     or (v_r->>'terminations')::int < 1 or (v_r->>'profit_lines')::int < 1 then
    raise exception 'FALLA §1a: la corrida no contó lo vencido: %', v_r;
  end if;

  -- La ficha vencida: sin nombres, cédula ni contacto; del nacimiento, el año.
  select * into v_e from public.employees where id = v_old;
  if v_e.first_names <> 'Persona' or v_e.last_names <> 'anonimizada' or v_e.id_number not like 'ANON-%'
     or v_e.birth_date <> '1980-01-01' or v_e.email is not null or v_e.phone is not null or v_e.address is not null
     or v_e.gender is not null or v_e.marital_status is not null or v_e.origin is not null
     or v_e.anonymized_at is null or v_e.hired_on is null or v_e.terminated_on is null then
    raise exception 'FALLA §1b: la ficha vencida no quedó anonimizada (o perdió sus fechas): %', to_jsonb(v_e);
  end if;
  if exists (select 1 from public.employee_payroll where employee_id = v_old
              and (bank_name is not null or bank_account_last4 is not null or ir_personal_expenses <> 0 or base_salary <> 600))
     or exists (select 1 from public.employee_requests where employee_id = v_old
                 and (detail <> '[anonimizado]' or answer <> '[anonimizado]')) then
    raise exception 'FALLA §1c: la nómina de la ficha o sus pedidos guardan datos (o perdió el sueldo)';
  end if;

  -- Salud vencida (la vieja y la media): lo sensible, las notas, las cargas y el certificado.
  foreach v_id in array array[v_old, v_mid] loop
    select * into v_s from public.employee_sensitive where employee_id = v_id;
    if v_s.disability or v_s.disability_pct is not null or v_s.catastrophic_illness or v_s.bank_account is not null
       or v_s.police_record_verified or v_s.police_record_verified_on is not null
       or exists (select 1 from public.employee_leaves where employee_id = v_id and note is not null)
       or not exists (select 1 from public.employee_leaves where employee_id = v_id and kind = 'enfermedad')
       or exists (select 1 from public.employee_dependents where employee_id = v_id and (birth_date is not null or disability))
       or exists (select 1 from public.employee_documents where employee_id = v_id
                   and (medical_from is not null or medical_days is not null)) then
      raise exception 'FALLA §1d: lo de salud vencido de % sigue ahí (o se perdió la novedad)', v_id;
    end if;
  end loop;
  -- La media conserva su ficha (vence en un año) y el nombre del archivo.
  if (select first_names from public.employees where id = v_mid) <> 'CI Media'
     or (select anonymized_at from public.employees where id = v_mid) is not null
     or not exists (select 1 from public.employee_documents where employee_id = v_mid and file_name like 'certificado_%') then
    raise exception 'FALLA §1e: la ficha de la media se tocó antes de tiempo';
  end if;
  if exists (select 1 from public.employee_documents where employee_id = v_old and file_name <> 'documento') then
    raise exception 'FALLA §1f: el archivo ya borrado de la ficha anonimizada conserva su nombre';
  end if;

  -- La retenida por un juicio y la activa, intactas.
  foreach v_id in array array[v_hold, v_new] loop
    if (select first_names from public.employees where id = v_id) not like 'CI %'
       or not (select disability from public.employee_sensitive where employee_id = v_id)
       or not exists (select 1 from public.employee_leaves where employee_id = v_id and note is not null) then
      raise exception 'FALLA §1g: se tocó la ficha de % (retenida o activa)', v_id;
    end if;
  end loop;

  -- El rol vencido: sin nombres ni cédula, con sus montos y lo demás.
  select snapshot into v_snap from public.payroll_slips where run_id = (v_ids->>'run_old')::uuid and employee_id = v_old;
  if v_snap->>'first_names' <> 'Persona' or v_snap ? 'id_number' or v_snap->>'anonymized' <> 'true'
     or v_snap->>'base_salary' <> '600' or v_snap->>'branch' <> 'CI'
     or (select gross from public.payroll_slips where run_id = (v_ids->>'run_old')::uuid and employee_id = v_old) <> 600 then
    raise exception 'FALLA §1h: el rol vencido no quedó como se espera: %', v_snap;
  end if;
  -- El de la retenida, en la misma nómina, no; y su nómina conserva los avisos.
  if (select snapshot->>'first_names' from public.payroll_slips
       where run_id = (v_ids->>'run_old')::uuid and employee_id = v_hold) <> 'CI Retenida'
     or (select warnings from public.payroll_runs where id = (v_ids->>'run_old')::uuid)->>0 not like 'CI Vieja%' then
    raise exception 'FALLA §1i: con una persona retenida, la nómina vencida no debía perder sus avisos';
  end if;
  -- El rol y los avisos vigentes, intactos.
  if (select snapshot->>'first_names' from public.payroll_slips where run_id = (v_ids->>'run_new')::uuid) <> 'CI Activa'
     or (select warnings->>0 from public.payroll_runs where id = (v_ids->>'run_new')::uuid) not like 'CI Activa%' then
    raise exception 'FALLA §1j: se tocó la nómina vigente';
  end if;

  -- Las salidas: la vencida sin datos ni nota, con su neto; la media no.
  if (select snapshot->>'last_names' from public.employee_terminations where employee_id = v_old) <> 'anonimizada'
     or (select cause_note from public.employee_terminations where employee_id = v_old) is not null
     or (select net from public.employee_terminations where employee_id = v_old) <> 1234.56
     or (select snapshot->>'first_names' from public.employee_terminations where employee_id = v_mid) <> 'CI Media'
     or (select snapshot->>'first_names' from public.employee_terminations where employee_id = v_hold) <> 'CI Retenida' then
    raise exception 'FALLA §1k: las salidas no quedaron como se espera';
  end if;

  -- Las notas de los ajustes y de las líneas de la salida vencidos.
  if (select note from public.payroll_adjustments
       where run_id = (v_ids->>'run_old')::uuid and employee_id = v_old) <> '[anonimizado]'
     or (select note from public.payroll_adjustments
          where run_id = (v_ids->>'run_old')::uuid and employee_id = v_hold) not like 'Anticipo%'
     or exists (select 1 from public.employee_termination_lines l join public.employee_terminations t on t.id = l.termination_id
                 where t.employee_id = v_old and l.note is not null)
     or not exists (select 1 from public.employee_termination_lines l join public.employee_terminations t on t.id = l.termination_id
                     where t.employee_id = v_mid and l.note is not null)
     or (select sum(l.amount) from public.employee_termination_lines l join public.employee_terminations t on t.id = l.termination_id
          where t.employee_id = v_old) <> 100 then
    raise exception 'FALLA §1n: las notas de los ajustes y de las líneas de la salida no quedaron como se espera';
  end if;

  -- Las utilidades: las de hace 9 ejercicios, sin datos; las del año pasado, intactas.
  if (select snapshot->>'first_names' from public.profit_sharing_lines
       where run_id = (v_ids->>'ps_old')::uuid and employee_id = v_old) <> 'Persona'
     or (select share_total from public.profit_sharing_lines
          where run_id = (v_ids->>'ps_old')::uuid and employee_id = v_old) <> 55.5
     or (select snapshot->>'first_names' from public.profit_sharing_lines
          where run_id = (v_ids->>'ps_old')::uuid and employee_id = v_hold) <> 'CI Retenida'
     or (select snapshot->>'first_names' from public.profit_sharing_lines where run_id = (v_ids->>'ps_new')::uuid) <> 'CI Activa' then
    raise exception 'FALLA §1l: las utilidades no quedaron como se espera';
  end if;

  -- Una segunda corrida no encuentra nada.
  v_r := public.hr_anonymize_expired();
  -- F-179: accounts, las cuentas del panel retiradas.
  if v_r <> '{"health": 0, "employees": 0, "accounts": 0, "slips": 0, "terminations": 0, "profit_lines": 0}'::jsonb then
    raise exception 'FALLA §1m: la segunda corrida hizo algo: %', v_r;
  end if;
  raise notice 'OK §1: lo vencido se anonimiza por plazo (salud, ficha, roles, salidas, utilidades y avisos), con sus montos; lo vigente y lo retenido no; dos veces es lo mismo';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Los candados
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_ids  jsonb := pg_temp.seed();
  v_old  uuid := (v_ids->>'old')::uuid;
  v_mid  uuid := (v_ids->>'mid')::uuid;
  v_ok   boolean;
begin
  perform public.hr_anonymize_expired();
  -- La ficha anonimizada no se edita, ni sus tablas.
  begin
    update public.employees set phone = '0991111111' where id = v_old;
    raise exception 'FALLA §2a: se editó una ficha anonimizada';
  exception when sqlstate 'P0001' then
    if sqlerrm not like 'Esta ficha se anonimizó%' then raise; end if;
  end;
  begin
    insert into public.employee_leaves (employee_id, kind, starts_on, ends_on) values (v_old, 'permiso', current_date, current_date);
    raise exception 'FALLA §2b: se agregó una novedad a una ficha anonimizada';
  exception when sqlstate 'P0001' then
    if sqlerrm not like 'Esta ficha se anonimizó%' then raise; end if;
  end;
  begin
    update public.employee_sensitive set bank_account = '9876543210' where employee_id = v_old;
    raise exception 'FALLA §2c: se escribió lo sensible de una ficha anonimizada';
  exception when sqlstate 'P0001' then
    if sqlerrm not like 'Esta ficha se anonimizó%' then raise; end if;
  end;
  -- El cargo sí (lo cambia otra tabla al archivar un cargo).
  update public.employees set position_id = null where id = v_old;
  -- Una ficha que no se anonimizó se edita como siempre.
  update public.employees set phone = '0992222222' where id = v_mid;

  -- Lo cerrado no cambia fuera de la conservación…
  v_ok := false;
  begin
    update public.payroll_slips set snapshot = '{}' where run_id = (v_ids->>'run_new')::uuid;
  exception when check_violation then v_ok := true;
  end;
  if not v_ok then raise exception 'FALLA §2d: un rol cerrado cambió fuera de la conservación'; end if;
  -- …y dentro solo cambia la copia de los datos (no los montos).
  perform set_config('ojo.retention', '1', true);
  v_ok := false;
  begin
    update public.payroll_slips set gross = 1 where run_id = (v_ids->>'run_new')::uuid;
  exception when check_violation then v_ok := true;
  end;
  if not v_ok then raise exception 'FALLA §2e: la conservación pudo cambiar el monto de un rol'; end if;
  v_ok := false;
  begin
    update public.employee_terminations set net = 1 where employee_id = v_mid;
  exception when check_violation then v_ok := true;
  end;
  if not v_ok then raise exception 'FALLA §2f: la conservación pudo cambiar el neto de una salida'; end if;
  v_ok := false;
  begin
    update public.payroll_adjustments set amount = 1 where run_id = (v_ids->>'run_old')::uuid;
  exception when check_violation then v_ok := true;
  end;
  if not v_ok then raise exception 'FALLA §2e2: la conservación pudo cambiar el monto de un ajuste'; end if;
  v_ok := false;
  begin
    update public.payroll_runs set status = 'draft' where id = (v_ids->>'run_new')::uuid;
  exception when check_violation then v_ok := true;
  end;
  if not v_ok then raise exception 'FALLA §2g: la conservación pudo reabrir una nómina cerrada'; end if;
  perform set_config('ojo.retention', '', true);

  -- Nadie por la API.
  if has_function_privilege('authenticated', 'public.hr_anonymize_expired()', 'EXECUTE')
     or has_function_privilege('anon', 'public.hr_anonymize_expired()', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.hr_anonymized_snapshot(jsonb)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.employee_on_legal_hold(uuid)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.employee_anonymized_guard()', 'EXECUTE') then
    raise exception 'FALLA §2h: la API puede correr una función de la conservación de RRHH';
  end if;
  raise notice 'OK §2: la ficha anonimizada no se edita (salvo el cargo y la sucursal); lo cerrado cambia solo en la conservación y solo la copia de los datos; nada por la API';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) La conservación mensual lo cuenta
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_ids jsonb := pg_temp.seed();
  v_r   jsonb;
begin
  v_r := public.run_scheduled_retention('manual');
  if v_r->>'ok' <> 'true' or (v_r->'hr_anonymized'->>'employees')::int < 1 then
    raise exception 'FALLA §3a: la conservación no corrió lo de RRHH: %', v_r;
  end if;
  if (select (hr_anonymized->>'slips')::int from public.retention_runs where id = (v_r->>'run_id')::bigint) < 1 then
    raise exception 'FALLA §3b: retention_runs no guardó lo de RRHH';
  end if;
  if (select anonymized_at from public.employees where id = (v_ids->>'old')::uuid) is null then
    raise exception 'FALLA §3c: la conservación mensual no anonimizó la ficha vencida';
  end if;
  raise notice 'OK §3: la conservación mensual anonimiza lo vencido de RRHH y lo cuenta en retention_runs';
end $$;
rollback;
