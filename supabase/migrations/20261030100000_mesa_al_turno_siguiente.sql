-- =====================================================================
-- La mesa sin cobrar pasa al turno siguiente (D93; F-259; 3-nov).
--
-- F-259: con Caja encendida, una mesa (o cualquier pedido del panel) que la
-- cajera dejó sin cobrar al cambio de turno no la dejaba contar la caja
-- (submit_cash_count v2: «Tienes pedidos sin cobrar ni cancelar…»), y la
-- salida que daba el manual (cancelarla) no existe para una orden de «Nueva
-- orden», que nace en la cocina (F-246, F-253). F-138 lo resolvió para las
-- reservas, no para la mesa.
-- Respuesta 4 del dueño (30-oct, 08:50): «lo recomendado»: la mesa pasa al
-- turno siguiente y la cobra quien la cobre. El turno de quien cobra ya lo
-- pone la base: trg_orders_turno_de_caja (orders_cash_session) asigna el
-- cobro en efectivo a la sesión abierta de quien cobra, y cash_expected suma
-- por esa sesión.
--
-- 1) cash_open_tab_ids(p_session) · interna nueva: los pedidos del turno que
--    siguen sin cobrar (la regla de cash_open_tabs v2, con sus ids).
-- 2) cash_open_tabs v3 · cuántos son; ya no bloquea: es el aviso.
-- 3) submit_cash_count v3 · la v2 sin el bloqueo por pedidos sin cobrar; el
--    movimiento esperando autorización sigue bloqueando.
-- 4) cash_close v4 · la v3 que, al cerrar (propio o forzado), dice cuántos
--    pasan al turno siguiente y los anota en la bitácora (open_tabs y, hasta
--    20, open_tab_ids: el detalle de audit_log tiene un tope de 2000 bytes).
--
-- Idempotente (create or replace) y no destructiva: no cambia datos, tablas
-- ni permisos. Se revierte con una migración nueva con submit_cash_count v2
-- (20261013010000), cash_close v3 (20261027230000) y cash_open_tabs v2
-- (20261027170000). docs/02 («La mesa sin cobrar pasa al turno siguiente»),
-- docs/03 y docs/09 (D93).
-- Pruebas: scripts/sql/verificar-mesa-al-turno-siguiente.sql y
-- tests/unit/mesa-al-turno-siguiente-sql.test.ts.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Los pedidos sin cobrar del turno (interna)
-- ---------------------------------------------------------------------
create or replace function public.cash_open_tab_ids(p_session uuid)
returns uuid[]
language sql stable security definer
set search_path = public
as $$
  select coalesce(array_agg(o.id order by o.created_at, o.id), '{}'::uuid[])
    from public.orders o join public.cash_sessions s on s.id = p_session
   where o.created_by = s.opened_by and o.branch_id = s.branch_id
     and o.created_at >= s.opened_at
     and o.status <> 'cancelada' and o.payment_status = 'pendiente'
     -- F-138 (B9.3): las cuentas de una reserva y las reservas para otro
     -- momento se cobran el día de la reserva, no en este turno.
     and o.reservation_account_id is null
     and not (o.order_type = 'reserva' and o.reservation_at > now());
$$;

revoke all on function public.cash_open_tab_ids(uuid) from public, anon, authenticated;

comment on function public.cash_open_tab_ids(uuid) is
  'D93 (F-259): los pedidos que la persona registró en su turno y siguen sin cobrar ni cancelar (sin las cuentas de una reserva ni las reservas para otro momento, F-138), en el orden en que se crearon. Pasan al turno siguiente: los cobra quien los cobre, en su turno. Interna: la usan cash_open_tabs y cash_close.';

-- ---------------------------------------------------------------------
-- 2) cash_open_tabs v3: cuántos son (el aviso de la pantalla)
-- ---------------------------------------------------------------------
create or replace function public.cash_open_tabs(p_session uuid)
returns int
language sql stable security definer
set search_path = public
as $$
  select cardinality(public.cash_open_tab_ids(p_session));
$$;

revoke all on function public.cash_open_tabs(uuid) from public, anon, authenticated;

comment on function public.cash_open_tabs(uuid) is
  'G05: cuántos pedidos del turno siguen sin cobrar (la regla vive en cash_open_tab_ids). Desde D93 (F-259) no bloquea el conteo: es el aviso de Mi turno (my_cash_context) y lo que el cierre anota. Interna.';

-- ---------------------------------------------------------------------
-- 3) submit_cash_count v3: la v2 (20261013010000) sin el bloqueo por
--    pedidos sin cobrar
-- ---------------------------------------------------------------------
create or replace function public.submit_cash_count(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_counted  numeric := public.try_numeric(p->>'counted');
  v_session  public.cash_sessions%rowtype;
  v_attempt  int;
  v_expected numeric;
begin
  select * into v_session from public.cash_sessions where opened_by = auth.uid() and status = 'open';
  if not found then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'No tienes un turno abierto.');
  end if;
  if v_counted is null or v_counted < 0 or v_counted > 1000000 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe el efectivo que contaste.');
  end if;
  -- D93 (F-259): un pedido sin cobrar ya no impide contar; pasa al turno
  -- siguiente y lo dice el cierre (cash_close).
  if exists (select 1 from public.cash_movements where session_id = v_session.id and needs_approval
               and approved_at is null and rejected_at is null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Hay un movimiento esperando autorización.');
  end if;
  select coalesce(max(attempt), 0) + 1 into v_attempt from public.cash_counts where session_id = v_session.id;
  insert into public.cash_counts (session_id, attempt, counted, counted_by)
  values (v_session.id, v_attempt, round(v_counted, 2), auth.uid());
  v_expected := round(public.cash_expected(v_session.id), 2);
  -- Cuadra, o es el segundo intento: se cierra. Si no, se vuelve a contar
  -- sin saber por cuánto no cuadró.
  if round(v_counted, 2) = v_expected or v_attempt >= 2 then
    return public.cash_close(v_session.id, v_counted, false) - 'difference' - 'needs_review';
  end if;
  return jsonb_build_object('ok', true, 'closed', false, 'attempts_left', 2 - v_attempt);
end $$;
revoke all on function public.submit_cash_count(jsonb) from public, anon;
grant execute on function public.submit_cash_count(jsonb) to authenticated;

comment on function public.submit_cash_count(jsonb) is
  'G05 y G05b: el conteo ciego del turno propio (dos intentos; al cerrar no dice la diferencia ni si va a revisión). Desde D93 (F-259) cierra aunque haya pedidos sin cobrar del turno: pasan al turno siguiente y el cierre dice cuántos (open_tabs). Sigue sin contar con un movimiento esperando autorización.';

-- ---------------------------------------------------------------------
-- 4) cash_close v4: la v3 (20261027230000) que dice y anota los pedidos
--    sin cobrar que pasan al turno siguiente
-- ---------------------------------------------------------------------
create or replace function public.cash_close(p_session uuid, p_counted numeric, p_forced boolean)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- D93: audit_log.detail no pasa de 2000 bytes (audit_log_detail_check);
  -- 20 ids caben de sobra y la cuenta va entera.
  c_tab_ids_max constant int := 20;
  v_status   text;
  v_gap      numeric;
  v_expected numeric;
  v_diff     numeric;
  v_review   boolean;
  v_tabs     uuid[];
begin
  -- Una devolución que se autoriza a la vez bloquea el mismo turno: el
  -- cierre espera y la cuenta (o la devolución ve el turno cerrado).
  select s.status, s.float_gap into v_status, v_gap from public.cash_sessions s where s.id = p_session for update;
  if v_status is distinct from 'open' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese turno ya está cerrado.');
  end if;
  -- D93 (F-259): los pedidos sin cobrar del turno pasan al siguiente (los
  -- cobra quien los cobre, en su turno); el cierre los cuenta y los anota.
  v_tabs := public.cash_open_tab_ids(p_session);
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
                                                        'float_gap', v_gap,
                                                        'open_tabs', cardinality(v_tabs),
                                                        'open_tab_ids', to_jsonb(v_tabs[1:c_tab_ids_max])));
  return jsonb_build_object('ok', true, 'closed', true, 'difference', v_diff, 'needs_review', v_review,
                            'open_tabs', cardinality(v_tabs));
end $$;

revoke all on function public.cash_close(uuid, numeric, boolean) from public, anon, authenticated;

comment on function public.cash_close(uuid, numeric, boolean) is
  'G05 (P4b v2, F-137 v3): cierra el turno bloqueándolo antes de calcular el esperado (F-16c) y no cierra dos veces; la diferencia, un fondo distinto o el cierre forzado lo dejan por revisar. Desde D93 (F-259) dice cuántos pedidos sin cobrar pasan al turno siguiente (open_tabs) y los anota en la bitácora (open_tabs y, hasta 20, open_tab_ids). Interna: la llaman submit_cash_count y close_cash_session.';
