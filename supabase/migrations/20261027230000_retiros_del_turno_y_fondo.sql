-- =====================================================================
-- F-137 (B9.3 parte 2; respuesta del dueño del 25-oct): las salidas y los
-- retiros de caja se suman por turno, y el fondo se compara con el conteo
-- anterior de la misma caja.
--
-- Hasta aquí cada movimiento pedía autorización solo si él solo pasaba el
-- umbral (cash_approval_threshold, 50 de fábrica): tres retiros de 20 no
-- pedían nada. El dueño eligió «sumar los del turno»: una salida o un retiro
-- que, con las salidas y retiros del turno (sin los rechazados), pasa el
-- umbral pide autorización de otra persona, igual que uno grande. Las
-- entradas siguen por movimiento, y las devoluciones nacen de un pedido en
-- dos pasos (no cuentan).
--
-- Además, el fondo con que se abre un turno debería ser lo que se contó al
-- cerrar el turno anterior de la misma caja. Si no coincide, queda la
-- diferencia en cash_sessions.float_gap y el turno, al cerrarse, queda «Por
-- revisar» (como una diferencia grande o un cierre forzado). No bloquea abrir.
--
-- Idempotente y no destructiva.
-- =====================================================================

alter table public.cash_sessions add column if not exists float_gap numeric(10,2);
comment on column public.cash_sessions.float_gap is
  'F-137: fondo inicial menos lo contado al cerrar el turno anterior de la misma caja (null si no hubo turno anterior). Distinto de 0, el turno queda por revisar al cerrarse.';

-- ---------------------------------------------------------------------
-- Abrir el turno: anota la diferencia del fondo con el conteo anterior.
-- ---------------------------------------------------------------------
create or replace function public.open_cash_session(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_register uuid := public.try_uuid(p->>'register_id');
  v_float    numeric := public.try_numeric(p->>'opening_float');
  v_branch   uuid;
  v_prev     numeric;
  v_gap      numeric;
  v_id       uuid;
begin
  if not public.is_module_enabled('module_caja') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'Los turnos de caja están apagados (Configuración → Módulos).');
  end if;
  select r.branch_id into v_branch
    from public.cash_registers r join public.branches b on b.id = r.branch_id
   where r.id = v_register and r.kind = 'pos' and r.active and b.status = 'active'
     and b.tenant_id = public.current_tenant_id();
  if v_branch is null or v_float is null or v_float < 0 or v_float > 100000 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige una caja activa y escribe el fondo inicial.');
  end if;
  if not public.has_permission('cash.operate', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso de caja en esa sucursal.');
  end if;
  if exists (select 1 from public.cash_sessions where cash_register_id = v_register and status = 'open') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa caja ya tiene un turno abierto.');
  end if;
  if exists (select 1 from public.cash_sessions where opened_by = auth.uid() and status = 'open') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ya tienes un turno abierto: ciérralo antes de abrir otro.');
  end if;
  -- F-137: lo que quedó en esta caja al cerrar su último turno.
  select s.counted_cash into v_prev
    from public.cash_sessions s
   where s.cash_register_id = v_register and s.status = 'closed'
   order by s.closed_at desc, s.id desc
   limit 1;
  v_gap := case when v_prev is null then null else round(v_float, 2) - v_prev end;
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opening_float, float_gap)
  values (v_register, v_branch, auth.uid(), round(v_float, 2), v_gap)
  returning id into v_id;
  perform public.log_audit('cash.session_opened', 'cash_session', v_id::text,
    jsonb_build_object('float', round(v_float, 2), 'float_gap', v_gap));
  return jsonb_build_object('ok', true, 'id', v_id, 'float_gap', v_gap);
exception when unique_violation then
  return jsonb_build_object('ok', false, 'error', 'invalid_state',
    'message', 'Esa caja ya tiene un turno abierto.');
end $$;

revoke all on function public.open_cash_session(jsonb) from public, anon;
grant execute on function public.open_cash_session(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- Movimientos: las salidas y los retiros se suman por turno.
-- ---------------------------------------------------------------------
create or replace function public.register_cash_movement(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_kind      text := p->>'kind';
  v_amount    numeric := public.try_numeric(p->>'amount');
  v_reason    text := btrim(coalesce(p->>'reason', ''));
  v_session   public.cash_sessions%rowtype;
  v_threshold numeric := public.cash_setting('cash_approval_threshold', 50);
  v_out       numeric;
  v_needs     boolean;
  v_summed    boolean := false;
  v_id        uuid;
begin
  -- El turno se bloquea: dos movimientos a la vez suman en orden.
  select * into v_session from public.cash_sessions
   where opened_by = auth.uid() and status = 'open' for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'No tienes un turno abierto.');
  end if;
  if not public.has_permission('cash.operate', v_session.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Ya no tienes permiso de caja en esta sucursal.');
  end if;
  -- P4b (R3): una devolución solo nace de un pedido, en dos pasos.
  if v_kind = 'refund' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Una devolución sale de un pedido: «Cancelar» en el pedido, en dos pasos (la caja pide y un gerente autoriza).');
  end if;
  if v_kind not in ('in', 'out', 'withdrawal') or v_amount is null
     or v_amount <= 0 or v_amount > 100000 or char_length(v_reason) not between 3 and 200 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el tipo, escribe un monto mayor que cero y el motivo.');
  end if;
  v_needs := round(v_amount, 2) > v_threshold;
  -- F-137: las salidas y los retiros del turno se suman (sin los rechazados).
  if not v_needs and v_kind in ('out', 'withdrawal') then
    select coalesce(sum(m.amount), 0) into v_out
      from public.cash_movements m
     where m.session_id = v_session.id and m.kind in ('out', 'withdrawal') and m.rejected_at is null;
    v_summed := v_out + round(v_amount, 2) > v_threshold;
    v_needs := v_summed;
  end if;
  insert into public.cash_movements (session_id, kind, amount, reason, created_by, needs_approval)
  values (v_session.id, v_kind, round(v_amount, 2), v_reason, auth.uid(), v_needs)
  returning id into v_id;
  perform public.log_audit('cash.movement_registered', 'cash_movement', v_id::text,
    jsonb_build_object('kind', v_kind, 'amount', round(v_amount, 2), 'needs_approval', v_needs,
                       'summed', v_summed));
  return jsonb_build_object('ok', true, 'id', v_id, 'needs_approval', v_needs, 'summed', v_summed);
end $$;

revoke all on function public.register_cash_movement(jsonb) from public, anon;
grant execute on function public.register_cash_movement(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- Cerrar: un fondo distinto del conteo anterior también deja por revisar.
-- ---------------------------------------------------------------------
create or replace function public.cash_close(p_session uuid, p_counted numeric, p_forced boolean)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_status   text;
  v_gap      numeric;
  v_expected numeric;
  v_diff     numeric;
  v_review   boolean;
begin
  -- Una devolución que se autoriza a la vez bloquea el mismo turno: el
  -- cierre espera y la cuenta (o la devolución ve el turno cerrado).
  select s.status, s.float_gap into v_status, v_gap from public.cash_sessions s where s.id = p_session for update;
  if v_status is distinct from 'open' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese turno ya está cerrado.');
  end if;
  v_expected := round(public.cash_expected(p_session), 2);
  v_diff := round(p_counted - v_expected, 2);
  v_review := p_forced or abs(v_diff) > public.cash_setting('cash_difference_threshold', 5)
              or coalesce(v_gap, 0) <> 0;
  update public.cash_sessions
     set status = 'closed', expected_cash = v_expected, counted_cash = round(p_counted, 2),
         difference = v_diff, closed_by = auth.uid(), closed_at = now(), forced = p_forced,
         needs_review = v_review
   where id = p_session;
  perform public.log_audit(case when p_forced then 'cash.session_forced' else 'cash.session_closed' end,
    'cash_session', p_session::text, jsonb_build_object('difference', v_diff, 'needs_review', v_review,
                                                        'float_gap', v_gap));
  return jsonb_build_object('ok', true, 'closed', true, 'difference', v_diff, 'needs_review', v_review);
end $$;

revoke all on function public.cash_close(uuid, numeric, boolean) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- La lista de turnos trae la diferencia del fondo (solo a quien ve finanzas).
-- ---------------------------------------------------------------------
create or replace function public.cash_sessions_overview()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_finance boolean := public.has_permission('finance.view');
begin
  if not v_finance and not public.has_permission('cash.grant_temporary') then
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
       and (v_finance or (s.status = 'open' and public.has_permission('cash.grant_temporary', s.branch_id)))), '[]'::jsonb));
end $$;

revoke all on function public.cash_sessions_overview() from public, anon;
grant execute on function public.cash_sessions_overview() to authenticated;
