-- =====================================================================
-- 8.2 · RRHH: lo vencido se anonimiza, no se borra (R6)
-- =====================================================================
-- docs/02 «Conservación» dejaba dos filas pendientes: la nómina (7 años
-- desde el periodo) y la liquidación y las utilidades (7 años desde la
-- salida o el ejercicio). La ficha se conserva 5 años después de la salida
-- (employees.retention_until) y lo de salud, 3; nada de eso se aplicaba. Con
-- R6 (el dueño, 20-oct: nunca borrar, dejar registro) no se borra: se quitan
-- los datos que identifican a la persona y quedan los montos, las fechas y
-- las firmas de cada paso.
-- - hr_anonymize_expired(): la llama la conservación mensual
--   (run_scheduled_retention v5), que cuenta lo hecho en
--   retention_runs.hr_anonymized. Por plazo, con los parámetros legales:
--   · salud (health_record_retention_years después de la salida): lo
--     sensible de la ficha, las notas de las novedades y, de las cargas, la
--     fecha de nacimiento y la discapacidad;
--   · la ficha (retention_until): nombres, cédula, contacto, la cuenta del
--     panel, la cuenta bancaria, los datos del impuesto a la renta y los
--     pedidos de corrección o copia; del nacimiento queda el año. Queda
--     anonymized_at y ya no se edita (employee_anonymized_guard);
--   · la nómina, la liquidación y las utilidades
--     (payroll_record_retention_years desde el fin del periodo, la salida o
--     el fin del ejercicio): la copia de los datos de la persona (snapshot),
--     los avisos de la nómina y las notas de los ajustes, de las líneas de
--     la salida y de su causa.
--   · Un documento retenido por un juicio (legal_hold) detiene todo lo de
--     esa persona, como ya detiene el borrado de sus archivos (G10).
-- - Los candados de la nómina (payroll_lock_guard v2) y de G13
--   (g13_lock_guard v2) dejan pasar solo ese cambio y solo dentro de la
--   conservación (ojo.retention, que la API no puede fijar).
-- Idempotente: se puede correr dos veces.
-- =====================================================================

alter table public.employees add column if not exists anonymized_at timestamptz;
comment on column public.employees.anonymized_at is
  '8.2: cuándo la conservación anonimizó la ficha al vencer retention_until; desde entonces no se edita.';
alter table public.retention_runs add column if not exists hr_anonymized jsonb;
comment on column public.retention_runs.hr_anonymized is
  '8.2: lo que anonimizó hr_anonymize_expired en esta corrida: {health, employees, slips, terminations, profit_lines}.';

-- La copia de los datos de la persona (snapshot de un rol, una salida o
-- unas utilidades) sin lo que la identifica; queda la marca «anonymized».
create or replace function public.hr_anonymized_snapshot(p jsonb)
returns jsonb
language sql immutable
set search_path = public
as $$
  select case when p ?| array['first_names', 'last_names', 'id_number']
              then (p - array['first_names', 'last_names', 'id_number'])
                   || jsonb_build_object('first_names', 'Persona', 'last_names', 'anonimizada')
              else coalesce(p, '{}'::jsonb) end
         || jsonb_build_object('anonymized', true);
$$;
revoke all on function public.hr_anonymized_snapshot(jsonb) from public, anon, authenticated;
comment on function public.hr_anonymized_snapshot(jsonb) is
  '8.2: la copia de los datos de la persona sin nombres ni cédula, con la marca anonymized.';

-- ¿Algún documento de la persona está retenido por un juicio (G10)?
create or replace function public.employee_on_legal_hold(p_employee uuid)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists (select 1 from public.employee_documents d where d.employee_id = p_employee and d.legal_hold);
$$;
revoke all on function public.employee_on_legal_hold(uuid) from public, anon, authenticated;
comment on function public.employee_on_legal_hold(uuid) is
  '8.2: true si la persona tiene un documento retenido por un juicio (legal_hold): la conservación no la toca.';


-- Lo vencido de RRHH, anonimizado (la llama run_scheduled_retention). Sin
-- sesión: la usan el job mensual y el botón «Aplicar ahora».
create or replace function public.hr_anonymize_expired()
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_doc_name constant text := 'documento';
  c_anon     constant text := '[anonimizado]';
  c_notice   constant text := 'Aviso del cálculo, anonimizado por el plazo de conservación.';
  v_today    date := (now() at time zone 'America/Guayaquil')::date;
  v_health   int := public.legal_num('health_record_retention_years')::int;
  v_payroll  int := public.legal_num('payroll_record_retention_years')::int;
  v_ids      uuid[];
  v_emps     uuid[];
  v_slips    int := 0;
  v_terms    int := 0;
  v_profit   int := 0;
begin
  -- Los candados y employee_anonymized_guard dejan pasar solo esto.
  perform set_config('ojo.retention', '1', true);

  -- a) Salud: pasados health_record_retention_years desde la salida (y,
  --    por si ese plazo fuera más largo, también al vencer la ficha).
  select coalesce(array_agg(e.id), '{}'::uuid[]) into v_ids
    from public.employees e
   where e.status = 'terminated' and e.terminated_on is not null
     and (e.terminated_on + make_interval(years => v_health) < v_today
          or (e.retention_until is not null and e.retention_until < v_today))
     and not public.employee_on_legal_hold(e.id)
     and (exists (select 1 from public.employee_sensitive s
                   where s.employee_id = e.id
                     and (s.disability or s.disability_pct is not null or s.disability_substitute
                          or s.catastrophic_illness or s.bank_account is not null or s.police_record_verified
                          or s.police_record_verified_on is not null or s.police_record_verified_by is not null
                          or s.substituted_id_type is not null or s.substituted_id is not null))
          or exists (select 1 from public.employee_leaves l where l.employee_id = e.id and l.note is not null)
          or exists (select 1 from public.employee_dependents d
                      where d.employee_id = e.id and (d.birth_date is not null or d.disability))
          or exists (select 1 from public.employee_documents d
                      where d.employee_id = e.id and d.file_removed_at is not null
                        and (d.medical_from is not null or d.medical_to is not null or d.medical_days is not null)));
  update public.employee_sensitive
     set disability = false, disability_pct = null, disability_substitute = false, catastrophic_illness = false,
         bank_account = null, police_record_verified = false, police_record_verified_on = null,
         police_record_verified_by = null, substituted_id_type = null, substituted_id = null, updated_at = now()
   where employee_id = any(v_ids);
  update public.employee_leaves set note = null where employee_id = any(v_ids) and note is not null;
  update public.employee_dependents set birth_date = null, disability = false
   where employee_id = any(v_ids) and (birth_date is not null or disability);
  -- De un certificado médico ya borrado del bucket quedan solo el tipo y las fechas de subida.
  update public.employee_documents set medical_from = null, medical_to = null, medical_days = null
   where employee_id = any(v_ids) and file_removed_at is not null
     and (medical_from is not null or medical_to is not null or medical_days is not null);

  -- b) La ficha: vencida retention_until (5 años después de la salida).
  select coalesce(array_agg(e.id), '{}'::uuid[]) into v_emps
    from public.employees e
   where e.status = 'terminated' and e.anonymized_at is null
     and e.retention_until is not null and e.retention_until < v_today
     and not public.employee_on_legal_hold(e.id);
  update public.employee_payroll
     set bank_name = null, bank_account_last4 = null, ir_personal_expenses = 0, ir_other_income = 0,
         ir_other_withheld = 0, ir_other_iess = 0, updated_at = now()
   where employee_id = any(v_emps);
  update public.employee_requests
     set detail = c_anon, answer = case when answer is not null then c_anon end
   where employee_id = any(v_emps);
  update public.employees
     set first_names = 'Persona', last_names = 'anonimizada', id_type = 'pasaporte',
         id_number = 'ANON-' || upper(left(replace(id::text, '-', ''), 12)),
         birth_date = make_date(extract(year from birth_date)::int, 1, 1),
         origin = null, marital_status = null, address = null, email = null, phone = null, gender = null,
         user_id = null, anonymized_at = now(), updated_at = now()
   where id = any(v_emps);
  -- De una ficha anonimizada, el nombre de cada archivo ya borrado del bucket.
  update public.employee_documents d
     set file_name = c_doc_name, status_note = null
    from public.employees e
   where e.id = d.employee_id and e.anonymized_at is not null
     and d.file_removed_at is not null and (d.file_name <> c_doc_name or d.status_note is not null);

  -- c) La nómina, la liquidación y las utilidades: pasados
  --    payroll_record_retention_years desde el fin del periodo, la salida o
  --    el fin del ejercicio, la copia de los datos de la persona.
  update public.payroll_slips s
     set snapshot = public.hr_anonymized_snapshot(s.snapshot)
    from public.payroll_runs r
   where r.id = s.run_id and r.status = 'closed'
     and (r.period + interval '1 month' + make_interval(years => v_payroll))::date <= v_today
     and not coalesce((s.snapshot->>'anonymized')::boolean, false)
     and not public.employee_on_legal_hold(s.employee_id);
  get diagnostics v_slips = row_count;
  -- La nota de cada ajuste de esas nóminas es texto libre (puede nombrar o
  -- contar algo de la persona).
  update public.payroll_adjustments a
     set note = c_anon
    from public.payroll_runs r
   where r.id = a.run_id and r.status = 'closed'
     and (r.period + interval '1 month' + make_interval(years => v_payroll))::date <= v_today
     and a.note <> c_anon
     and not public.employee_on_legal_hold(a.employee_id);
  -- Los avisos de esas nóminas nombran a las personas («Nombre Apellido: …»):
  -- quedan cuántos hubo, sin el texto.
  update public.payroll_runs r
     set warnings = (select coalesce(jsonb_agg(to_jsonb(c_notice)), '[]'::jsonb) from jsonb_array_elements(r.warnings)),
         blockers = (select coalesce(jsonb_agg(to_jsonb(c_notice)), '[]'::jsonb) from jsonb_array_elements(r.blockers))
   where r.status = 'closed'
     and (r.period + interval '1 month' + make_interval(years => v_payroll))::date <= v_today
     and exists (select 1 from jsonb_array_elements_text(r.warnings || r.blockers) w where w <> c_notice)
     and not exists (select 1 from public.payroll_slips s
                      where s.run_id = r.id and public.employee_on_legal_hold(s.employee_id));
  update public.employee_terminations t
     set snapshot = public.hr_anonymized_snapshot(t.snapshot), cause_note = null
   where t.status in ('paid', 'cancelled')
     and (t.terminated_on + make_interval(years => v_payroll))::date < v_today
     and not coalesce((t.snapshot->>'anonymized')::boolean, false)
     and not public.employee_on_legal_hold(t.employee_id);
  get diagnostics v_terms = row_count;
  update public.employee_termination_lines l
     set note = null
    from public.employee_terminations t
   where t.id = l.termination_id and t.status in ('paid', 'cancelled')
     and (t.terminated_on + make_interval(years => v_payroll))::date < v_today
     and l.note is not null
     and not public.employee_on_legal_hold(t.employee_id);
  update public.profit_sharing_lines l
     set snapshot = public.hr_anonymized_snapshot(l.snapshot)
    from public.profit_sharing_runs r
   where r.id = l.run_id and r.status = 'paid'
     and (make_date(r.fiscal_year + 1, 1, 1) + make_interval(years => v_payroll))::date <= v_today
     and not coalesce((l.snapshot->>'anonymized')::boolean, false)
     and not public.employee_on_legal_hold(l.employee_id);
  get diagnostics v_profit = row_count;

  perform set_config('ojo.retention', '', true);
  return jsonb_build_object('health', coalesce(array_length(v_ids, 1), 0),
    'employees', coalesce(array_length(v_emps, 1), 0),
    'slips', v_slips, 'terminations', v_terms, 'profit_lines', v_profit);
end $$;
revoke all on function public.hr_anonymize_expired() from public, anon, authenticated;
comment on function public.hr_anonymize_expired() is
  '8.2 (R6): anonimiza lo vencido de RRHH sin borrarlo: salud (health_record_retention_years tras la salida), la ficha (retention_until), y la copia de los datos de la persona en roles, salidas y utilidades (payroll_record_retention_years). Respeta legal_hold. Solo la llama run_scheduled_retention.';

-- Una ficha anonimizada ya no cambia: ni ella, ni su nómina, lo sensible,
-- las cargas, los pedidos de corrección ni las novedades. Pasa solo la
-- conservación (ojo.retention) y, en la ficha, lo que cambian otras tablas
-- al archivar o mover (el cargo y la sucursal).
create or replace function public.employee_anonymized_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_emp uuid;
begin
  if coalesce(current_setting('ojo.retention', true), '') = '1' then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  -- Cada tabla en su rama: la ficha no tiene employee_id.
  if tg_table_name = 'employees' then
    if old.anonymized_at is null then
      return case when tg_op = 'DELETE' then old else new end;
    end if;
    if tg_op = 'UPDATE'
       and (to_jsonb(new) - array['position_id', 'branch_id', 'updated_at'])
           = (to_jsonb(old) - array['position_id', 'branch_id', 'updated_at']) then
      return new;
    end if;
    v_emp := old.id;
  elsif tg_op = 'DELETE' then
    v_emp := old.employee_id;
  else
    v_emp := new.employee_id;
  end if;
  if exists (select 1 from public.employees where id = v_emp and anonymized_at is not null) then
    raise exception 'Esta ficha se anonimizó al vencer su plazo de conservación: ya no cambia.'
      using errcode = 'P0001';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
revoke all on function public.employee_anonymized_guard() from public, anon, authenticated;
comment on function public.employee_anonymized_guard() is
  '8.2: una ficha anonimizada (employees.anonymized_at) ya no cambia, ni sus tablas; pasa solo la conservación.';

do $$
declare t text;
begin
  foreach t in array array['employees', 'employee_payroll', 'employee_sensitive', 'employee_dependents',
                           'employee_requests', 'employee_leaves'] loop
    execute format('drop trigger if exists %I on public.%I', t || '_anonymized_guard', t);
    execute format('create trigger %I before %s on public.%I for each row execute function public.employee_anonymized_guard()',
                   t || '_anonymized_guard',
                   case when t = 'employees' then 'update or delete' else 'insert or update or delete' end, t);
  end loop;
end $$;

-- Los candados de la nómina y de G13: solo el cambio de la conservación.
create or replace function public.payroll_lock_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_run    uuid;
  v_status text;
begin
  -- 8.2: la conservación (hr_anonymize_expired) solo cambia la copia de los
  -- datos de la persona de un rol vencido, la nota de un ajuste y los
  -- avisos de su nómina.
  if tg_op = 'UPDATE' and coalesce(current_setting('ojo.retention', true), '') = '1'
     and ((tg_table_name = 'payroll_slips' and (to_jsonb(new) - 'snapshot') = (to_jsonb(old) - 'snapshot'))
          or (tg_table_name = 'payroll_adjustments' and (to_jsonb(new) - 'note') = (to_jsonb(old) - 'note'))
          or (tg_table_name = 'payroll_runs'
              and (to_jsonb(new) - array['warnings', 'blockers']) = (to_jsonb(old) - array['warnings', 'blockers']))) then
    return new;
  end if;
  if tg_table_name = 'payroll_runs' then
    if old.status = 'closed' then
      raise exception 'Una nómina cerrada no se modifica.' using errcode = 'check_violation';
    end if;
    if tg_op = 'DELETE' and old.status <> 'draft' then
      raise exception 'Una nómina que salió del borrador no se borra: devuélvela primero.' using errcode = 'check_violation';
    end if;
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  if tg_op = 'UPDATE' then
    if tg_table_name = 'payroll_lines' then
      if new.slip_id is distinct from old.slip_id or new.tenant_id is distinct from old.tenant_id then
        raise exception 'Un rubro no cambia de rol.' using errcode = 'check_violation';
      end if;
    elsif new.run_id is distinct from old.run_id or new.tenant_id is distinct from old.tenant_id
          or new.employee_id is distinct from old.employee_id then
      raise exception 'No cambia de nómina ni de persona.' using errcode = 'check_violation';
    end if;
  end if;
  if tg_table_name = 'payroll_lines' then
    select s.run_id into v_run from public.payroll_slips s
     where s.id = case when tg_op = 'DELETE' then old.slip_id else new.slip_id end;
  elsif tg_op = 'DELETE' then
    v_run := old.run_id;
  else
    v_run := new.run_id;
  end if;
  select status into v_status from public.payroll_runs where id = v_run;
  if v_status is not null and v_status <> 'draft' then
    raise exception 'Esta nómina ya no está en borrador.' using errcode = 'check_violation';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
revoke all on function public.payroll_lock_guard() from public, anon, authenticated;

create or replace function public.g13_lock_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_status text;
begin
  -- 8.2: la conservación solo cambia la copia de los datos de la persona y
  -- las notas (de la causa de la salida y de sus líneas) de lo vencido.
  if tg_op = 'UPDATE' and coalesce(current_setting('ojo.retention', true), '') = '1'
     and tg_table_name in ('employee_terminations', 'employee_termination_lines', 'profit_sharing_lines')
     and (to_jsonb(new) - array['snapshot', 'cause_note', 'note'])
         = (to_jsonb(old) - array['snapshot', 'cause_note', 'note']) then
    return new;
  end if;
  -- Cada tabla en su rama: un trigger compartido no puede leer campos que
  -- su tabla no tiene.
  if tg_table_name = 'employee_terminations' then
    if tg_op = 'DELETE' then
      raise exception 'Una salida no se borra: se cancela.' using errcode = 'check_violation';
    end if;
    if old.status in ('paid', 'cancelled') then
      raise exception 'Una salida pagada o cancelada ya no cambia.' using errcode = 'check_violation';
    end if;
    -- Solo los pasos del flujo (g13sec-10).
    if new.status is distinct from old.status
       and (old.status, new.status) not in (('draft', 'reviewed'), ('reviewed', 'approved'), ('approved', 'paid'),
                                            ('reviewed', 'draft'), ('approved', 'draft'),
                                            ('draft', 'cancelled'), ('reviewed', 'cancelled')) then
      raise exception 'Ese paso no existe en el flujo de una salida.' using errcode = 'check_violation';
    end if;
    -- Fuera del borrador solo cambian el estado y la firma de cada paso.
    if old.status in ('reviewed', 'approved')
       and (to_jsonb(new) - array['status', 'reviewed_at', 'reviewed_by', 'approved_at', 'approved_by', 'paid_at',
                                  'paid_by', 'paid_on', 'payment_reference', 'cancelled_at', 'cancelled_by',
                                  'cancel_reason'])
           is distinct from
           (to_jsonb(old) - array['status', 'reviewed_at', 'reviewed_by', 'approved_at', 'approved_by', 'paid_at',
                                  'paid_by', 'paid_on', 'payment_reference', 'cancelled_at', 'cancelled_by',
                                  'cancel_reason']) then
      raise exception 'Fuera del borrador no cambian los montos de la salida.' using errcode = 'check_violation';
    end if;
    return new;
  elsif tg_table_name = 'profit_sharing_runs' then
    if tg_op = 'DELETE' then
      if old.status = 'draft' then
        return old;
      end if;
      raise exception 'Unas utilidades fuera del borrador no se borran.' using errcode = 'check_violation';
    end if;
    if old.status = 'paid' then
      raise exception 'Unas utilidades pagadas ya no cambian.' using errcode = 'check_violation';
    end if;
    if new.status is distinct from old.status
       and (old.status, new.status) not in (('draft', 'reviewed'), ('reviewed', 'approved'), ('approved', 'paid'),
                                            ('reviewed', 'draft'), ('approved', 'draft')) then
      raise exception 'Ese paso no existe en el flujo de las utilidades.' using errcode = 'check_violation';
    end if;
    if old.status in ('reviewed', 'approved')
       and (to_jsonb(new) - array['status', 'reviewed_at', 'reviewed_by', 'approved_at', 'approved_by', 'paid_at',
                                  'paid_by', 'paid_on'])
           is distinct from
           (to_jsonb(old) - array['status', 'reviewed_at', 'reviewed_by', 'approved_at', 'approved_by', 'paid_at',
                                  'paid_by', 'paid_on']) then
      raise exception 'Fuera del borrador no cambian los montos de las utilidades.' using errcode = 'check_violation';
    end if;
    return new;
  elsif tg_table_name = 'employee_termination_lines' then
    if tg_op = 'UPDATE' and new.termination_id is distinct from old.termination_id then
      raise exception 'Una línea no se muda de salida.' using errcode = 'check_violation';
    end if;
    select status into v_status from public.employee_terminations
     where id = case when tg_op = 'DELETE' then old.termination_id else new.termination_id end;
  else
    if tg_op = 'UPDATE' and (new.run_id is distinct from old.run_id or new.employee_id is distinct from old.employee_id) then
      raise exception 'Una línea no se muda de corrida ni de persona.' using errcode = 'check_violation';
    end if;
    select status into v_status from public.profit_sharing_runs
     where id = case when tg_op = 'DELETE' then old.run_id else new.run_id end;
  end if;
  if v_status is not null and v_status <> 'draft' then
    raise exception 'Ya no está en borrador.' using errcode = 'check_violation';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
revoke all on function public.g13_lock_guard() from public, anon, authenticated;

-- La conservación mensual, con RRHH (v5).
create or replace function public.run_scheduled_retention(
  p_source        text default 'cron',
  p_contact_days  int  default null,
  p_billing_years int  default null
)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  v_uid        uuid := auth.uid();
  v_run_id     bigint;
  v_ids        uuid[];
  v_billing    int := 0;
  v_receipts   int := 0;
  v_cancelled  int := 0;
  v_other_days int;
  v_id         uuid;
  v_hr         jsonb;
begin
  if p_source not in ('cron', 'manual') then
    p_source := 'manual';
  end if;
  -- Sin argumentos, los plazos son los de Configuración → Datos (H07).
  p_contact_days  := coalesce(p_contact_days,
    (select public.try_int(value #>> '{}') from public.app_settings where key = 'contact_retention_days'), 90);
  p_billing_years := coalesce(p_billing_years,
    (select public.try_int(value #>> '{}') from public.app_settings where key = 'billing_retention_years'), 7);
  if p_contact_days < 30 or p_billing_years < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El plazo mínimo es de 30 días para contacto y 1 año para facturación.');
  end if;

  insert into public.retention_runs (source, contact_days, billing_years)
  values (p_source, p_contact_days, p_billing_years)
  returning id into v_run_id;

  begin
    -- 0) Pedidos abandonados: nadie los cerró. Se cancelan (el trigger devuelve
    --    el stock y deja el evento) y así entran en la retención de abajo.
    --    Las reservas cuentan desde su fecha, no desde que se pidieron.
    --    4.2: los nuevos sin pagar los cancela cancel_expired_unpaid (la misma
    --    regla que la tarea de cada 15 minutos, con su motivo); aquí quedan
    --    los que se quedaron en la cocina.
    v_cancelled := public.cancel_expired_unpaid();
    v_other_days := coalesce((select public.try_int(value #>> '{}') from public.app_settings where key = 'abandoned_other_days'), 7);
    for v_id in
      select id from public.orders
       where anonymized_at is null
         and status in ('preparando', 'motorizado', 'retirada')
         -- Revisión de P4: solo los que no se cobraron. Uno cobrado y olvidado
         -- en la cocina se cerraba como cancelado y cobrado, sin devolución, y
         -- desde P4 ya no había cómo arreglarlo: lo resuelve una persona.
         and payment_status = 'pendiente'
         and greatest(created_at, coalesce(reservation_at, created_at)) < now() - make_interval(days => greatest(v_other_days, 1))
    loop
      begin
        update public.orders set status = 'cancelada' where id = v_id;
        v_cancelled := v_cancelled + 1;
      exception when others then
        raise warning 'run_scheduled_retention no pudo cancelar %: % / %', v_id, sqlstate, sqlerrm;
        insert into public.automation_notices (jobname, ref_id, message)
        values ('retention-monthly', v_id, left(format('No se pudo cancelar el pedido %s: %s', upper(left(v_id::text, 8)), sqlerrm), 300));
      end;
    end loop;

    -- a) Pedidos cerrados con datos de contacto vencidos.
    select coalesce(array_agg(id), '{}'::uuid[]) into v_ids
      from public.orders
     where anonymized_at is null
       and status in ('entregado', 'cancelada')
       and created_at < now() - make_interval(days => p_contact_days);

    -- b) Sus comprobantes, a la cola de borrado del bucket.
    insert into public.receipt_cleanup_queue (path, reason)
    select public.receipt_path(payment_receipt_url), 'retention'
      from public.orders
     where id = any(v_ids)
       and public.receipt_path(payment_receipt_url) is not null
    on conflict (path) do nothing;
    get diagnostics v_receipts = row_count;

    -- c) Contacto operativo.
    update public.orders
       set customer_phone = null, address = null, delivery_reference = null,
           notes = null, allergy_notes = null, health_consent_at = null,
           payment_receipt_url = null,
           customer_name = case when billing_type = 'factura' then customer_name else 'Cliente' end,
           billing_name  = case when billing_type = 'factura' then billing_name end,
           billing_email = case when billing_type = 'factura' then billing_email end,
           anonymized_at = now()
     where id = any(v_ids);

    update public.order_items set notes = null
     where order_id = any(v_ids) and notes is not null;

    insert into public.order_events (order_id, event, actor, note)
    select unnest(v_ids), 'anonimizado', v_uid,
           format('Conservación (%s): datos de contacto retirados a los %s días', p_source, p_contact_days);

    -- d) Facturación, pasados los años de obligación tributaria.
    update public.orders
       set customer_name = 'Cliente', billing_name = null, billing_id = null,
           billing_email = null, billing_address = null
     where billing_type = 'factura'
       and created_at < now() - make_interval(years => p_billing_years)
       and (customer_name <> 'Cliente' or billing_name is not null or billing_id is not null
            or billing_email is not null or billing_address is not null);
    get diagnostics v_billing = row_count;

    -- e) 8.2: lo vencido de RRHH (R6: se anonimiza, no se borra). Si falla
    --    (un parámetro legal que falta), avisa y lo de arriba sigue.
    begin
      v_hr := public.hr_anonymize_expired();
    exception when others then
      raise warning 'hr_anonymize_expired falló: % / %', sqlstate, sqlerrm;
      insert into public.automation_notices (jobname, message)
      values ('retention-monthly', left('La conservación de RRHH falló: ' || sqlerrm, 300));
      v_hr := jsonb_build_object('error', left(sqlerrm, 300));
    end;
  exception when others then
    raise warning 'run_scheduled_retention falló: % / %', sqlstate, sqlerrm;
    insert into public.automation_notices (jobname, message)
    values ('retention-monthly', left('La conservación falló: ' || sqlerrm, 300));
    update public.retention_runs
       set finished_at = now(), ok = false, error = left(sqlstate || ' ' || sqlerrm, 500)
     where id = v_run_id;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No se pudo ejecutar la política de conservación.', 'run_id', v_run_id);
  end;

  update public.retention_runs
     set finished_at = now(), ok = true,
         abandoned_cancelled = v_cancelled,
         contact_anonymized = coalesce(array_length(v_ids, 1), 0),
         billing_anonymized = v_billing,
         receipts_queued = v_receipts,
         hr_anonymized = v_hr
   where id = v_run_id;

  return jsonb_build_object('ok', true,
    'run_id', v_run_id,
    'abandoned_cancelled', v_cancelled,
    'contact_anonymized', coalesce(array_length(v_ids, 1), 0),
    'billing_anonymized', v_billing, 'receipts_queued', v_receipts, 'hr_anonymized', v_hr);
end;
$fn$;
revoke all on function public.run_scheduled_retention(text, int, int) from public, anon, authenticated;
comment on function public.run_scheduled_retention(text, int, int) is
  'Política de conservación sin sesión (H08): la llama el job retention-monthly de pg_cron y, con admin, anonymize_old_orders. Deja una fila en retention_runs. Desde 8.2 también anonimiza lo vencido de RRHH (hr_anonymize_expired) en su propio bloque.';
