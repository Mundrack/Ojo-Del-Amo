-- =====================================================================
-- Una salida o un retiro mayor que lo que el turno debería tener lo
-- autoriza otra persona (D118 §2; revisión del lote 6, frente de caja;
-- 4-nov).
--
-- El problema: register_cash_movement v3 (20261027230000, F-137) revisaba
-- que el monto fuera mayor que 0 y no pasara de 100000, y el umbral de
-- aprobación (cash_approval_threshold, 50 de fábrica; sumado con las salidas
-- y los retiros del turno desde F-137), pero no lo comparaba con lo que el
-- turno debería tener. Ensayo I5 del revisor
-- (scratchpad/lote6/r1-ordenes/i-transferencia-noshow-retiro.sql): con 42,00
-- esperados, un retiro de 45 pasaba sin autorización y cash_expected quedaba
-- en -3,00. El conteo es ciego: la caja no ve cuánto hay, y la pantalla
-- manda el monto sin tope.
--
-- register_cash_movement v4 · la v3 con un bloque más, con el turno ya
-- bloqueado (for update): una salida o un retiro que no pide autorización
-- por el umbral y que dejaría cash_expected(turno) bajo 0 la pide
-- (needs_approval). No se rechaza: el cajón puede tener efectivo que no se
-- registró; lo decide quien autoriza (decide_cash_movement). Mientras
-- espera, cash_expected no lo cuenta, como a toda salida por autorizar.
-- La respuesta no dice cuánto hay (summed sigue en false: no es por la
-- suma); la bitácora anota over_expected para quien la revisa. Las
-- entradas y las devoluciones no cambian.
--
-- Idempotente (create or replace) y no destructiva: no cambia datos ni
-- privilegios. Se revierte con una migración nueva que vuelva a la v3.
-- Pruebas: scripts/sql/verificar-caja-retiros.sql §3 y
-- tests/unit/salida-mayor-que-la-caja.test.ts.
-- =====================================================================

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
  v_over      boolean := false;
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
  -- D118 §2 (lote 6): una salida o un retiro que dejaría lo esperado del
  -- turno bajo 0 lo autoriza otra persona, aunque no pase el umbral. Con el
  -- turno ya bloqueado; la respuesta no dice cuánto hay (el conteo es ciego).
  if not v_needs and v_kind in ('out', 'withdrawal') then
    v_over := coalesce(public.cash_expected(v_session.id), 0) - round(v_amount, 2) < 0;
    v_needs := v_over;
  end if;
  insert into public.cash_movements (session_id, kind, amount, reason, created_by, needs_approval)
  values (v_session.id, v_kind, round(v_amount, 2), v_reason, auth.uid(), v_needs)
  returning id into v_id;
  perform public.log_audit('cash.movement_registered', 'cash_movement', v_id::text,
    jsonb_build_object('kind', v_kind, 'amount', round(v_amount, 2), 'needs_approval', v_needs,
                       'summed', v_summed, 'over_expected', v_over));
  return jsonb_build_object('ok', true, 'id', v_id, 'needs_approval', v_needs, 'summed', v_summed);
end $$;

revoke all on function public.register_cash_movement(jsonb) from public, anon;
grant execute on function public.register_cash_movement(jsonb) to authenticated;

comment on function public.register_cash_movement(jsonb) is
  'Entrada, salida o retiro de efectivo del turno abierto de quien llama, con su motivo (G05). Pide autorización de otra persona (needs_approval) si pasa del umbral (cash_approval_threshold), si con las salidas y los retiros del turno lo pasa (F-137, summed) o, desde D118 §2 (lote 6, 4-nov), si una salida o un retiro dejaría lo esperado del turno bajo 0 (over_expected, solo en la bitácora: el conteo es ciego). Las devoluciones salen de un pedido.';
