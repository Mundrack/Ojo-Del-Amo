-- =====================================================================
-- F-156 (B9.3, auditoría final parte 6): Contabilidad ve de la ficha solo
-- los datos de nómina, como dice la tabla del dueño (docs/25 §6.2).
--
-- El rol Contabilidad traía hr.view y las policies de las fichas, las
-- cargas y los permisos se abrían con payroll.*: leía la dirección, el
-- teléfono, el correo, el estado civil, el origen y la fecha de nacimiento
-- de cada empleado, la discapacidad de sus cargas, la nota de cada permiso
-- (enfermedad, maternidad) y la cédula y el teléfono de todo el personal.
--
-- - El rol Contabilidad del sistema deja hr.view (payroll.approve ya le
--   abre la pestaña de Personal, la nómina, lo anual y las declaraciones).
-- - employees_overview v2: los datos personales (fecha de nacimiento,
--   origen, estado civil, género, dirección, correo y teléfono) solo para
--   quien ve RRHH de esa sucursal (hr.view) o lleva las fichas (hr.manage);
--   la nómina ve la identidad, el cargo, las fechas, la edad, las cargas
--   contadas y el sueldo, que es lo que el cálculo y las declaraciones usan.
-- - Por la API, las fichas (employees), las cargas y los permisos ya no se
--   abren con payroll.*: quedan la propia persona, hr.view de la sucursal
--   (fichas y permisos) y hr.manage (cargas y permisos). La app los lee por
--   funciones (definer), que no cambian.
-- - Del personal (staff_members), quien solo restablece contraseñas ve a
--   quienes puede atender (staff_can_reset) y a sí mismo; staff_can_reset
--   se abre a authenticated para que la policy la llame (solo dice si quien
--   llama puede restablecer esa cuenta).
--
-- CREATE OR REPLACE conserva los permisos (se repiten tal cual).
-- Idempotente; quitar hr.view al rol del sistema es el cambio que pide la
-- tabla del dueño (el dueño puede dárselo a un rol propio).
-- =====================================================================

delete from public.role_permissions rp
 using public.roles r
 where r.id = rp.role_id and r.system_key = 'accounting' and rp.permission_key = 'hr.view';

create or replace function public.employees_overview()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_pay  boolean := public.has_tenant_permission('payroll.review') or public.has_tenant_permission('payroll.approve')
                    or public.has_tenant_permission('hr.manage');
  v_today date := (now() at time zone 'America/Guayaquil')::date;
begin
  if not (public.has_permission('hr.view') or v_pay) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para ver al personal.');
  end if;
  if not public.is_module_enabled('module_rrhh') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El módulo de RRHH está apagado (Configuración → Módulos).');
  end if;
  if not public.has_confidentiality() then
    return jsonb_build_object('ok', false, 'error', 'confidentiality_required',
      'message', 'Primero acepta el acuerdo de confidencialidad (LOPDP art. 47.10).');
  end if;
  return jsonb_build_object('ok', true,
    'can_pay', v_pay,
    'can_manage', public.has_tenant_permission('hr.manage'),
    'can_terminate', public.has_tenant_permission('hr.manage') and public.has_tenant_permission('payroll.review'),
    'can_sensitive', public.has_tenant_permission('hr.sensitive'),
    'branches', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'labor_region', b.labor_region,
                                                               'holiday_canton', b.holiday_canton)
                  order by b.is_default desc, b.name)
                  from public.branches b where b.tenant_id = public.current_tenant_id() and b.status <> 'closed'), '[]'::jsonb),
    -- Los cantones con feriados locales cargados (G07), por región.
    'holiday_cantons', coalesce((select jsonb_agg(distinct jsonb_build_object('region', split_part(v.scope, '-', 2),
                                                                             'canton', split_part(v.scope, '-', 3)))
                  from public.legal_parameter_versions v
                 where v.key = 'local_holidays' and v.status = 'approved' and v.scope ~ '^EC-[a-z_]+-[a-z_]+$'), '[]'::jsonb),
    'positions', coalesce((select jsonb_agg(jsonb_build_object('id', j.id, 'name', j.name,
                                                              'sectoral_code', j.sectoral_code) order by j.name)
                  from public.job_positions j where j.tenant_id = public.current_tenant_id()), '[]'::jsonb),
    -- F-156: los datos personales, solo para quien ve RRHH de esa sucursal o
    -- lleva las fichas; la nómina ve lo que el cálculo y las declaraciones usan.
    'employees', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', e.id, 'first_names', e.first_names, 'last_names', e.last_names, 'id_type', e.id_type,
               'id_number', e.id_number, 'birth_date', case when f.full then e.birth_date end,
               'origin', case when f.full then e.origin end,
               'marital_status', case when f.full then e.marital_status end,
               'gender', case when f.full then e.gender end, 'branch_id', e.branch_id, 'branch', b.name,
               'labor_region', b.labor_region, 'position_id', e.position_id, 'position', j.name,
               'hired_on', e.hired_on, 'terminated_on', e.terminated_on, 'status', e.status,
               'address', case when f.full then e.address end, 'email', case when f.full then e.email end,
               'phone', case when f.full then e.phone end, 'user_id', e.user_id,
               'age', public.age_on(e.birth_date, v_today),
               'd14_start_month', public.legal_num('d14_period_start_month', v_today, 'EC-' || b.labor_region),
               'dependents_profit_share', public.employee_dependents_count(e.id, 'profit_share', v_today),
               'dependents_sri', public.employee_dependents_count(e.id, 'sri', v_today),
               'payroll', case when v_pay then (select to_jsonb(ep) - 'tenant_id' from public.employee_payroll ep
                                                  where ep.employee_id = e.id) end)
             order by e.status, e.last_names, e.first_names)
        from public.employees e
        join public.branches b on b.id = e.branch_id
        left join public.job_positions j on j.id = e.position_id
        cross join lateral (select public.has_tenant_permission('hr.manage')
                                   or public.has_permission('hr.view', e.branch_id) as full) f
       where e.tenant_id = public.current_tenant_id()
         and (public.has_permission('hr.view', e.branch_id) or v_pay)), '[]'::jsonb),
    'requests', case when public.has_tenant_permission('hr.manage') then coalesce((
      select jsonb_agg(jsonb_build_object('id', r.id, 'employee', e.first_names || ' ' || e.last_names,
               'kind', r.kind, 'detail', r.detail, 'due_on', r.due_on, 'created_at', r.created_at)
             order by r.due_on)
        from public.employee_requests r join public.employees e on e.id = r.employee_id
       where r.tenant_id = public.current_tenant_id() and r.answered_at is null), '[]'::jsonb) end);
end $$;

revoke all on function public.employees_overview() from public, anon;
grant execute on function public.employees_overview() to authenticated;

drop policy if exists employees_read on public.employees;
create policy employees_read on public.employees for select to authenticated
  using (tenant_id = public.current_tenant_id()
         and (user_id = (select auth.uid())
              or ((select public.has_confidentiality())
                  and public.has_permission('hr.view', branch_id))));

drop policy if exists employee_dependents_read on public.employee_dependents;
create policy employee_dependents_read on public.employee_dependents for select to authenticated
  using (tenant_id = public.current_tenant_id()
         and (exists (select 1 from public.employees e where e.id = employee_id and e.user_id = (select auth.uid()))
              or ((select public.has_confidentiality())
                  and (select public.has_tenant_permission('hr.manage')))));

drop policy if exists employee_leaves_read on public.employee_leaves;
create policy employee_leaves_read on public.employee_leaves for select to authenticated
  using (tenant_id = public.current_tenant_id()
         and (exists (select 1 from public.employees e where e.id = employee_id and e.user_id = (select auth.uid()))
              or ((select public.has_confidentiality())
                  and (exists (select 1 from public.employees e
                                where e.id = employee_id and public.has_permission('hr.view', e.branch_id))
                       or (select public.has_tenant_permission('hr.manage'))))));

-- La policy llama a staff_can_reset con los permisos de quien consulta.
grant execute on function public.staff_can_reset(uuid) to authenticated;

drop policy if exists staff_members_select on public.staff_members;
create policy staff_members_select on public.staff_members for select to authenticated
  using (
    tenant_id = public.current_tenant_id()
    and (user_id = (select auth.uid())
         or ((select public.has_confidentiality())
             and ((select public.has_permission('staff.manage'))
                  or (select public.has_tenant_permission('hr.view'))
                  -- F-156: quien solo restablece contraseñas ve a quienes atiende.
                  or ((select public.has_permission('staff.reset_password'))
                      and public.staff_can_reset(user_id)))))
  );
