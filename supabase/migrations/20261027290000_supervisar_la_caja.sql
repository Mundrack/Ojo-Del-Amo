-- =====================================================================
-- F-154 (B9.3, auditoría final parte 6): supervisar la caja es otro permiso.
--
-- «Dar permisos temporales de caja» (cash.grant_temporary, que tiene el rol
-- RRHH para cubrir turnos, docs/25 §6.2) también autorizaba las salidas
-- grandes (decide_cash_movement), cerraba el turno de otra persona
-- (close_cash_session) y veía los turnos abiertos y lo que espera
-- autorización: RRHH controlaba dinero que no es de su área.
--
-- Permiso nuevo cash.supervise («supervisar la caja»): autorizar o rechazar
-- los movimientos grandes, cerrar el turno de otra persona y ver los turnos
-- abiertos de su sucursal. cash.grant_temporary queda solo para dar y quitar
-- permisos temporales. Ningún rol del sistema lo trae (lo tiene el dueño);
-- los roles propios que ya tenían cash.grant_temporary lo reciben también,
-- para no cambiarles lo que hacían. El dueño puede dárselo a un rol propio
-- (por ejemplo, «administrador del local»).
--
-- CREATE OR REPLACE conserva los permisos de cada función (se repiten tal
-- cual). Idempotente y no destructiva.
-- =====================================================================

insert into public.permissions (key, area, sort_order) values ('cash.supervise', 'cash', 7)
on conflict (key) do update set area = excluded.area, sort_order = excluded.sort_order;

-- Los roles propios que ya supervisaban (con cash.grant_temporary) siguen
-- haciéndolo; el rol RRHH del sistema, no.
insert into public.role_permissions (role_id, permission_key)
select rp.role_id, 'cash.supervise'
  from public.role_permissions rp
  join public.roles r on r.id = rp.role_id
 where rp.permission_key = 'cash.grant_temporary' and r.system_key is null
on conflict do nothing;

create or replace function public.decide_cash_movement(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id      uuid := public.try_uuid(p->>'id');
  v_approve boolean := (p->>'approve') = 'true';
  v_move    public.cash_movements%rowtype;
  v_branch  uuid;
begin
  select m.* into v_move from public.cash_movements m where m.id = v_id
     and m.tenant_id = public.current_tenant_id();
  if not found or not v_move.needs_approval or v_move.approved_at is not null or v_move.rejected_at is not null then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Ese movimiento no espera autorización.');
  end if;
  select branch_id into v_branch from public.cash_sessions where id = v_move.session_id and status = 'open';
  if v_branch is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese turno ya se cerró.');
  end if;
  -- F-154: lo autoriza quien supervisa la caja, no quien da permisos temporales.
  if v_move.created_by = auth.uid() or not public.has_permission('cash.supervise', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Lo autoriza otra persona con permiso sobre la caja de esa sucursal.');
  end if;
  update public.cash_movements
     set approved_by = case when v_approve then auth.uid() end,
         approved_at = case when v_approve then now() end,
         rejected_at = case when v_approve then null else now() end
   where id = v_id;
  perform public.log_audit('cash.movement_decided', 'cash_movement', v_id::text,
    jsonb_build_object('approved', v_approve));
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.decide_cash_movement(jsonb) from public, anon;
grant execute on function public.decide_cash_movement(jsonb) to authenticated;

create or replace function public.close_cash_session(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id      uuid := public.try_uuid(p->>'session_id');
  v_counted numeric := public.try_numeric(p->>'counted');
  v_note    text := btrim(coalesce(p->>'note', ''));
  v_branch  uuid;
  v_owner   uuid;
begin
  select branch_id, opened_by into v_branch, v_owner from public.cash_sessions
   where id = v_id and status = 'open' and tenant_id = public.current_tenant_id();
  if v_branch is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese turno no está abierto.');
  end if;
  -- F-154: el cierre forzado es de quien supervisa la caja.
  if v_owner = auth.uid() or not public.has_permission('cash.supervise', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'El cierre forzado lo hace otra persona con permiso sobre la caja de esa sucursal.');
  end if;
  if v_counted is null or v_counted < 0 or v_counted > 1000000 or char_length(v_note) not between 3 and 500 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe el efectivo contado y el motivo del cierre.');
  end if;
  update public.cash_sessions set review_note = v_note where id = v_id;
  return public.cash_close(v_id, v_counted, true);
end $$;

revoke all on function public.close_cash_session(jsonb) from public, anon;
grant execute on function public.close_cash_session(jsonb) to authenticated;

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
             'float_gap', case when v_finance then s.float_gap end,
             'expected_cash', case when v_finance then s.expected_cash end,
             'counted_cash', case when v_finance then s.counted_cash end,
             'difference', case when v_finance then s.difference end,
             'forced', s.forced, 'needs_review', s.needs_review, 'reviewed_at', s.reviewed_at,
             'review_note', case when v_finance then s.review_note end,
             'mine', s.opened_by = auth.uid())
           order by s.opened_at desc)
      from public.cash_sessions s
      join public.cash_registers r on r.id = s.cash_register_id
      join public.branches b on b.id = s.branch_id
      left join public.profiles pr on pr.id = s.opened_by
     where s.tenant_id = public.current_tenant_id()
       and s.opened_at > now() - interval '60 days'
       and (v_finance or (s.status = 'open' and public.has_permission('cash.supervise', s.branch_id)))), '[]'::jsonb));
end $$;

revoke all on function public.cash_sessions_overview() from public, anon;
grant execute on function public.cash_sessions_overview() to authenticated;

create or replace function public.my_cash_context()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_uid     uuid := auth.uid();
  v_session public.cash_sessions%rowtype;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  select * into v_session from public.cash_sessions where opened_by = v_uid and status = 'open';
  return jsonb_build_object(
    'ok', true,
    'module_on', public.is_module_enabled('module_caja'),
    'default_float', public.cash_setting('cash_default_float', 50),
    'approval_threshold', public.cash_setting('cash_approval_threshold', 50),
    'difference_threshold', case when public.is_admin() or public.has_permission('finance.view')
                                 then public.cash_setting('cash_difference_threshold', 5) end,
    'registers', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', r.id, 'name', r.name, 'branch_id', b.id, 'branch_name', b.name,
               'busy', exists (select 1 from public.cash_sessions s where s.cash_register_id = r.id and s.status = 'open'))
             order by b.is_default desc, b.name, r.name)
        from public.cash_registers r join public.branches b on b.id = r.branch_id
       where b.tenant_id = public.current_tenant_id() and r.kind = 'pos' and r.active and b.status = 'active'
         and public.has_permission('cash.operate', b.id)), '[]'::jsonb),
    'session', case when v_session.id is null then null else jsonb_build_object(
      'id', v_session.id,
      'register_name', (select name from public.cash_registers where id = v_session.cash_register_id),
      'branch_name', (select name from public.branches where id = v_session.branch_id),
      'opened_at', v_session.opened_at,
      'opening_float', v_session.opening_float,
      'cash_orders', (select count(*) from public.orders where cash_session_id = v_session.id and payment_status = 'pagada'),
      'attempts', (select count(*) from public.cash_counts where session_id = v_session.id),
      'open_tabs', public.cash_open_tabs(v_session.id),
      'movements', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', m.id, 'kind', m.kind, 'amount', m.amount, 'reason', m.reason, 'created_at', m.created_at,
                 'state', case when m.rejected_at is not null then 'rejected'
                               when m.needs_approval and m.approved_at is null then 'pending'
                               else 'ok' end)
               order by m.created_at)
          from public.cash_movements m where m.session_id = v_session.id), '[]'::jsonb)) end,
    'approvals', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', m.id, 'kind', m.kind, 'amount', m.amount, 'reason', m.reason, 'created_at', m.created_at,
               'by', pr.email, 'register_name', r.name)
             order by m.created_at)
        from public.cash_movements m
        join public.cash_sessions s on s.id = m.session_id and s.status = 'open'
        join public.cash_registers r on r.id = s.cash_register_id
        left join public.profiles pr on pr.id = m.created_by
       where m.tenant_id = public.current_tenant_id() and m.needs_approval
         and m.approved_at is null and m.rejected_at is null and m.created_by <> v_uid
         and public.has_permission('cash.supervise', s.branch_id)), '[]'::jsonb));
end $$;

revoke all on function public.my_cash_context() from public, anon;
grant execute on function public.my_cash_context() to authenticated;
