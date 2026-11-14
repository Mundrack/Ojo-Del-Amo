-- =====================================================================
-- Quien autoriza una salida ve si deja lo esperado del turno bajo 0 (D118
-- §2; verificación del frente de caja del lote 6; 4-nov).
--
-- El problema: register_cash_movement v4 (20261104135000) pide
-- autorización para una salida o un retiro que dejaría lo esperado del
-- turno bajo 0, y D118 §2 deja la decisión a quien autoriza. Pero la lista
-- de lo pendiente (my_cash_context v3, 20261027290000, «approvals») solo
-- trae el monto, el tipo, el motivo, la caja, quién lo registró y la hora:
-- over_expected queda en audit_log y quien autoriza no ve lo esperado del
-- turno abierto. Un retiro chico que deja la caja en negativo le llegaba
-- igual que cualquier otro.
--
-- my_cash_context v4 · la v3 con un dato más en cada fila de «approvals»:
-- over_expected, true si es una salida o un retiro y, autorizado ahora,
-- dejaría cash_expected(turno) bajo 0. Se calcula al leer, no al
-- registrar: cuenta lo que entró y salió después (un cobro en efectivo, otra
-- salida autorizada). Solo lo ve quien tiene cash.supervise en esa sucursal
-- y nunca quien lo registró (como toda la lista): el conteo sigue ciego
-- para la caja, que no recibe ese dato ni lo esperado. Lo demás, igual.
--
-- Idempotente (create or replace) y no destructiva: no cambia datos ni
-- privilegios. Se revierte con una migración nueva que vuelva a la v3.
-- Pruebas: scripts/sql/verificar-caja-retiros.sql §4 y
-- tests/unit/quien-autoriza-ve-la-caja.test.ts.
-- =====================================================================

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
               'by', pr.email, 'register_name', r.name,
               -- D118 §2: autorizada ahora, ¿deja lo esperado del turno bajo 0?
               'over_expected', m.kind in ('out', 'withdrawal')
                                and coalesce(public.cash_expected(s.id), 0) - m.amount < 0)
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

comment on function public.my_cash_context() is
  'Mi turno de caja (G05): el turno abierto de quien llama sin lo esperado (conteo ciego), las cajas que puede abrir y, para quien tiene cash.supervise en la sucursal (F-154), lo que espera autorización de otras personas. Desde D118 §2 (lote 6, 4-nov), cada fila pendiente trae over_expected: si es una salida o un retiro que, autorizado ahora, dejaría lo esperado del turno bajo 0 (se calcula al leer; quien lo registró no lo ve).';
