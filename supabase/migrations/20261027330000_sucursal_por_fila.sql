-- =====================================================================
-- F-158 (B9.3, auditoría final parte 6): un permiso de una sucursal no
-- abre las otras.
--
-- Varias lecturas preguntaban has_permission(clave) sin sucursal («¿lo
-- tiene en alguna?») y luego daban las filas de todas: con finance.view o
-- staff.manage solo en una sucursal se veían los turnos de caja (la tabla y
-- el resumen), las alertas y anulaciones, las asignaciones de roles y las
-- cuentas del personal de las demás. Hoy hay una sola sucursal (el módulo
-- está apagado): la falla era latente.
--
-- - cash_sessions_select: el propio turno o finance.view en su sucursal.
-- - cash_alerts_select: las alertas son de una persona en todo el negocio:
--   finance.view en todo el negocio.
-- - cash_sessions_overview v3: cada turno con finance.view en su sucursal
--   (o, abierto, cash.supervise en ella); las cifras, con finance.view ahí.
-- - cash_voids_report v2: cada anulación con finance.view en su sucursal;
--   las personas y las alertas, con finance.view en todo el negocio.
-- - staff_access_overview v2: las asignaciones del alcance que se cubre.
-- - staff_members_select: con staff.manage, las cuentas que se cubren
--   (staff_member_in_scope, nueva, la llama la policy).
--
-- CREATE OR REPLACE conserva los permisos (se repiten tal cual).
-- Idempotente y no destructiva.
-- =====================================================================

drop policy if exists cash_sessions_select on public.cash_sessions;
create policy cash_sessions_select on public.cash_sessions for select to authenticated
  using (tenant_id = public.current_tenant_id()
         and (opened_by = (select auth.uid()) or public.has_permission('finance.view', branch_id)));

drop policy if exists cash_alerts_select on public.cash_alerts;
create policy cash_alerts_select on public.cash_alerts for select to authenticated
  using (tenant_id = public.current_tenant_id() and (select public.has_tenant_permission('finance.view')));

-- Una cuenta del personal está en el alcance de quien la administra: la
-- cubre (sus sucursales, D31) o, si no se activó, tiene staff.manage donde
-- se le asignó. La llama la policy de staff_members.
create or replace function public.staff_member_in_scope(p_user uuid, p_pending jsonb)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select case
    when p_user is not null then public.covers_staff_member(p_user, array['staff.manage'], false)
    else public.holds_permissions_in_scope(array['staff.manage'],
           public.try_uuid(p_pending->>'branch_id'), public.try_uuid(p_pending->>'org_unit_id'))
  end;
$$;

revoke all on function public.staff_member_in_scope(uuid, jsonb) from public, anon;
grant execute on function public.staff_member_in_scope(uuid, jsonb) to authenticated;

drop policy if exists staff_members_select on public.staff_members;
create policy staff_members_select on public.staff_members for select to authenticated
  using (
    tenant_id = public.current_tenant_id()
    and (user_id = (select auth.uid())
         or ((select public.has_confidentiality())
             and (((select public.has_permission('staff.manage'))
                   and public.staff_member_in_scope(user_id, pending_assignment))
                  or (select public.has_tenant_permission('hr.view'))
                  -- F-156: quien solo restablece contraseñas ve a quienes atiende.
                  or ((select public.has_permission('staff.reset_password'))
                      and public.staff_can_reset(user_id)))))
  );

create or replace function public.cash_sessions_overview()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_finance boolean := public.has_permission('finance.view');
begin
  if not v_finance and not public.has_permission('cash.supervise') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para ver los turnos de caja.');
  end if;
  return jsonb_build_object('ok', true, 'sessions', coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', s.id, 'status', s.status, 'register_name', r.name, 'branch_name', b.name,
             'opened_by', pr.email, 'opened_at', s.opened_at, 'closed_at', s.closed_at,
             'opening_float', s.opening_float,
             'float_gap', case when f.finance then s.float_gap end,
             'expected_cash', case when f.finance then s.expected_cash end,
             'counted_cash', case when f.finance then s.counted_cash end,
             'difference', case when f.finance then s.difference end,
             'forced', s.forced, 'needs_review', s.needs_review, 'reviewed_at', s.reviewed_at,
             'review_note', case when f.finance then s.review_note end,
             'mine', s.opened_by = auth.uid())
           order by s.opened_at desc)
      from public.cash_sessions s
      join public.cash_registers r on r.id = s.cash_register_id
      join public.branches b on b.id = s.branch_id
      left join public.profiles pr on pr.id = s.opened_by
      -- F-158: finance.view en la sucursal de cada turno, no en alguna.
      cross join lateral (select public.has_permission('finance.view', s.branch_id) as finance) f
     where s.tenant_id = public.current_tenant_id()
       and s.opened_at > now() - interval '60 days'
       and (f.finance or (s.status = 'open' and public.has_permission('cash.supervise', s.branch_id)))), '[]'::jsonb));
end $$;

revoke all on function public.cash_sessions_overview() from public, anon;
grant execute on function public.cash_sessions_overview() to authenticated;

create or replace function public.cash_voids_report(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_days  int := coalesce(public.try_int(p->>'days'), 30);
  v_since timestamptz;
  -- F-158: las personas y las alertas son de todo el negocio.
  v_all   boolean := public.has_tenant_permission('finance.view');
begin
  if not public.has_permission('finance.view') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para ver las anulaciones de caja.');
  end if;
  if v_days not between 1 and 180 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El periodo va de 1 a 180 días.');
  end if;
  v_since := now() - make_interval(days => v_days);
  return jsonb_build_object(
    'ok', true,
    'days', v_days,
    'alert_count', coalesce(public.try_int((select value #>> '{}' from public.app_settings where key = 'cash_alert_count')), 3),
    'alert_days', coalesce(public.try_int((select value #>> '{}' from public.app_settings where key = 'cash_alert_days')), 7),
    'events', coalesce((
      select jsonb_agg(jsonb_build_object(
               'at', v.at, 'kind', v.kind, 'order_code', left(v.order_id::text, 6), 'total', v.total,
               'person', coalesce(nullif(pr.full_name, ''), pr.email, '—'),
               'branch', b.name, 'register', r.name, 'note', v.note)
             order by v.at desc)
        from (select * from public.cash_voids(v_since) order by at desc limit 300) v
        left join public.profiles pr on pr.id = v.person
        left join public.branches b on b.id = v.branch_id
        left join public.cash_sessions s on s.id = v.cash_session_id
        left join public.cash_registers r on r.id = s.cash_register_id
       where (v.branch_id is null and v_all)
          or (b.tenant_id = public.current_tenant_id() and public.has_permission('finance.view', v.branch_id))), '[]'::jsonb),
    'people', coalesce((
      select jsonb_agg(jsonb_build_object(
               'person', coalesce(nullif(pr.full_name, ''), pr.email, '—'),
               'events', x.events, 'amount', x.amount, 'owner', pr.role = 'admin')
             order by x.events desc)
        from (select person, count(*) as events, sum(total) as amount
                from public.cash_voids(v_since) group by person) x
        left join public.profiles pr on pr.id = x.person
       where v_all), '[]'::jsonb),
    'alerts', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', a.id, 'kind', a.kind, 'person', coalesce(nullif(pr.full_name, ''), pr.email, '—'),
               'events', a.events, 'amount', a.amount, 'window_days', a.window_days,
               'threshold', a.threshold, 'first_at', a.first_at, 'last_at', a.last_at,
               'reviewed_at', a.reviewed_at, 'review_note', a.review_note,
               'own', a.person_id = auth.uid())
             order by a.reviewed_at nulls first, a.last_at desc)
        from public.cash_alerts a left join public.profiles pr on pr.id = a.person_id
       where a.tenant_id = public.current_tenant_id() and v_all
         and (a.reviewed_at is null or a.reviewed_at >= now() - interval '90 days')), '[]'::jsonb));
end $$;

revoke all on function public.cash_voids_report(jsonb) from public, anon;
grant execute on function public.cash_voids_report(jsonb) to authenticated;

create or replace function public.staff_access_overview()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if not public.has_permission('staff.manage') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para ver los roles del personal.');
  end if;
  return jsonb_build_object(
    'ok', true,
    'assignments', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', sr.id, 'user_id', sr.user_id, 'email', pr.email, 'full_name', pr.full_name,
               'role_id', sr.role_id, 'branch_id', sr.branch_id, 'org_unit_id', sr.org_unit_id,
               'starts_on', sr.starts_on, 'ends_on', sr.ends_on)
             order by pr.email, sr.created_at)
        from public.staff_roles sr
        left join public.profiles pr on pr.id = sr.user_id
       where sr.tenant_id = public.current_tenant_id()
         -- F-158: las asignaciones del alcance que se cubre.
         and public.holds_permissions_in_scope(array['staff.manage'], sr.branch_id, sr.org_unit_id)), '[]'::jsonb),
    'branches', coalesce((
      select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name) order by b.is_default desc, b.name)
        from public.branches b
       where b.tenant_id = public.current_tenant_id() and b.status <> 'closed'), '[]'::jsonb),
    'org_units', coalesce((
      select jsonb_agg(jsonb_build_object('id', u.id, 'name', u.name) order by u.path)
        from public.org_units u
       where u.tenant_id = public.current_tenant_id()), '[]'::jsonb));
end $$;

revoke all on function public.staff_access_overview() from public, anon;
grant execute on function public.staff_access_overview() to authenticated;
