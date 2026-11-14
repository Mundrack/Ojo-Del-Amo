-- =====================================================================
-- Revisión adversaria de B11.5 (25-oct): el anticipo de una reserva
-- (F-187 a F-198)
--
-- - F-187: la devolución y lo retenido nunca llegaban a los libros: el
--   puente (journal_source_postings) no aceptaba esos dos orígenes y la
--   generación los dejaba como errores. La conciliación del mes, además,
--   contaba el anticipo devuelto como cobrado.
-- - F-188: una devolución por transferencia sale del banco (antes quedaba
--   «por devolver» para siempre y el banco con más).
-- - F-189: una reserva usada a medias (Ana pagó, Luis no llegó) o con un
--   saldo del anticipo que nadie consumió no tenía cómo cerrar ese saldo:
--   ahora se devuelve o se retiene lo que no usaron las cuentas cobradas
--   (reservation_advance_unused); las cuentas cobradas se quedan y la
--   reserva queda «cerrada» (se usó) en vez de «cancelada».
-- - F-190: quien pidió o decidió una devolución ya no impide retirar su
--   cuenta a los 5 años de su salida (on delete set null).
-- - F-191: cambiar la fecha cuando el anticipo ya no se devolvía no lo
--   vuelve a devolver (reservations.advance_refund_closed_at).
-- - F-193: approve se valida antes de castear, y quien pidió puede retirar
--   su pedido (como en decide_refund).
-- - F-194: una cuenta cancelada por la devolución o por «No llegó» dice
--   «devuelto» o «retenido» en el seguimiento (ya no «pagado con el
--   anticipo») y no se ofrece reactivarla.
-- - F-195: con Facturación apagada fuera de producción, el cierre diario no
--   deja «ventas sin comprobante» que nunca se resuelven solas.
-- - F-196: las cuentas de la reserva se bloquean antes de mirarlas (la
--   cocina no empieza una que se está cancelando).
-- - F-197: las notas de las devoluciones del anticipo se van con el
--   contacto (conservación y «Eliminar mi cuenta»); «Eliminar mi cuenta»
--   también quita lo escrito a mano en sus pedidos, como la conservación
--   (F-126, F-183).
-- - F-198: en el flujo de caja el anticipo devuelto ya no se borra hacia
--   atrás: entra el día que se verificó y sale el día que se devolvió.
--
-- Idempotente y no destructiva.
-- =====================================================================

-- F-187: los dos orígenes de B11.5 entran al puente de los libros.
do $$ begin
  alter table public.journal_source_postings drop constraint if exists journal_source_postings_source_type_check;
  alter table public.journal_source_postings add constraint journal_source_postings_source_type_check
    check (source_type = any (array['order', 'cash_movement', 'cash_close', 'purchase', 'expense', 'driver_cost',
                                    'payroll_run', 'depreciation_period', 'asset_event', 'inventory_day',
                                    'termination', 'profit_sharing', 'reservation_payment',
                                    'reservation_refund', 'reservation_retained']));
end $$;

-- F-190: la cuenta de quien pidió o decidió se puede retirar.
alter table public.reservation_refund_requests alter column requested_by drop not null;
alter table public.reservation_refund_requests drop constraint if exists reservation_refund_requests_requested_by_fkey;
alter table public.reservation_refund_requests add constraint reservation_refund_requests_requested_by_fkey
  foreign key (requested_by) references auth.users(id) on delete set null;
alter table public.reservation_refund_requests drop constraint if exists reservation_refund_requests_decided_by_fkey;
alter table public.reservation_refund_requests add constraint reservation_refund_requests_decided_by_fkey
  foreign key (decided_by) references auth.users(id) on delete set null;

-- F-191: cuándo se cambió la fecha estando ya sin devolución.
alter table public.reservations add column if not exists advance_refund_closed_at timestamptz;
comment on column public.reservations.advance_refund_closed_at is
  'F-191: cuándo se cambió la fecha de la reserva estando ya dentro de las horas sin devolución (reservation_refund_hours): desde ahí el anticipo solo se devuelve por una causa del restaurante.';

-- F-189: lo que queda del anticipo para devolver o retener.
create or replace function public.reservation_advance_unused(p_reservation uuid)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select greatest(0,
           public.reservation_advance_net(p_reservation)
         - coalesce((select r.advance_retained from public.reservations r where r.id = p_reservation), 0)
         - coalesce((select sum(i.prepaid) from public.order_items i
                       join public.orders o on o.id = i.order_id
                       join public.reservation_accounts a on a.id = o.reservation_account_id
                      where a.reservation_id = p_reservation and o.status <> 'cancelada'
                        and o.payment_status <> 'pendiente' and i.line_kind = 'normal'), 0))::numeric(12,2);
$$;
revoke all on function public.reservation_advance_unused(uuid) from public, anon, authenticated;
comment on function public.reservation_advance_unused(uuid) is
  'F-189: el anticipo que queda por devolver o retener: lo verificado menos lo devuelto y lo ya retenido, menos lo que pagó de las cuentas cobradas (esas se quedan). Interna.';

-- La misma cifra en la ficha de la reserva (campo calculado de PostgREST):
-- solo para quien cobra o autoriza en la sucursal de la reserva, o el dueño.
create or replace function public.advance_unused(r public.reservations)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select public.reservation_advance_unused(x.id)
    from public.reservations x
   where x.id = r.id and x.tenant_id = public.current_tenant_id()
     and (public.is_admin() or public.has_permission('payments.confirm', x.branch_id)
          or public.has_permission('payments.refund', x.branch_id));
$$;
revoke all on function public.advance_unused(public.reservations) from public, anon;
grant execute on function public.advance_unused(public.reservations) to authenticated;
comment on function public.advance_unused(public.reservations) is
  'F-189: campo calculado de la ficha de la reserva: el anticipo que queda por devolver o retener (reservation_advance_unused). Mira la reserva por su id (no la fila que llega) y responde null a quien no cobra ni autoriza en su sucursal.';

-- Lo que impide devolver el anticipo o cerrar como «No llegó»: una
-- transferencia por verificar o una cuenta sin cobrar que la cocina empezó.
-- F-189: las cuentas cobradas ya no lo impiden; se quedan como están.
create or replace function public.reservation_money_blocker(p_reservation uuid)
returns text
language sql stable security definer
set search_path = public
as $$
  select case
    when exists (select 1 from public.reservation_payments
                  where reservation_id = p_reservation and status = 'por_verificar')
      then 'Esta reserva tiene una transferencia por verificar: verifícala o recházala en «Pagos de la reserva» primero.'
    when exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
                  where a.reservation_id = p_reservation and o.status <> 'cancelada'
                    and o.payment_status = 'pendiente' and public.order_kitchen_started(o))
      then 'La cocina ya empezó una cuenta sin cobrar: cóbrala o resuélvela desde su tarjeta primero.'
  end;
$$;
revoke all on function public.reservation_money_blocker(uuid) from public, anon, authenticated;

-- F-196: las cuentas de la reserva, bloqueadas en orden (después de la reserva).
create or replace function public.reservation_lock_accounts(p_reservation uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
begin
  perform 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = p_reservation order by o.id for update of o;
end $$;
revoke all on function public.reservation_lock_accounts(uuid) from public, anon, authenticated;

-- Cancela las cuentas sin cobrar y sin empezar de la reserva con un motivo
-- de la lista; las cobradas se quedan (F-189). Lo que el anticipo había
-- dejado en sus platos ya se devolvió o se retuvo (F-194).
create or replace function public.reservation_cancel_accounts(p_reservation uuid, p_code text, p_note text)
returns int
language plpgsql security definer
set search_path = public
as $$
declare
  v_o public.orders%rowtype;
  v_n int := 0;
begin
  perform set_config('ojo.order_reason', p_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(p_note, 300), ''), true);
  for v_o in select o.* from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
              where a.reservation_id = p_reservation and o.status <> 'cancelada'
                and o.payment_status = 'pendiente' and not public.order_kitchen_started(o)
              order by o.id for update of o loop
    update public.orders
       set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = p_code, cancelled_by = auth.uid()
     where id = v_o.id;
    v_n := v_n + 1;
  end loop;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  update public.order_items i
     set prepaid = 0
    from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
   where i.order_id = o.id and a.reservation_id = p_reservation and o.status = 'cancelada' and i.prepaid <> 0;
  return v_n;
end $$;
revoke all on function public.reservation_cancel_accounts(uuid, text, text) from public, anon, authenticated;

-- F-191: la política del anticipo (Q-B11.3, provisional hasta el abogado):
-- hasta reservation_refund_hours (48) antes se devuelve; después, o si la
-- fecha cambió cuando ya no se devolvía, solo por una causa del
-- restaurante (sin stock, un error al registrar o una reserva duplicada).
-- Null si vale; si no, el mensaje.
create or replace function public.reservation_refund_policy(p_res public.reservations, p_code text)
returns text
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_default_hours constant int := 48;
  c_ours constant text[] := array['out_of_stock', 'entry_error', 'duplicate'];
  c_tail constant text := 'según la política, el anticipo ya no se devuelve, salvo que la causa sea del restaurante (sin stock, un error al registrar o una reserva duplicada).';
  v_hours int := coalesce(public.try_int((select value #>> '{}' from public.app_settings
                                           where key = 'reservation_refund_hours')), c_default_hours);
begin
  if p_code is not null and p_code = any(c_ours) then
    return null;
  end if;
  if p_res.advance_refund_closed_at is not null then
    return format('La reserva cambió de fecha cuando faltaban menos de %s horas: %s', v_hours, c_tail);
  end if;
  if p_res.reserved_at <= now() then
    return 'La hora de la reserva ya pasó: ' || c_tail;
  end if;
  if p_res.reserved_at - now() < make_interval(hours => v_hours) then
    return format('Faltan menos de %s horas para la reserva: %s', v_hours, c_tail);
  end if;
  return null;
end $$;
revoke all on function public.reservation_refund_policy(public.reservations, text) from public, anon, authenticated;
comment on function public.reservation_refund_policy(public.reservations, text) is
  'B11.5 / F-191: la política del anticipo (Q-B11.3): null si se puede devolver con ese motivo; si no, el mensaje. Se mira al pedir la devolución (cuando el cliente la pide). Interna.';

create or replace function public.request_reservation_refund(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  v_res     public.reservations%rowtype;
  v_code    text := nullif(p->>'reason_code', '');
  v_note    text := nullif(btrim(coalesce(p->>'note', '')), '');
  v_method  text := p->>'method';
  v_amount  numeric(12,2);
  v_problem text;
  v_session uuid;
  v_id      uuid;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local pide devoluciones.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  select * into v_res from public.reservations
   where id = public.try_uuid(p->>'reservation_id') and tenant_id = public.current_tenant_id() for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa reserva no existe.');
  end if;
  if not public.is_admin()
     and not public.has_permission('payments.confirm', v_res.branch_id)
     and not public.has_permission('payments.refund', v_res.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Pide la devolución quien cobra en esta sucursal, o el dueño.');
  end if;
  -- F-189: también una reserva cerrada a la que le quedó anticipo sin usar.
  if v_res.status not in ('abierta', 'cerrada') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva está cancelada.');
  end if;
  perform public.reservation_lock_accounts(v_res.id);
  v_problem := public.reservation_money_blocker(v_res.id);
  if v_problem is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_problem);
  end if;
  v_amount := public.reservation_advance_unused(v_res.id);
  if v_amount <= 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', case when v_res.status = 'abierta'
                      then 'Esta reserva no tiene un anticipo que devolver: cancélala directamente.'
                      else 'A esta reserva no le queda anticipo por devolver.' end);
  end if;
  if exists (select 1 from public.reservation_refund_requests where reservation_id = v_res.id and status = 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ya hay una devolución pedida para esta reserva: la autoriza o la rechaza otra persona.');
  end if;
  if v_method is null or v_method not in ('efectivo', 'transferencia') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige cómo se devuelve: en efectivo o por transferencia.');
  end if;
  if not public.order_reason_ok('cancel', v_code, v_note) or v_code in ('no_show', 'payment_not_received') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  v_problem := public.reservation_refund_policy(v_res, v_code);
  if v_problem is not null then
    return jsonb_build_object('ok', false, 'error', 'policy', 'message', v_problem);
  end if;
  if v_method = 'efectivo' then
    select s.id into v_session from public.cash_sessions s
     where s.status = 'open' and s.branch_id = v_res.branch_id and s.opened_by = auth.uid()
     order by s.opened_at desc limit 1;
    if v_session is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Para devolver en efectivo, abre tu turno de caja en esta sucursal.');
    end if;
  end if;
  insert into public.reservation_refund_requests (tenant_id, branch_id, reservation_id, amount, method, reason_code,
                                                  note, cash_session_id, requested_by)
  values (v_res.tenant_id, v_res.branch_id, v_res.id, v_amount, v_method, v_code, left(v_note, c_note_max),
          v_session, auth.uid())
  returning id into v_id;
  perform public.log_audit('reservation.refund_requested', 'reservation', v_res.id::text,
    jsonb_build_object('request_id', v_id, 'amount', v_amount, 'method', v_method, 'reason_code', v_code,
                       'reason', v_note));
  return jsonb_build_object('ok', true, 'request_id', v_id, 'amount', v_amount);
end $$;
revoke all on function public.request_reservation_refund(jsonb) from public, anon;
grant execute on function public.request_reservation_refund(jsonb) to authenticated;
comment on function public.request_reservation_refund(jsonb) is
  'B11.5: pide devolver el anticipo que queda de una reserva (abierta, o cerrada con saldo sin usar; F-189: lo que no usaron las cuentas cobradas), sin cuentas sin cobrar empezadas en la cocina ni transferencias por verificar, en efectivo (de tu turno abierto) o por transferencia, con un motivo de la lista. Política (reservation_refund_policy): hasta reservation_refund_hours (48) antes; después, o si la fecha cambió ya sin devolución (F-191), solo por una causa del restaurante (policy). La decide otra persona (decide_reservation_refund).';

create or replace function public.decide_reservation_refund(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  c_note_min constant int := 3;
  v_req     public.reservation_refund_requests%rowtype;
  v_res     public.reservations%rowtype;
  v_approve boolean;
  v_note    text;
  v_problem text;
  v_mov     uuid;
  v_n       int;
  v_paid    boolean;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local autoriza devoluciones.');
  end if;
  -- F-193: la decisión se valida antes de castear.
  if p is null or jsonb_typeof(p) <> 'object' or jsonb_typeof(p->'approve') is distinct from 'boolean' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta la decisión.');
  end if;
  v_approve := (p->>'approve')::boolean;
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_note is not null and char_length(v_note) > c_note_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La nota pasa de 300 caracteres.');
  end if;
  select * into v_req from public.reservation_refund_requests
   where id = public.try_uuid(p->>'request_id') and tenant_id = public.current_tenant_id() for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa devolución no existe.');
  end if;
  if not public.is_admin() then
    if v_req.requested_by = auth.uid() then
      -- F-193: quien pidió puede retirar su pedido, nunca autorizarlo.
      if v_approve then
        return jsonb_build_object('ok', false, 'error', 'forbidden',
          'message', 'Quien pidió la devolución no la autoriza: la autoriza otra persona con permiso, o el dueño.');
      end if;
    elsif not public.has_permission('payments.refund', v_req.branch_id) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'Autoriza devoluciones quien tiene ese permiso en esta sucursal, o el dueño.');
    end if;
  end if;
  if v_req.status <> 'pendiente' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa devolución ya se decidió.');
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;
  if not v_approve then
    if v_note is null or char_length(v_note) < c_note_min then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Escribe por qué no se devuelve (de 3 a 300 caracteres).');
    end if;
    update public.reservation_refund_requests
       set status = 'rechazada', decided_by = auth.uid(), decided_at = now(), decision_note = left(v_note, c_note_max)
     where id = v_req.id;
    perform public.log_audit('reservation.refund_rejected', 'reservation', v_req.reservation_id::text,
      jsonb_build_object('request_id', v_req.id, 'requested_by', v_req.requested_by, 'reason', v_note,
                         'withdrawn', v_req.requested_by is not distinct from auth.uid()));
    return jsonb_build_object('ok', true, 'approved', false, 'reservation_id', v_req.reservation_id);
  end if;

  -- ¿Sigue valiendo lo que se pidió? La reserva, el turno y las cuentas, en
  -- ese orden (F-196). La política ya se miró al pedirla: es cuando el
  -- cliente la pidió; cambiar la fecha después no la reabre (F-191).
  select * into v_res from public.reservations where id = v_req.reservation_id for update;
  v_problem := case when v_res.status not in ('abierta', 'cerrada') then 'La reserva ya está cancelada.' end;
  if v_problem is null and v_req.method = 'efectivo'
     and (select s.status from public.cash_sessions s where s.id = v_req.cash_session_id for update) is distinct from 'open' then
    v_problem := 'El turno de caja del que iba a salir el efectivo ya cerró: pide la devolución de nuevo desde un turno abierto.';
  end if;
  if v_problem is null then
    perform public.reservation_lock_accounts(v_res.id);
    v_problem := public.reservation_money_blocker(v_res.id);
  end if;
  if v_problem is null and public.reservation_advance_unused(v_res.id) <> v_req.amount then
    v_problem := 'El anticipo de la reserva cambió desde que se pidió la devolución: pídela de nuevo.';
  end if;
  if v_problem is not null then
    update public.reservation_refund_requests
       set status = 'vencida', decided_by = auth.uid(), decided_at = now(), decision_note = left(v_problem, c_note_max)
     where id = v_req.id;
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_problem);
  end if;

  if v_req.method = 'efectivo' then
    insert into public.cash_movements (session_id, kind, amount, reason, created_by,
                                       needs_approval, approved_by, approved_at)
    values (v_req.cash_session_id, 'refund', v_req.amount,
            left('Devolución del anticipo de la reserva ' || upper(left(v_res.id::text, 8)), 200),
            coalesce(v_req.requested_by, auth.uid()), false, auth.uid(), now())
    returning id into v_mov;
  end if;
  update public.reservation_refund_requests
     set status = 'autorizada', decided_by = auth.uid(), decided_at = now(), decision_note = left(v_note, c_note_max),
         cash_movement_id = v_mov
   where id = v_req.id;
  v_n := public.reservation_cancel_accounts(v_res.id, v_req.reason_code, v_req.note);
  -- F-189: con cuentas cobradas la reserva se usó y queda cerrada; sin ellas, cancelada.
  v_paid := exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
                     where a.reservation_id = v_res.id and o.status <> 'cancelada' and o.payment_status <> 'pendiente');
  update public.reservations
     set status = case when v_paid then 'cerrada' else 'cancelada' end,
         closed_at = case when v_paid then coalesce(closed_at, now()) else closed_at end,
         cancelled_at = case when v_paid then cancelled_at else now() end,
         cancelled_by = case when v_paid then cancelled_by else auth.uid() end,
         cancel_reason_code = case when v_paid then cancel_reason_code else v_req.reason_code end,
         updated_at = now()
   where id = v_res.id;
  perform public.log_audit('reservation.refund_approved', 'reservation', v_res.id::text,
    jsonb_build_object('request_id', v_req.id, 'requested_by', v_req.requested_by, 'amount', v_req.amount,
                       'method', v_req.method, 'reason_code', v_req.reason_code, 'reason', v_req.note,
                       'orders', v_n, 'partial', v_paid));
  return jsonb_build_object('ok', true, 'approved', true, 'reservation_id', v_res.id, 'amount', v_req.amount,
                            'orders', v_n);
end $$;
revoke all on function public.decide_reservation_refund(jsonb) from public, anon;
grant execute on function public.decide_reservation_refund(jsonb) to authenticated;
comment on function public.decide_reservation_refund(jsonb) is
  'B11.5: autoriza (con la contraseña de quien autoriza; nadie autoriza lo que pidió, salvo el dueño) o rechaza con nota la devolución del anticipo; quien la pidió puede retirarla (F-193). Autorizada: el efectivo sale del turno fijado al pedirla y las cuentas sin cobrar se cancelan con el motivo; la reserva queda cancelada, o cerrada si alguna cuenta se cobró (F-189). Si algo cambió, queda vencida.';

create or replace function public.close_no_show_reservation(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max constant int := 300;
  v_res     public.reservations%rowtype;
  v_note    text := nullif(btrim(coalesce(p->>'note', '')), '');
  v_problem text;
  v_amount  numeric(12,2);
  v_n       int;
  v_paid    boolean;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local cierra reservas.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  select * into v_res from public.reservations
   where id = public.try_uuid(p->>'reservation_id') and tenant_id = public.current_tenant_id() for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa reserva no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('payments.refund', v_res.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Cierra una reserva como «No llegó» quien autoriza devoluciones en esta sucursal, o el dueño.');
  end if;
  if v_res.status not in ('abierta', 'cerrada') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva está cancelada.');
  end if;
  if v_res.reserved_at > now() then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La hora de la reserva todavía no llega: «No llegó» se marca después.');
  end if;
  perform public.reservation_lock_accounts(v_res.id);
  v_problem := public.reservation_money_blocker(v_res.id);
  if v_problem is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_problem);
  end if;
  if exists (select 1 from public.reservation_refund_requests where reservation_id = v_res.id and status = 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Hay una devolución pedida para esta reserva: primero se autoriza o se rechaza.');
  end if;
  v_amount := public.reservation_advance_unused(v_res.id);
  if v_res.status = 'cerrada' and v_amount <= 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa reserva ya se cerró y no le queda anticipo por retener.');
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;
  v_n := public.reservation_cancel_accounts(v_res.id, 'no_show', v_note);
  -- F-189: si alguien llegó y pagó, la reserva se usó (cerrada) y se retiene
  -- solo lo que no usaron las cuentas cobradas; si nadie llegó, cancelada.
  v_paid := exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
                     where a.reservation_id = v_res.id and o.status <> 'cancelada' and o.payment_status <> 'pendiente');
  update public.reservations
     set status = case when v_paid then 'cerrada' else 'cancelada' end,
         closed_at = case when v_paid then coalesce(closed_at, now()) else closed_at end,
         cancelled_at = case when v_paid then cancelled_at else now() end,
         cancelled_by = case when v_paid then cancelled_by else auth.uid() end,
         cancel_reason_code = case when v_paid then cancel_reason_code else 'no_show' end,
         advance_retained = advance_retained + v_amount,
         advance_retained_at = case when v_amount > 0 then now() else advance_retained_at end,
         updated_at = now()
   where id = v_res.id;
  perform public.log_audit('reservation.no_show', 'reservation', v_res.id::text,
    jsonb_build_object('advance_retained', v_amount, 'orders', v_n, 'partial', v_paid, 'reason', left(v_note, c_note_max)));
  return jsonb_build_object('ok', true, 'reservation_id', v_res.id, 'advance_retained', v_amount, 'orders', v_n,
                            'partial', v_paid);
end $$;
revoke all on function public.close_no_show_reservation(jsonb) from public, anon;
grant execute on function public.close_no_show_reservation(jsonb) to authenticated;
comment on function public.close_no_show_reservation(jsonb) is
  'B11.5 (F-162): pasada la hora, cierra como «No llegó» una reserva (con la contraseña de quien autoriza): sus cuentas sin cobrar se cancelan y se retiene el anticipo que queda (reservation_advance_unused, según la política Q-B11.3). F-189: si alguna cuenta se cobró, la reserva queda cerrada (también sirve para retener el saldo sin usar de una reserva ya cerrada); si no, cancelada.';

-- F-162 (B11.5): el cierre diario de las reservas de días pasados.
create or replace function public.reservations_closeout_daily()
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_after      constant interval := interval '12 hours';
  c_refund_ttl constant interval := interval '72 hours';
  c_leftover   constant interval := interval '90 days';
  v_sales   int := 0;
  v_open    int := 0;
  v_expired int := 0;
  v_tenant  record;
begin
  -- Las cuentas cobradas y no entregadas: a «Ventas sin comprobante»,
  -- solo si se van a facturar (F-195: Facturación encendida o el emisor en
  -- producción, como orders_auto_invoice).
  insert into public.uninvoiced_sales (order_id, tenant_id, branch_id, error, message)
  select o.id, b.tenant_id, o.branch_id, 'reserva_sin_entregar',
         'La cuenta de una reserva se cobró pero no se marcó «Entregado»: márcala en Órdenes para que se facture, o cancélala.'
    from public.orders o
    join public.branches b on b.id = o.branch_id
    join public.reservation_accounts a on a.id = o.reservation_account_id
    join public.reservations r on r.id = a.reservation_id
   where o.order_type = 'reserva' and o.payment_status = 'pagada' and o.status not in ('entregado', 'cancelada')
     and r.reserved_at < now() - c_after
     and not exists (select 1 from public.electronic_invoices i where i.order_id = o.id)
     and (public.is_module_enabled('module_facturacion')
          or exists (select 1 from public.sri_issuer_settings s
                      where s.legal_entity_id = b.legal_entity_id and s.environment = 2))
  on conflict (order_id) do nothing;
  get diagnostics v_sales = row_count;
  -- Las devoluciones pedidas que nadie decidió.
  update public.reservation_refund_requests
     set status = 'vencida', decided_at = now(),
         decision_note = 'Nadie la autorizó ni la rechazó en 72 horas: si todavía hace falta, se pide de nuevo.'
   where status = 'pendiente' and requested_at < now() - c_refund_ttl;
  get diagnostics v_expired = row_count;
  -- Las reservas de días pasados sin cerrar, o cerradas con anticipo sin
  -- resolver (F-189): un aviso por negocio.
  for v_tenant in
    select r.tenant_id, count(*) as n
      from public.reservations r
     where r.reserved_at < now() - c_after
       and (r.status = 'abierta'
            or (r.status = 'cerrada' and r.reserved_at > now() - c_leftover
                and public.reservation_advance_unused(r.id) > 0))
       -- Un aviso al día, no uno por corrida.
       and not exists (select 1 from public.automation_notices x
                        where x.tenant_id = r.tenant_id and x.jobname = 'reservations-closeout-daily'
                          and x.created_at > now() - interval '20 hours')
     group by r.tenant_id
  loop
    insert into public.automation_notices (tenant_id, jobname, message)
    values (v_tenant.tenant_id, 'reservations-closeout-daily',
            left(format('Hay %s reservas de días pasados sin cerrar o con anticipo sin resolver: márcalas «Entregado», ciérralas como «No llegó» o devuelve el anticipo (Órdenes → Reservas).', v_tenant.n), 300));
    v_open := v_open + v_tenant.n;
  end loop;
  return jsonb_build_object('ok', true, 'uninvoiced', v_sales, 'open_past', v_open, 'refunds_expired', v_expired);
end $$;
revoke all on function public.reservations_closeout_daily() from public, anon, authenticated;
comment on function public.reservations_closeout_daily() is
  'F-162 (B11.5): la tarea reservations-closeout-daily: las cuentas de reserva cobradas y no entregadas de días pasados van a «Ventas sin comprobante» si se van a facturar (F-195), las reservas pasadas sin cerrar o cerradas con anticipo sin resolver (F-189) dejan un aviso y las devoluciones del anticipo pedidas hace más de 72 horas vencen.';

-- F-188: la devolución por transferencia sale del banco.
create or replace function public.acct_reservation_refund_target(p_request uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_q      public.reservation_refund_requests%rowtype;
  v_entity uuid;
  v_bname  text;
  v_lines  jsonb := '[]'::jsonb;
begin
  select * into v_q from public.reservation_refund_requests where id = p_request;
  if not found then
    return null;
  end if;
  select b.legal_entity_id, b.name into v_entity, v_bname from public.branches b where b.id = v_q.branch_id;
  if v_q.status = 'autorizada' then
    v_lines := jsonb_build_array(
      jsonb_build_object('key', 'customer_advances', 'branch_id', v_q.branch_id, 'amt', v_q.amount),
      jsonb_build_object('key', case when v_q.method = 'transferencia' then 'bank' else 'customer_refunds_payable' end,
                         'branch_id', v_q.branch_id, 'amt', -v_q.amount));
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_q.branch_id, 'family', 'sales',
    'group', 'sales:' || v_q.branch_id,
    'memo', 'Ventas cobradas y cambios del {date} · ' || coalesce(v_bname, ''),
    'date', (coalesce(v_q.decided_at, v_q.requested_at) at time zone 'America/Guayaquil')::date,
    'change_date', (coalesce(v_q.decided_at, v_q.requested_at) at time zone 'America/Guayaquil')::date,
    'lines', v_lines,
    'state', jsonb_build_object('code', 'D-' || upper(left(v_q.id::text, 8)), 'amount', v_q.amount,
                                'method', v_q.method, 'status', v_q.status));
end $$;
revoke all on function public.acct_reservation_refund_target(uuid) from public, anon, authenticated;
comment on function public.acct_reservation_refund_target(uuid) is
  'B11.5: el asiento de una devolución del anticipo autorizada: «Anticipos de clientes» contra «Valores por devolver» si sale en efectivo (su movimiento de caja salda el pasivo, como en los pedidos) o contra Bancos si sale por transferencia (F-188). Interna.';

-- F-191: reprogramar dentro de las horas sin devolución deja la marca.
create or replace function public.reschedule_reservation(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_zone   constant text := 'America/Guayaquil';
  v_res    public.reservations%rowtype;
  v_at     timestamptz;
  v_note   text;
  v_orders int;
begin
  if not public.is_admin() and not public.has_permission('orders.create') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Cambia la fecha de una reserva quien registra pedidos, o el dueño.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos de la reserva.');
  end if;
  -- La misma ventana que create_reservation.
  v_at := public.try_timestamptz(p->>'reservation_at');
  if v_at is null or not isfinite(v_at)
     or v_at < now() - interval '5 minutes' or v_at > now() + interval '90 days' then
    return jsonb_build_object('ok', false, 'error', 'invalid_reservation',
      'message', 'La reserva necesita una fecha y hora futuras, dentro de los próximos 90 días.');
  end if;
  select * into v_res from public.reservations
   where id = public.try_uuid(p->>'reservation_id') and tenant_id = public.current_tenant_id()
     for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa reserva no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.create', v_res.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar pedidos en esa sucursal.');
  end if;
  if v_res.status <> 'abierta' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva ya no está abierta.');
  end if;
  if v_at = v_res.reserved_at then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La reserva ya es a esa hora.');
  end if;
  -- 4.4: una cuenta que la cocina empezó ya descontó su stock para ese día.
  perform 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = v_res.id order by o.id for update of o;
  if exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
              where a.reservation_id = v_res.id and o.status <> 'cancelada'
                and public.order_kitchen_started(o)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La cocina ya empezó una cuenta de esta reserva: ya no cambia de fecha.');
  end if;

  -- F-191: cambiar la fecha cuando el anticipo ya no se devolvía no lo
  -- vuelve a devolver (la política se mira con la fecha de antes).
  update public.reservations
     set reserved_at = v_at, updated_at = now(),
         advance_refund_closed_at = case
           when advance_refund_closed_at is null and public.reservation_advance_net(v_res.id) > 0
                and public.reservation_refund_policy(v_res, null) is not null then now()
           else advance_refund_closed_at end
   where id = v_res.id;
  -- Todas las cuentas, también las canceladas: si se deshace la cancelación
  -- (30 minutos), no vuelven con la fecha vieja (revisión de B6.7).
  update public.orders o
     set reservation_at = v_at
    from public.reservation_accounts a
   where a.id = o.reservation_account_id and a.reservation_id = v_res.id;
  select count(*) into v_orders
    from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = v_res.id and o.status <> 'cancelada';
  v_note := left(format('La reserva pasó del %s al %s.',
                        to_char(v_res.reserved_at at time zone c_zone, 'DD/MM/YYYY HH24:MI'),
                        to_char(v_at at time zone c_zone, 'DD/MM/YYYY HH24:MI')), 300);
  insert into public.order_events (order_id, event, actor, note)
  select o.id, 'ajuste', auth.uid(), v_note
    from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = v_res.id and o.status <> 'cancelada';
  -- «from» y «to» en hora de Quito para leerlos en la bitácora; la hora exacta, aparte.
  perform public.log_audit('reservation.rescheduled', 'reservation', v_res.id::text,
    jsonb_build_object('from', to_char(v_res.reserved_at at time zone c_zone, 'DD/MM/YYYY HH24:MI'),
                       'to', to_char(v_at at time zone c_zone, 'DD/MM/YYYY HH24:MI'),
                       'from_at', v_res.reserved_at, 'to_at', v_at, 'orders', v_orders));
  return jsonb_build_object('ok', true, 'reservation_id', v_res.id, 'reserved_at', v_at, 'orders', v_orders);
end $$;
revoke all on function public.reschedule_reservation(jsonb) from public, anon;
grant execute on function public.reschedule_reservation(jsonb) to authenticated;
comment on function public.reschedule_reservation(jsonb) is
  'B6.7: cambia la fecha y hora de una reserva abierta (la misma ventana que create_reservation) y la de los pedidos de sus cuentas, si la cocina no empezó ninguna (4.4: el stock se descuenta el día que empieza); orders.create en la sucursal o el dueño. Deja un evento en cada pedido y la bitácora. F-191: si ya no se devolvía el anticipo, la marca advance_refund_closed_at lo deja así.';

-- F-194: la cuenta de una reserva que ya no está abierta no se reactiva.
create or replace function public.order_can_undo(o public.orders)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select o.status = 'cancelada' and o.cancel_kind is distinct from 'void'
     and o.payment_status is distinct from 'reembolsada'
     and o.cancel_reason_code is distinct from 'account_merged'
     -- F-194: ni la cuenta de una reserva que ya no está abierta (se devolvió,
     -- se retuvo o se cerró): la base no la reactiva.
     and not exists (select 1 from public.reservation_accounts a join public.reservations r on r.id = a.reservation_id
                      where a.id = o.reservation_account_id and r.status <> 'abierta')
     and o.state_changed_at >= now() - interval '30 minutes'
     and exists (select 1 from public.profiles me where me.id = auth.uid() and me.role in ('admin', 'personal'));
$$;
revoke all on function public.order_can_undo(public.orders) from public, anon;
grant execute on function public.order_can_undo(public.orders) to authenticated;
comment on function public.order_can_undo(public.orders) is
  'P4c: si un pedido cancelado todavía se puede reactivar (los primeros 30 minutos; ni anulado, ni devuelto, ni la cuenta de una reserva que se juntó con otra, B6.7, ni la de una reserva que ya no está abierta, F-194), para la tarjeta; solo al personal.';

-- F-194: en el seguimiento, la cuenta cancelada por la devolución o «No llegó».
create or replace function public.track_orders_v2(p_ids uuid[])
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare v_out jsonb;
begin
  if p_ids is null then
    return jsonb_build_object('ok', true, 'orders', '[]'::jsonb);
  end if;
  if not public.is_admin() and public.rate_limit_hit('track_ip_min', public.client_ip(), 60, 60) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited',
      'message', 'Demasiadas consultas seguidas. Espera un minuto y vuelve a intentar.');
  end if;

  select coalesce(jsonb_agg(t.row_data order by t.created_at desc), '[]'::jsonb)
    into v_out
  from (
    select o.created_at,
      jsonb_build_object(
        'id', o.id, 'created_at', o.created_at, 'order_type', o.order_type,
        'status', o.status, 'payment_status', o.payment_status,
        'payment_method', o.payment_method, 'payment_verified_at', o.payment_verified_at,
        'total', o.total, 'table_number', o.table_number,
        'reservation_at', o.reservation_at, 'people_count', o.people_count,
        'customer_name', o.customer_name,
        -- 6.4 (B6.1): si ya subió la captura (sin la URL) y hasta cuándo puede.
        'has_receipt', o.payment_receipt_url is not null,
        -- B6.6 (R1): pagado y nunca retirado (cuenta como venta).
        'not_picked_up', o.not_picked_up_at is not null,
        'receipt_deadline_at', public.order_receipt_deadline(o),
        -- 3b: si se paga en línea y cómo va el último intento.
        'online_payment', o.online_payment,
        'online_status', (select op.status from public.online_payments op
                           where op.order_id = o.id order by op.created_at desc limit 1),
        -- 6.1 B: la cuenta de su reserva, lo que pagó el anticipo y lo que falta.
        'reservation', (select jsonb_build_object(
                           'account', a.name,
                           'accounts', (select count(*) from public.reservation_accounts x where x.reservation_id = r.id),
                           'status', r.status,
                           'advance', case
                             -- F-194: la cuenta cancelada por «No llegó» o por la devolución.
                             when o.status = 'cancelada' and r.advance_retained > 0 then 'retenido'
                             when o.status = 'cancelada'
                                  and exists (select 1 from public.reservation_refund_requests q
                                               where q.reservation_id = r.id and q.status = 'autorizada') then 'devuelto'
                             when exists (select 1 from public.reservation_payments p
                                           where p.reservation_id = r.id and p.status = 'verificado') then 'verificado'
                             when exists (select 1 from public.reservation_payments p
                                           where p.reservation_id = r.id and p.status = 'por_verificar') then 'por_verificar'
                             when exists (select 1 from public.reservation_payments p
                                           where p.reservation_id = r.id and p.status = 'rechazado') then 'rechazado'
                             else 'pendiente' end,
                           'paid', public.order_advance_applied(o.id),
                           -- 6.4 (Q-B6.9): el anticipo se paga en línea (web, todo o
                           -- la mitad) y hasta cuándo se puede subir su captura.
                           'advance_online', r.channel = 'web' and r.advance_plan in ('total', 'mitad'),
                           'receipt_deadline_at', public.reservation_receipt_deadline(r.id),
                           -- F-84: cuánto transferir de anticipo (todo o la mitad).
                           'advance_expected', case when r.channel = 'web' and r.advance_plan in ('total', 'mitad')
                                                    then public.reservation_advance_expected(r.id) end,
                           'due', case when o.payment_status = 'pagada' or o.status = 'cancelada' then 0
                                       else o.total - public.order_advance_applied(o.id) end)
                          from public.reservation_accounts a join public.reservations r on r.id = a.reservation_id
                         where a.id = o.reservation_account_id),
        'items', coalesce((
          select jsonb_agg(jsonb_build_object(
            'name', i.name, 'variant_label', i.variant_label, 'modifiers_label', i.modifiers_label, 'quantity', i.quantity,
            'unit_price', i.unit_price, 'subtotal', i.subtotal, 'combo', i.combo))
          from public.order_items i where i.order_id = o.id
        ), '[]'::jsonb)
      ) as row_data
    from public.orders o
    where o.id = any (p_ids[1:20])
      -- 2.3 (B6.6, Q-B6.7): el enlace vale 30 días (desde el pedido o, en una
      -- reserva, desde su fecha), lo mismo que el teléfono recuerda el pedido.
      and greatest(o.created_at, coalesce(o.reservation_at, o.created_at)) > now() - interval '30 days'
  ) t;
  return jsonb_build_object('ok', true, 'orders', v_out);
end $fn$;
revoke all on function public.track_orders_v2(uuid[]) from public;
grant execute on function public.track_orders_v2(uuid[]) to anon, authenticated;
comment on function public.track_orders_v2(uuid[]) is
  'Seguimiento público por enlace: {ok:true, orders:[…]} con solo campos seguros, o {ok:false, error:rate_limited}. Reemplaza a track_orders (H06b). Desde 6.4: has_receipt (si ya subió la captura, sin la URL) y receipt_deadline_at (el plazo efectivo); en la reserva, advance_online, advance_expected (cuánto transferir) y receipt_deadline_at. Desde B6.6: solo los pedidos de los últimos 30 días (o de una reserva de esos días) y not_picked_up. F-194: la cuenta cancelada por la devolución o por «No llegó» dice advance devuelto o retenido.';

-- F-187: en la conciliación, el anticipo devuelto en el mes ya no cuenta como cobrado.
create or replace function public.acct_reconciliation(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.acct_guard('accounting.view');
  v_month  date := public.try_date(coalesce(p->>'month', '') || '-01');
  v_entity uuid := public.acct_entity(public.try_uuid(p->>'legal_entity_id'));
  v_end    date;
  v_tf     timestamptz;
  v_tt     timestamptz;
  v_sales  record;
  v_cash   jsonb;
  v_vat    record;
  v_pay    record;
  v_drv    record;
  v_fin    record;
  v_pending int;
  v_drafts  int;
begin
  if v_guard is not null then return v_guard; end if;
  if v_month is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el mes (AAAA-MM).');
  end if;
  v_end := (v_month + interval '1 month')::date - 1;
  v_tf := v_month::timestamp at time zone 'America/Guayaquil';
  v_tt := (v_end + 1)::timestamp at time zone 'America/Guayaquil';
  -- Ventas: lo cobrado en el mes (pedidos de las sucursales del RUC) frente
  -- a lo que entró a caja, banco y tarjetas por ventas.
  -- 6.1 B: de una cuenta solo entra lo que faltaba del anticipo; el
  -- anticipo entra el día que se verifica su pago.
  select coalesce(sum(o.total - public.order_advance_applied(o.id)), 0)
         + coalesce((select sum(p.amount) from public.reservation_payments p
                       join public.reservations r on r.id = p.reservation_id
                       join public.branches b2 on b2.id = r.branch_id
                      where b2.legal_entity_id = v_entity and p.status = 'verificado'
                        and p.verified_at >= v_tf and p.verified_at < v_tt), 0)
         -- F-187: lo devuelto del anticipo en el mes salió por la caja o el banco.
         - coalesce((select sum(q.amount) from public.reservation_refund_requests q
                       join public.branches b3 on b3.id = q.branch_id
                      where b3.legal_entity_id = v_entity and q.status = 'autorizada'
                        and q.decided_at >= v_tf and q.decided_at < v_tt), 0) as paid,
         count(*) as orders,
         coalesce(sum(o.total) filter (where o.status = 'cancelada'), 0) as cancelled
    into v_sales
    from public.orders o join public.branches b on b.id = coalesce(o.branch_id, public.default_branch_id())
   where b.legal_entity_id = v_entity and o.payment_status = 'pagada'
     and coalesce(o.paid_at, o.created_at) >= v_tf and coalesce(o.paid_at, o.created_at) < v_tt;
  -- Caja: la cuenta Caja del RUC según los libros frente a la suma del
  -- último conteo de cada caja registradora; por caja, lo que lleva su
  -- marca (la apertura y los asientos manuales no la llevan).
  select jsonb_build_object(
           'books', public.acct_role_balance(v_entity, 'cash_on_hand', v_end),
           'counted_total', coalesce(sum(x.counted), 0),
           'registers', coalesce(jsonb_agg(jsonb_build_object('register_id', x.id, 'register', x.name, 'branch', x.branch,
                                                              'books', x.books, 'counted', x.counted,
                                                              'counted_at', x.counted_at)
                                           order by x.branch, x.name), '[]'::jsonb))
    into v_cash
    from (select r.id, r.name, b.name as branch,
                 coalesce((select sum(l.debit - l.credit) from public.journal_lines l
                             join public.journal_entries e on e.id = l.entry_id
                             join public.ledger_role_accounts m on m.account_id = l.account_id and m.tenant_id = e.tenant_id
                            where m.role = 'cash_on_hand' and l.cash_register_id = r.id and e.status = 'posted'
                              and e.legal_entity_id = v_entity and e.entry_date <= v_end), 0) as books,
                 (select s.counted_cash from public.cash_sessions s
                   where s.cash_register_id = r.id and s.status = 'closed' and s.closed_at < v_tt
                   order by s.closed_at desc limit 1) as counted,
                 (select s.closed_at from public.cash_sessions s
                   where s.cash_register_id = r.id and s.status = 'closed' and s.closed_at < v_tt
                   order by s.closed_at desc limit 1) as counted_at
            from public.cash_registers r join public.branches b on b.id = r.branch_id
           where b.legal_entity_id = v_entity and r.kind = 'pos') x;
  -- IVA: lo que dicen los libros frente a las facturas autorizadas menos las notas de crédito.
  select coalesce(sum(case when i.doc_type = '01' then i.tax_total else -i.tax_total end), 0) as invoiced,
         count(*) filter (where i.doc_type = '01') as invoices,
         count(*) filter (where i.doc_type = '04') as credit_notes
    into v_vat
    from public.electronic_invoices i
   where i.legal_entity_id = v_entity and i.environment = 2 and i.status = 'autorizada'
     and i.issue_date between v_month and v_end;
  -- Nómina: el gasto de personal de los libros frente al costo del empleador de las nóminas cerradas.
  select coalesce(sum(s.employer_cost), 0) as employer_cost, count(distinct r.id) as runs
    into v_pay
    from public.payroll_runs r join public.payroll_slips s on s.run_id = r.id join public.branches b on b.id = s.branch_id
   where r.tenant_id = public.current_tenant_id() and r.status = 'closed' and r.period = v_month
     and coalesce(public.try_uuid(s.snapshot->>'legal_entity_id'), b.legal_entity_id) = v_entity;
  -- Motorizados: lo que se les debe según los libros frente a lo despachado y no pagado.
  select coalesce(sum(d.driver_cost), 0) as unpaid
    into v_drv
    from public.order_delivery d join public.orders o on o.id = d.order_id
    join public.branches b on b.id = coalesce(o.branch_id, public.default_branch_id())
   where b.legal_entity_id = v_entity and d.dispatched_at is not null and d.dispatched_at < v_tt
     and d.driver_paid_at is null and coalesce(d.driver_cost, 0) > 0;
  -- Finanzas (gestión): ingresos por fecha del pedido, con lo no cobrado, con IVA.
  select coalesce(sum(o.total), 0) as revenue,
         coalesce(sum(o.total) filter (where o.payment_status <> 'pagada'), 0) as unpaid,
         coalesce(sum(o.delivery_fee), 0) as delivery_fees
    into v_fin
    from public.orders o join public.branches b on b.id = coalesce(o.branch_id, public.default_branch_id())
   where b.legal_entity_id = v_entity and o.status <> 'cancelada' and o.created_at >= v_tf and o.created_at < v_tt;
  select count(*) into v_drafts from public.journal_entries
   where legal_entity_id = v_entity and status = 'draft' and entry_date between v_month and v_end;
  v_pending := coalesce((select (last_sync_result->>'error_count')::int from public.accounting_settings
                          where tenant_id = public.current_tenant_id()), 0);
  return jsonb_build_object('ok', true, 'legal_entity_id', v_entity, 'month', to_char(v_month, 'YYYY-MM'),
    'drafts', v_drafts, 'sync_errors', v_pending,
    'sales', jsonb_build_object('paid', v_sales.paid, 'orders', v_sales.orders, 'cancelled_paid', v_sales.cancelled,
      'books', public.acct_role_movement(v_entity, 'cash_on_hand', v_month, v_end)
             + public.acct_role_movement(v_entity, 'bank', v_month, v_end)
             + public.acct_role_movement(v_entity, 'card_receivables', v_month, v_end)
             + public.acct_role_movement(v_entity, 'unidentified_receipts', v_month, v_end),
      'revenue', -(public.acct_role_movement(v_entity, 'sales_revenue_taxed', v_month, v_end)
                   + public.acct_role_movement(v_entity, 'sales_revenue_zero', v_month, v_end)
                   + public.acct_role_movement(v_entity, 'sales_revenue_exempt', v_month, v_end)
                   + public.acct_role_movement(v_entity, 'delivery_revenue', v_month, v_end)),
      'vat', -public.acct_role_movement(v_entity, 'vat_payable', v_month, v_end)),
    'cash', v_cash,
    'vat', jsonb_build_object('books', -public.acct_role_movement(v_entity, 'vat_payable', v_month, v_end),
      'invoiced', v_vat.invoiced, 'invoices', v_vat.invoices, 'credit_notes', v_vat.credit_notes),
    'payroll', jsonb_build_object('employer_cost', v_pay.employer_cost, 'runs', v_pay.runs,
      'books', (select coalesce(sum(public.acct_role_movement(v_entity, r.key, v_month, v_end)), 0)
                  from public.ledger_roles r where r.family = 'payroll' and r.expected_type = 'expense')),
    'drivers', jsonb_build_object('unpaid', v_drv.unpaid,
      'payable', public.acct_role_balance(v_entity, 'drivers_payable', v_end)),
    'finance', jsonb_build_object('revenue', v_fin.revenue, 'unpaid', v_fin.unpaid, 'delivery_fees', v_fin.delivery_fees,
      'books_revenue', -(public.acct_role_movement(v_entity, 'sales_revenue_taxed', v_month, v_end)
                         + public.acct_role_movement(v_entity, 'sales_revenue_zero', v_month, v_end)
                         + public.acct_role_movement(v_entity, 'sales_revenue_exempt', v_month, v_end)
                         + public.acct_role_movement(v_entity, 'delivery_revenue', v_month, v_end)),
      'books_vat', -public.acct_role_movement(v_entity, 'vat_payable', v_month, v_end),
      'books_returns', public.acct_role_movement(v_entity, 'sales_returns', v_month, v_end)),
    'suspense', jsonb_build_object(
      'cash_unclassified', public.acct_role_balance(v_entity, 'cash_unclassified', v_end),
      'expense_unclassified', public.acct_role_balance(v_entity, 'expense_unclassified', v_end),
      'unidentified_receipts', public.acct_role_balance(v_entity, 'unidentified_receipts', v_end)));
end $$;
revoke all on function public.acct_reconciliation(jsonb) from public, anon;
grant execute on function public.acct_reconciliation(jsonb) to authenticated;

-- F-197: con el contacto de la reserva se van las notas de sus devoluciones.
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
  v_res_receipts int := 0;
  v_res_ids    text[];
  v_uid        uuid := auth.uid();
  v_run_id     bigint;
  v_ids        uuid[];
  v_billing    int := 0;
  v_receipts   int := 0;
  v_cancelled  int := 0;
  v_other_days int;
  v_id         uuid;
  v_abandoned  uuid[];
  v_hr         jsonb;
  -- 6.9: una suscripción de un pedido abierto hace más de esto ya no avisa nada.
  c_push_days  constant int := 30;
  -- 6.5 (B6.3): las alergias guardadas en la cuenta, 24 meses sin pedidos
  -- (como los clientes frecuentes; plazo propuesto, lo confirma el abogado).
  c_allergen_months constant int := 24;
  v_allergens  int := 0;
  -- F-52 (B6.6): los plazos de la foto de lo de RRHH (se leen en el paso h).
  v_payroll_years int;
  v_health_years  int;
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
    select coalesce(array_agg(id order by id), '{}'::uuid[]) into v_abandoned
      from public.orders
     where anonymized_at is null
       and status in ('preparando', 'motorizado', 'retirada')
       -- Revisión de P4: solo los que no se cobraron. Uno cobrado y olvidado
       -- en la cocina se cerraba como cancelado y cobrado, sin devolución, y
       -- desde P4 ya no había cómo arreglarlo: lo resuelve una persona.
       and payment_status = 'pendiente'
       -- 6.1 B: una cuenta con parte pagada por el anticipo la resuelve una persona.
       and public.order_advance_applied(id) = 0
       and greatest(created_at, coalesce(reservation_at, created_at)) < now() - make_interval(days => greatest(v_other_days, 1));
    -- F-16a (B9.3): varios pedidos en una transacción devuelven stock. Primero
    -- los pedidos y después los insumos de todos, en orden de id (como
    -- cancel_unpaid_batch y create_order); si no, un pedido nuevo con los
    -- mismos insumos podía cruzarse con esta tanda.
    perform 1 from public.orders where id = any (v_abandoned) order by id for update;
    perform 1 from public.inventory_items
     where id in (select public.try_uuid(e.key)
                    from public.orders o
                    cross join lateral jsonb_each(o.stock_consumed) e
                   where o.id = any (v_abandoned) and jsonb_typeof(o.stock_consumed) = 'object'
                     and o.stock_restored_at is null)
     order by id
       for update;
    foreach v_id in array v_abandoned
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

    -- F-126 (B9.3): las notas que escribió una persona en los eventos del
    -- pedido (el motivo de «Otro motivo», el de una devolución) pueden llevar
    -- un nombre: se van con el contacto. Las del sistema (sin actor) quedan.
    update public.order_events set note = null
     where order_id = any(v_ids) and actor is not null and note is not null;
    -- F-183: el mismo texto sigue en las devoluciones, los ajustes y la
    -- bitácora del pedido: también se va (en la bitácora queda la marca).
    update public.refund_requests set note = null, decision_note = null
     where order_id = any(v_ids) and (note is not null or decision_note is not null);
    update public.order_refunds set note = null where order_id = any(v_ids) and note is not null;
    update public.order_adjustments set note = null where order_id = any(v_ids) and note is not null;
    perform public.audit_redact_free_text('order', (select array_agg(x::text) from unnest(v_ids) x));

    insert into public.order_events (order_id, event, actor, note)
    select unnest(v_ids), 'anonimizado', v_uid,
           format('Conservación (%s): datos de contacto retirados a los %s días', p_source, p_contact_days);

    -- c-bis) 6.1 B (revisión, #13): las reservas con el contacto vencido
    --    (desde su fecha; F-180: también la que sigue «abierta» porque nadie
    --    la cerró): el titular, su teléfono, las
    --    notas, los nombres de las cuentas y las notas de los pagos; los
    --    comprobantes de sus pagos, a la cola de borrado del bucket.
    insert into public.receipt_cleanup_queue (path, reason)
    select public.receipt_path(rp.receipt_url), 'retention'
      from public.reservation_payments rp
      join public.reservations r on r.id = rp.reservation_id
     where r.anonymized_at is null
       and r.reserved_at < now() - make_interval(days => p_contact_days)
       and public.receipt_path(rp.receipt_url) is not null
    on conflict (path) do nothing;
    get diagnostics v_res_receipts = row_count;
    v_receipts := v_receipts + v_res_receipts;
    update public.reservation_payments rp
       set note = null, receipt_url = null
      from public.reservations r
     where r.id = rp.reservation_id and r.anonymized_at is null
       and r.reserved_at < now() - make_interval(days => p_contact_days)
       and (rp.note is not null or rp.receipt_url is not null);
    update public.reservation_accounts a
       set name = 'Cuenta ' || a.position
      from public.reservations r
     where r.id = a.reservation_id and r.anonymized_at is null
       and r.reserved_at < now() - make_interval(days => p_contact_days);
    -- F-197: y las notas de las devoluciones de su anticipo.
    update public.reservation_refund_requests q
       set note = null, decision_note = null
      from public.reservations r
     where r.id = q.reservation_id and r.anonymized_at is null
       and r.reserved_at < now() - make_interval(days => p_contact_days)
       and (q.note is not null or q.decision_note is not null);
    with anon as (
      update public.reservations
         set holder_name = 'Cliente', holder_phone = null, notes = null, anonymized_at = now()
       where anonymized_at is null
         and reserved_at < now() - make_interval(days => p_contact_days)
      returning id)
    select coalesce(array_agg(id::text), '{}'::text[]) into v_res_ids from anon;
    -- F-183: y el motivo escrito en su bitácora.
    perform public.audit_redact_free_text('reservation', v_res_ids);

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

    -- e-bis) F-184: los topes de intentos de más de un día (además del
    --    borrado al azar de rate_limit_hit).
    delete from public.rate_limits where bucket < now() - interval '1 day';

    -- f) 6.9: las suscripciones a los avisos que quedaron vivas (un pedido
    --    cerrado sin su último aviso, o abierto hace más de un mes) terminan;
    --    queda la fila sin el endpoint ni las claves.
    update public.push_subscriptions s
       set ended_at = now(), end_reason = 'conservacion', endpoint = null, p256dh = null, auth = null
      from public.orders o
     where o.id = s.order_id and s.ended_at is null
       and (o.status in ('entregado', 'cancelada') or o.created_at < now() - make_interval(days => c_push_days));

    -- g) 6.5 (B6.3): las alergias guardadas en una cuenta que no pidió ni las
    --    cambió en el plazo (dato de salud): se borran.
    delete from public.profile_allergens a
     where a.updated_at < now() - make_interval(months => c_allergen_months)
       and not exists (select 1 from public.orders o
                        where o.customer_id = a.user_id
                          and o.created_at >= now() - make_interval(months => c_allergen_months));
    get diagnostics v_allergens = row_count;

    -- h) F-52 (B6.6): la foto de un borrador de RRHH borrado (nómina,
    --    utilidades, salidas, ausencias, turnos) dura lo que su dato: los
    --    permisos de ausencia, el plazo de salud; lo demás, el de la nómina.
    --    Si falta un parámetro legal, avisa y lo de arriba sigue (como e).
    --    Revisión de B6.6 (F-98): como hr_anonymize_expired, no toca lo de
    --    una persona con un documento retenido por un juicio (legal_hold).
    begin
      v_payroll_years := public.legal_num('payroll_record_retention_years')::int;
      v_health_years := public.legal_num('health_record_retention_years')::int;
      delete from public.deleted_rows d
       where d.table_name in ('payroll_runs', 'payroll_adjustments', 'profit_sharing_runs',
                              'employee_termination_lines', 'work_shifts', 'employee_leaves')
         and d.deleted_at < now() - make_interval(years => case when d.table_name = 'employee_leaves'
                                                               then v_health_years else v_payroll_years end)
         and not exists (
               select 1
                 from (select public.try_uuid(d.row_data->>'employee_id') as e
                       union all
                       select public.try_uuid(x->>'employee_id')
                         from jsonb_array_elements(case when jsonb_typeof(d.row_data->'slips') = 'array'
                                                        then d.row_data->'slips' else '[]'::jsonb end) x
                       union all
                       select public.try_uuid(x->>'employee_id')
                         from jsonb_array_elements(case when jsonb_typeof(d.row_data->'lines') = 'array'
                                                        then d.row_data->'lines' else '[]'::jsonb end) x
                       union all
                       select t.employee_id from public.employee_terminations t
                        where t.id = public.try_uuid(d.row_data->>'termination_id')) ids
                where ids.e is not null and public.employee_on_legal_hold(ids.e));
    exception when others then
      raise warning 'la conservación de las fotos de RRHH falló: % / %', sqlstate, sqlerrm;
      insert into public.automation_notices (jobname, message)
      values ('retention-monthly', left('La conservación de las fotos de RRHH falló: ' || sqlerrm, 300));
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
         hr_anonymized = v_hr,
         allergen_profiles_deleted = v_allergens
   where id = v_run_id;

  return jsonb_build_object('ok', true,
    'run_id', v_run_id,
    'abandoned_cancelled', v_cancelled,
    'contact_anonymized', coalesce(array_length(v_ids, 1), 0),
    'billing_anonymized', v_billing, 'receipts_queued', v_receipts, 'hr_anonymized', v_hr,
    'allergen_profiles_deleted', v_allergens);
end;
$fn$;
comment on function public.run_scheduled_retention(text, int, int) is
  'Política de conservación sin sesión (H08): la llama el job retention-monthly de pg_cron y, con admin, anonymize_old_orders. Deja una fila en retention_runs. Desde 8.2 también anonimiza lo vencido de RRHH (hr_anonymize_expired) en su propio bloque; desde 6.9 termina las suscripciones a los avisos que quedaron vivas; desde 6.5 (B6.3) borra las alergias guardadas en cuentas sin pedidos ni cambios en 24 meses; desde B6.6 (F-52) borra la foto de los borradores de RRHH borrados al vencer el plazo de su dato. F-180: el paso c-bis alcanza también la reserva abierta cuya fecha pasó el plazo. F-183: con el contacto se van los motivos escritos a mano (devoluciones, ajustes y la bitácora del pedido o la reserva). F-184: borra cada mes los topes de intentos de más de un día. F-197: también las notas de las devoluciones del anticipo de la reserva.';
revoke all on function public.run_scheduled_retention(text, int, int) from public, anon, authenticated;

-- F-197: «Eliminar mi cuenta» quita lo escrito a mano, como la conservación.
create or replace function public.delete_my_account()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_ids uuid[];
  v_res uuid[];
  v_rq  int := 0;
  v_q   int := 0;
  v_inv int := 0;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Debes iniciar sesión.');
  end if;
  -- F-155: el rol del perfil, no is_admin() (da false sin el segundo factor).
  if exists (select 1 from public.profiles where id = v_uid and role = 'admin') then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'La cuenta de administrador no se elimina desde aquí.');
  end if;
  if exists (select 1 from public.profiles where id = v_uid and role = 'personal') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Las cuentas del personal las da de baja el dueño o RRHH en Gerencia → Personal; tus registros laborales se conservan.');
  end if;

  -- F-180: sus reservas y, con sus pedidos, los de las cuentas de esas reservas.
  select coalesce(array_agg(id), '{}'::uuid[]) into v_res
    from public.reservations where customer_id = v_uid;
  select coalesce(array_agg(o.id), '{}'::uuid[]) into v_ids
    from public.orders o
   where o.customer_id = v_uid
      or o.reservation_account_id in (select a.id from public.reservation_accounts a
                                       where a.reservation_id = any(v_res));

  -- Los comprobantes contienen datos bancarios del cliente. Supabase no
  -- permite borrar objetos de Storage desde SQL (storage.protect_delete),
  -- así que se desvinculan del pedido y su ruta queda en cola para que el
  -- admin los borre por la API (panel → Datos personales).
  insert into public.receipt_cleanup_queue (path, reason)
  select public.receipt_path(payment_receipt_url), 'delete_my_account'
    from public.orders
   where id = any(v_ids)
     and public.receipt_path(payment_receipt_url) is not null
  on conflict (path) do nothing;
  get diagnostics v_q = row_count;
  -- F-180: también las capturas de los pagos de sus reservas.
  insert into public.receipt_cleanup_queue (path, reason)
  select public.receipt_path(rp.receipt_url), 'delete_my_account'
    from public.reservation_payments rp
   where rp.reservation_id = any(v_res)
     and public.receipt_path(rp.receipt_url) is not null
  on conflict (path) do nothing;
  get diagnostics v_rq = row_count;
  v_q := v_q + v_rq;

  update public.orders set
    customer_name = 'Cliente eliminado', customer_phone = null, notes = null,
    allergy_notes = null, health_consent_at = null,
    address = null, delivery_reference = null,
    billing_name = null, billing_id = null, billing_email = null, billing_address = null,
    payment_receipt_url = null,
    customer_id = null,
    anonymized_at = coalesce(anonymized_at, now())
  where id = any(v_ids);

  update public.order_items set notes = null
   where order_id = any(v_ids) and notes is not null;
  -- F-197: como la conservación (F-126, F-183): lo que escribió una persona
  -- en sus eventos, devoluciones y ajustes, y el motivo en la bitácora.
  update public.order_events set note = null
   where order_id = any(v_ids) and actor is not null and note is not null;
  update public.refund_requests set note = null, decision_note = null
   where order_id = any(v_ids) and (note is not null or decision_note is not null);
  update public.order_refunds set note = null where order_id = any(v_ids) and note is not null;
  update public.order_adjustments set note = null where order_id = any(v_ids) and note is not null;
  perform public.audit_redact_free_text('order', (select array_agg(x::text) from unnest(v_ids) x));

  -- F-180: sus reservas, como las deja la conservación (paso c-bis).
  -- F-197: con las notas de las devoluciones de su anticipo y su bitácora.
  update public.reservation_refund_requests set note = null, decision_note = null
   where reservation_id = any(v_res) and (note is not null or decision_note is not null);
  perform public.audit_redact_free_text('reservation', (select array_agg(x::text) from unnest(v_res) x));
  update public.reservation_payments set note = null, receipt_url = null
   where reservation_id = any(v_res) and (note is not null or receipt_url is not null);
  update public.reservation_accounts set name = 'Cuenta ' || position
   where reservation_id = any(v_res);
  update public.reservations
     set holder_name = 'Cliente eliminado', holder_phone = null, notes = null, customer_id = null,
         anonymized_at = coalesce(anonymized_at, now())
   where id = any(v_res);

  -- H25: las facturas electrónicas se conservan 7 años (obligación
  -- tributaria). Al borrar la cuenta pierden el vínculo (customer_id pasa a
  -- null por la llave foránea), pero no se borran.
  select count(*) into v_inv from public.electronic_invoices where customer_id = v_uid;

  delete from auth.users where id = v_uid;
  return jsonb_build_object('ok', true,
    'orders_anonymized', coalesce(array_length(v_ids, 1), 0), 'receipts_queued', v_q,
    'reservations_anonymized', coalesce(array_length(v_res, 1), 0),
    'invoices_kept', v_inv,
    'invoices_notice', case when v_inv > 0 then
      'Tus facturas electrónicas se conservan 7 años por obligación tributaria, ya sin vínculo con tu cuenta.' end);
exception when others then
  raise warning 'delete_my_account falló para %: % / %', v_uid, sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No pudimos eliminar la cuenta. Escríbenos y lo hacemos a mano.');
end;
$$;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;

-- F-198: el flujo de caja con el anticipo devuelto el día que sale.
create or replace function public.finance_cashflow(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max_days   constant int := 400;
  c_trend_days constant int := 28;
  c_horizon    constant int := 30;
  v_guard jsonb := public.finance_guard();
  v_tf timestamptz;
  v_tt timestamptz;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_days jsonb;
  v_receivable numeric;
  v_payable numeric;
  v_trend numeric;
begin
  if v_guard is not null then return v_guard; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from + 1 > c_max_days then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El rango de fechas no es válido (máximo 400 días).');
  end if;
  v_tf := p_from::timestamp at time zone 'America/Guayaquil';
  v_tt := (p_to + 1)::timestamp at time zone 'America/Guayaquil';
  with days as (
    select g::date as day from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g
  ),
  -- B6.7: un pedido cobrado suma lo que pagó ese día (su total menos lo que
  -- ya había pagado el anticipo de su reserva)...
  charged as (
    select (coalesce(o.paid_at, o.created_at) at time zone 'America/Guayaquil')::date as day,
           coalesce(o.payment_method::text, 'otro') as method,
           o.total - o.service_charge - coalesce((select sum(i.prepaid) from public.order_items i
                                where i.order_id = o.id and i.line_kind = 'normal'), 0) as amount,
           0::numeric as advance
      from public.orders o
     where o.status <> 'cancelada' and o.payment_status = 'pagada'
       and coalesce(o.paid_at, o.created_at) >= v_tf and coalesce(o.paid_at, o.created_at) < v_tt
  ),
  -- ... y el anticipo entra el día que se verifica (también si después se
  -- devuelve: F-198, la devolución sale el día que sale).
  advances as (
    select (coalesce(rp.verified_at, rp.created_at) at time zone 'America/Guayaquil')::date as day,
           rp.method::text as method, rp.amount, rp.amount as advance
      from public.reservation_payments rp
     where rp.status = 'verificado'
       and coalesce(rp.verified_at, rp.created_at) >= v_tf and coalesce(rp.verified_at, rp.created_at) < v_tt
  ),
  inflow as (
    select x.day, x.method, sum(x.amount) as amount, sum(x.advance) as advance
      from (select * from charged union all select * from advances) x
     group by 1, 2
  ),
  purchases as (
    select (pu.purchased_at at time zone 'America/Guayaquil')::date as day, sum(pu.total) as amount
      from public.purchases pu
     where pu.scope = 'restaurante' and pu.voided_at is null and pu.purchased_at >= v_tf and pu.purchased_at < v_tt
     group by 1
  ),
  expenses as (
    select d.day, sum(public.expense_amount_between(e.id, d.day, d.day)) as amount
      from days d cross join public.expenses e
     where e.scope = 'restaurante'
     group by d.day
  ),
  drivers as (
    select (dl.driver_paid_at at time zone 'America/Guayaquil')::date as day, sum(dl.driver_cost) as amount
      from public.order_delivery dl
     where dl.driver_paid_at >= v_tf and dl.driver_paid_at < v_tt
     group by 1
  ),
  -- F-198: lo devuelto del anticipo, el día que se autorizó (efectivo o transferencia).
  refunds as (
    select (q.decided_at at time zone 'America/Guayaquil')::date as day, sum(q.amount) as amount
      from public.reservation_refund_requests q
     where q.status = 'autorizada' and q.decided_at >= v_tf and q.decided_at < v_tt
     group by 1
  ),
  rows_ as (
    select d.day,
      coalesce((select jsonb_object_agg(i.method, round(i.amount, 2)) from inflow i where i.day = d.day), '{}'::jsonb) as by_method,
      coalesce((select sum(i.amount) from inflow i where i.day = d.day), 0) as inflow,
      coalesce((select sum(i.advance) from inflow i where i.day = d.day), 0) as advances,
      coalesce((select pu.amount from purchases pu where pu.day = d.day), 0) as purchases,
      coalesce((select ex.amount from expenses ex where ex.day = d.day), 0) as expenses,
      coalesce((select dr.amount from drivers dr where dr.day = d.day), 0) as drivers,
      coalesce((select rf.amount from refunds rf where rf.day = d.day), 0) as refunds
    from days d
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'day', x.day, 'by_method', x.by_method, 'inflow', round(x.inflow, 2), 'advances', round(x.advances, 2),
           'purchases', round(x.purchases, 2), 'expenses', round(x.expenses, 2), 'drivers', round(x.drivers, 2),
           'refunds', round(x.refunds, 2),
           'outflow', round(x.purchases + x.expenses + x.drivers + x.refunds, 2),
           'net', round(x.inflow - x.purchases - x.expenses - x.drivers - x.refunds, 2),
           'balance', round(x.balance, 2)
         ) order by x.day), '[]'::jsonb)
    into v_days
    from (select r.*, sum(r.inflow - r.purchases - r.expenses - r.drivers - r.refunds) over (order by r.day) as balance
            from rows_ r) x;
  -- Por cobrar: pedidos vivos sin cobrar (transferencias por verificar),
  -- menos lo que ya pagó el anticipo de su reserva (B6.7).
  select coalesce(round(sum(o.total - o.service_charge - coalesce((select sum(i.prepaid) from public.order_items i
                                                 where i.order_id = o.id and i.line_kind = 'normal'), 0)), 2), 0)
    into v_receivable
    from public.orders o where o.status <> 'cancelada' and o.payment_status <> 'pagada';
  -- Por pagar a 30 días: los gastos del restaurante que vencen y los motorizados sin pagar.
  select coalesce(round(sum(public.expense_amount_between(e.id, v_today + 1, v_today + c_horizon)), 2), 0)
    + coalesce((select round(sum(dl.driver_cost), 2) from public.order_delivery dl
                 where dl.dispatched_at is not null and dl.driver_paid_at is null and dl.driver_cost > 0), 0)
    into v_payable
    from public.expenses e where e.scope = 'restaurante';
  -- El ritmo: el neto diario promedio de los últimos 28 días del rango.
  select coalesce(avg((r->>'net')::numeric), 0) into v_trend
    from (select r from jsonb_array_elements(v_days) r order by (r->>'day') desc limit c_trend_days) x;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'data', v_days,
    'inflow', (select coalesce(round(sum((r->>'inflow')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'advances', (select coalesce(round(sum((r->>'advances')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'refunds', (select coalesce(round(sum((r->>'refunds')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'outflow', (select coalesce(round(sum((r->>'outflow')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'net', (select coalesce(round(sum((r->>'net')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'receivable', v_receivable, 'payable_30', v_payable,
    'daily_trend', round(v_trend, 2),
    'projected_30', round(v_trend * c_horizon + v_receivable - v_payable, 2));
end $$;
comment on function public.finance_cashflow(date, date) is
  'H35 (docs/38 §4): el flujo de caja por día. Desde B6.7 el anticipo de una reserva entra el día que se verifica (advances) y la cuenta cobrada suma solo lo que faltaba; lo por cobrar resta lo que ya pagó el anticipo. F-198: el anticipo devuelto sale el día que se autorizó la devolución (refunds), sin borrar su entrada.';
revoke all on function public.finance_cashflow(date, date) from public, anon;
grant execute on function public.finance_cashflow(date, date) to authenticated;
