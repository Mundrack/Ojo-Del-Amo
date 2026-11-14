-- =====================================================================
-- F-179 · A los 5 años de la salida también se retira la cuenta del panel
--
-- hr_anonymize_expired anonimizaba la ficha (employees), pero el nombre, la
-- cédula, el correo y el teléfono seguían en staff_members, profiles y
-- auth.users (B9.3, parte 4), aunque la tabla de conservación de docs/02
-- promete la cuenta del panel. v2, de las fichas que anonimiza:
-- - staff_members de la persona (salida, «terminated») queda «Persona
--   anonimizada», sin cédula, teléfono ni asignación pendiente, y con un
--   correo que no es de nadie;
-- - su cuenta de Auth se borra (como delete_my_account): con ella su
--   perfil, sus roles, sus permisos temporales y sus sesiones; lo que la
--   nombra (pedidos que registró, por ejemplo) queda sin la persona. No se
--   borra la del dueño ni una cuenta del panel activa otra vez.
-- Devuelve además accounts (cuántas cuentas se retiraron).
--
-- Idempotente y no destructiva para lo vigente.
-- =====================================================================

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
  c_person   constant text := 'Persona anonimizada';
  v_ids      uuid[];
  v_emps     uuid[];
  v_users    uuid[];
  v_accounts int := 0;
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
  -- F-179: las cuentas del panel de esas fichas, antes de soltarlas.
  select coalesce(array_agg(e.user_id) filter (where e.user_id is not null), '{}'::uuid[]) into v_users
    from public.employees e
   where e.id = any(v_emps);
  update public.employees
     set first_names = 'Persona', last_names = 'anonimizada', id_type = 'pasaporte',
         id_number = 'ANON-' || upper(left(replace(id::text, '-', ''), 12)),
         birth_date = make_date(extract(year from birth_date)::int, 1, 1),
         origin = null, marital_status = null, address = null, email = null, phone = null, gender = null,
         user_id = null, anonymized_at = now(), updated_at = now()
   where id = any(v_emps);
  -- F-179: staff_members de quien salió, y su cuenta de Auth (con ella su
  -- perfil, sus roles y sus sesiones). Ni la del dueño ni una activa otra vez.
  update public.staff_members m
     set full_name = c_person, cedula = null, phone = null, pending_assignment = null,
         email = 'anonimizado-' || left(replace(m.id::text, '-', ''), 12) || '@anonimizado.invalid',
         updated_at = now()
   where m.user_id = any(v_users) and m.status = 'terminated';
  delete from auth.users u
   where u.id = any(v_users)
     and exists (select 1 from public.staff_members m where m.user_id = u.id and m.status = 'terminated')
     and not exists (select 1 from public.profiles p where p.id = u.id and p.role = 'admin');
  get diagnostics v_accounts = row_count;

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
    'employees', coalesce(array_length(v_emps, 1), 0), 'accounts', v_accounts,
    'slips', v_slips, 'terminations', v_terms, 'profit_lines', v_profit);
end $$;

revoke all on function public.hr_anonymize_expired() from public, anon, authenticated;
comment on function public.hr_anonymize_expired() is
  '8.2 (R6): anonimiza lo vencido de RRHH sin borrarlo: salud (health_record_retention_years tras la salida), la ficha (retention_until), y la copia de los datos de la persona en roles, salidas y utilidades (payroll_record_retention_years). Respeta legal_hold. Solo la llama run_scheduled_retention. F-179: con la ficha, también staff_members de quien salió y su cuenta de Auth (salvo la del dueño o una cuenta del panel activa otra vez).';
