-- =====================================================================
-- B11.5 + F-162 · El anticipo de una reserva: devolverlo en dos pasos,
-- retenerlo si el cliente no llega y no dejar reservas sin cerrar
--
-- Con un anticipo verificado, cancel_reservation respondía
-- refund_request_required («primero se devuelve»), pero la devolución no
-- existía; una reserva cobrada que nadie marcaba «Entregado» no se facturaba
-- nunca y el anticipo de quien no llegó quedaba como pasivo para siempre
-- (F-162). La política (Q-B11.3, provisional hasta el abogado): devolución
-- total hasta 48 horas antes (reservation_refund_hours); después, y si el
-- cliente no llega, el anticipo se queda, salvo que la causa sea del
-- restaurante (sin stock, un error al registrar o una reserva duplicada).
--
-- - reservation_refund_requests y request_reservation_refund: quien cobra
--   pide devolver todo el anticipo (efectivo de su turno abierto o
--   transferencia) con un motivo de la lista.
-- - decide_reservation_refund: otra persona con payments.refund (o el
--   dueño), con su contraseña, la autoriza o la rechaza. Autorizada: el
--   efectivo sale del turno (cash_movements, «refund») y la reserva y sus
--   cuentas sin empezar se cancelan con el motivo.
-- - close_no_show_reservation: pasada la hora, una reserva sin cuentas
--   cobradas ni empezadas se cierra «No llegó» y su anticipo se retiene
--   (reservations.advance_retained).
-- - reservations_closeout_daily (pg_cron, cada día): las cuentas cobradas y
--   no entregadas de días pasados van a «Ventas sin comprobante», las
--   reservas sin cerrar dejan un aviso y las devoluciones pedidas hace más
--   de 72 horas vencen.
-- - Libros: la devolución, «Anticipos de clientes» contra «Valores por
--   devolver» (el efectivo los salda con su movimiento, como en los
--   pedidos); lo retenido, contra «Anticipos retenidos» (4.2.04, otros
--   ingresos). Finanzas no cuenta el anticipo devuelto.
--
-- Idempotente y no destructiva.
-- =====================================================================

alter table public.reservations add column if not exists advance_retained numeric(12,2) not null default 0;
alter table public.reservations add column if not exists advance_retained_at timestamptz;
alter table public.reservations drop constraint if exists reservations_advance_retained_check;
alter table public.reservations add constraint reservations_advance_retained_check check (advance_retained >= 0);

create table if not exists public.reservation_refund_requests (
  id               uuid primary key default gen_random_uuid(),
  tenant_id        uuid not null default public.current_tenant_id() references public.tenants(id),
  branch_id        uuid not null references public.branches(id),
  reservation_id   uuid not null references public.reservations(id),
  amount           numeric(12,2) not null check (amount > 0),
  method           text not null check (method in ('efectivo', 'transferencia')),
  reason_code      text not null check (reason_code ~ '^[a-z_]{1,40}$'),
  note             text check (note is null or char_length(note) <= 300),
  cash_session_id  uuid references public.cash_sessions(id),
  requested_by     uuid not null references auth.users(id),
  requested_at     timestamptz not null default now(),
  status           text not null default 'pendiente'
                   check (status in ('pendiente', 'autorizada', 'rechazada', 'vencida')),
  decided_by       uuid references auth.users(id),
  decided_at       timestamptz,
  decision_note    text check (decision_note is null or char_length(decision_note) <= 300),
  cash_movement_id uuid references public.cash_movements(id),
  constraint reservation_refund_requests_decided check ((status = 'pendiente') = (decided_at is null)),
  constraint reservation_refund_requests_cash check ((method = 'efectivo') = (cash_session_id is not null))
);
create unique index if not exists reservation_refund_requests_one_pending
  on public.reservation_refund_requests (reservation_id) where status = 'pendiente';
create index if not exists reservation_refund_requests_tenant_idx
  on public.reservation_refund_requests (tenant_id, status, requested_at);
alter table public.reservation_refund_requests enable row level security;
revoke all on public.reservation_refund_requests from public, anon, authenticated;
grant select on public.reservation_refund_requests to authenticated;
drop policy if exists reservation_refund_requests_staff_select on public.reservation_refund_requests;
create policy reservation_refund_requests_staff_select on public.reservation_refund_requests
  for select to authenticated
  using (tenant_id = (select public.current_tenant_id())
         and ((select public.is_admin())
              or public.has_permission('payments.refund', branch_id)
              or public.has_permission('payments.confirm', branch_id)));
comment on table public.reservation_refund_requests is
  'B11.5: la devolución del anticipo de una reserva en dos pasos: quien cobra la pide (request_reservation_refund) y otra persona con payments.refund, o el dueño, la autoriza o la rechaza (decide_reservation_refund). Se escribe solo por esas RPC.';

-- El anticipo que la reserva tiene hoy: lo verificado menos lo devuelto.
create or replace function public.reservation_advance_net(p_reservation uuid)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select greatest(0,
           coalesce((select sum(p.amount) from public.reservation_payments p
                      where p.reservation_id = p_reservation and p.status = 'verificado'), 0)
         - coalesce((select sum(q.amount) from public.reservation_refund_requests q
                      where q.reservation_id = p_reservation and q.status = 'autorizada'), 0))::numeric(12,2);
$$;
revoke all on function public.reservation_advance_net(uuid) from public, anon, authenticated;
comment on function public.reservation_advance_net(uuid) is
  'B11.5: el anticipo que tiene la reserva: sus pagos verificados menos las devoluciones autorizadas. Interna.';

-- Lo que impide devolver el anticipo o cerrar como «No llegó»: una cuenta
-- cobrada o empezada, o una transferencia por verificar (null si nada).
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
                    and (o.payment_status <> 'pendiente' or public.order_kitchen_started(o)))
      then 'Una cuenta ya se cobró o la cocina ya la empezó: el cliente llegó y se resuelve desde su tarjeta.'
  end;
$$;
revoke all on function public.reservation_money_blocker(uuid) from public, anon, authenticated;

-- Cancela la reserva y sus cuentas sin empezar con un motivo de la lista.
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
              where a.reservation_id = p_reservation and o.status <> 'cancelada' for update of o loop
    update public.orders
       set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = p_code, cancelled_by = auth.uid()
     where id = v_o.id;
    v_n := v_n + 1;
  end loop;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  return v_n;
end $$;
revoke all on function public.reservation_cancel_accounts(uuid, text, text) from public, anon, authenticated;

create or replace function public.request_reservation_refund(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max     constant int := 300;
  c_default_hours constant int := 48;
  c_ours         constant text[] := array['out_of_stock', 'entry_error', 'duplicate'];
  v_res     public.reservations%rowtype;
  v_code    text := nullif(p->>'reason_code', '');
  v_note    text := nullif(btrim(coalesce(p->>'note', '')), '');
  v_method  text := p->>'method';
  v_amount  numeric(12,2);
  v_hours   int;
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
  if v_res.status <> 'abierta' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva ya no está abierta.');
  end if;
  v_problem := public.reservation_money_blocker(v_res.id);
  if v_problem is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_problem);
  end if;
  v_amount := public.reservation_advance_net(v_res.id);
  if v_amount <= 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esta reserva no tiene un anticipo que devolver: cancélala directamente.');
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
  -- La política (Q-B11.3): hasta las horas de reservation_refund_hours antes,
  -- se devuelve todo; después, solo si la causa es del restaurante.
  v_hours := coalesce(public.try_int((select value #>> '{}' from public.app_settings
                                        where key = 'reservation_refund_hours')), c_default_hours);
  if v_res.reserved_at - now() < make_interval(hours => v_hours) and not (v_code = any(c_ours)) then
    return jsonb_build_object('ok', false, 'error', 'policy',
      'message', format('Faltan menos de %s horas para la reserva: según la política, el anticipo ya no se devuelve, salvo que la causa sea del restaurante (sin stock, un error al registrar o una reserva duplicada).', v_hours));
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
  'B11.5: pide devolver todo el anticipo de una reserva abierta sin cuentas cobradas ni empezadas (en efectivo, de tu turno abierto, o por transferencia), con un motivo de la lista. Hasta reservation_refund_hours (48) antes; después, solo si la causa es del restaurante (policy). La decide otra persona (decide_reservation_refund).';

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
  v_approve boolean := coalesce((p->>'approve')::boolean, false);
  v_note    text := nullif(btrim(coalesce(p->>'note', '')), '');
  v_problem text;
  v_mov     uuid;
  v_n       int;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local autoriza devoluciones.');
  end if;
  select * into v_req from public.reservation_refund_requests
   where id = public.try_uuid(p->>'request_id') and tenant_id = public.current_tenant_id() for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa devolución no existe.');
  end if;
  if not public.is_admin() then
    if v_req.requested_by = auth.uid() then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'Quien pidió la devolución no la autoriza: la autoriza otra persona con permiso, o el dueño.');
    end if;
    if not public.has_permission('payments.refund', v_req.branch_id) then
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
      jsonb_build_object('request_id', v_req.id, 'requested_by', v_req.requested_by, 'reason', v_note));
    return jsonb_build_object('ok', true, 'approved', false, 'reservation_id', v_req.reservation_id);
  end if;

  -- ¿Sigue valiendo lo que se pidió?
  select * into v_res from public.reservations where id = v_req.reservation_id for update;
  v_problem := case
    when v_res.status <> 'abierta' then 'La reserva ya no está abierta.'
    else public.reservation_money_blocker(v_res.id) end;
  if v_problem is null and public.reservation_advance_net(v_res.id) <> v_req.amount then
    v_problem := 'El anticipo de la reserva cambió desde que se pidió la devolución: pídela de nuevo.';
  end if;
  if v_problem is null and v_req.method = 'efectivo'
     and (select s.status from public.cash_sessions s where s.id = v_req.cash_session_id for update) is distinct from 'open' then
    v_problem := 'El turno de caja del que iba a salir el efectivo ya cerró: pide la devolución de nuevo desde un turno abierto.';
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
            v_req.requested_by, false, auth.uid(), now())
    returning id into v_mov;
  end if;
  update public.reservation_refund_requests
     set status = 'autorizada', decided_by = auth.uid(), decided_at = now(), decision_note = left(v_note, c_note_max),
         cash_movement_id = v_mov
   where id = v_req.id;
  v_n := public.reservation_cancel_accounts(v_res.id, v_req.reason_code, v_req.note);
  update public.reservations
     set status = 'cancelada', cancelled_at = now(), cancelled_by = auth.uid(), cancel_reason_code = v_req.reason_code,
         updated_at = now()
   where id = v_res.id;
  perform public.log_audit('reservation.refund_approved', 'reservation', v_res.id::text,
    jsonb_build_object('request_id', v_req.id, 'requested_by', v_req.requested_by, 'amount', v_req.amount,
                       'method', v_req.method, 'reason_code', v_req.reason_code, 'reason', v_req.note,
                       'orders', v_n));
  return jsonb_build_object('ok', true, 'approved', true, 'reservation_id', v_res.id, 'amount', v_req.amount,
                            'orders', v_n);
end $$;
revoke all on function public.decide_reservation_refund(jsonb) from public, anon;
grant execute on function public.decide_reservation_refund(jsonb) to authenticated;
comment on function public.decide_reservation_refund(jsonb) is
  'B11.5: autoriza (con la contraseña de quien autoriza; nadie decide lo que pidió, salvo el dueño) o rechaza con nota la devolución del anticipo. Autorizada: el efectivo sale del turno fijado al pedirla y la reserva y sus cuentas se cancelan con el motivo; si algo cambió, queda vencida.';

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
  if v_res.status <> 'abierta' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva ya no está abierta.');
  end if;
  if v_res.reserved_at > now() then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La hora de la reserva todavía no llega: «No llegó» se marca después.');
  end if;
  v_problem := public.reservation_money_blocker(v_res.id);
  if v_problem is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_problem);
  end if;
  if exists (select 1 from public.reservation_refund_requests where reservation_id = v_res.id and status = 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Hay una devolución pedida para esta reserva: primero se autoriza o se rechaza.');
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;
  v_amount := public.reservation_advance_net(v_res.id);
  v_n := public.reservation_cancel_accounts(v_res.id, 'no_show', v_note);
  update public.reservations
     set status = 'cancelada', cancelled_at = now(), cancelled_by = auth.uid(), cancel_reason_code = 'no_show',
         advance_retained = v_amount, advance_retained_at = case when v_amount > 0 then now() end,
         updated_at = now()
   where id = v_res.id;
  perform public.log_audit('reservation.no_show', 'reservation', v_res.id::text,
    jsonb_build_object('advance_retained', v_amount, 'orders', v_n, 'reason', left(v_note, c_note_max)));
  return jsonb_build_object('ok', true, 'reservation_id', v_res.id, 'advance_retained', v_amount, 'orders', v_n);
end $$;
revoke all on function public.close_no_show_reservation(jsonb) from public, anon;
grant execute on function public.close_no_show_reservation(jsonb) to authenticated;
comment on function public.close_no_show_reservation(jsonb) is
  'B11.5 (F-162): pasada la hora, cierra como «No llegó» una reserva abierta sin cuentas cobradas ni empezadas (con la contraseña de quien autoriza): sus cuentas se cancelan y el anticipo se retiene (advance_retained), según la política Q-B11.3.';

-- F-162: el cierre diario de las reservas de días pasados.
create or replace function public.reservations_closeout_daily()
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_after      constant interval := interval '12 hours';
  c_refund_ttl constant interval := interval '72 hours';
  v_sales   int := 0;
  v_open    int := 0;
  v_expired int := 0;
  v_tenant  record;
begin
  -- Las cuentas cobradas y no entregadas: a «Ventas sin comprobante».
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
  on conflict (order_id) do nothing;
  get diagnostics v_sales = row_count;
  -- Las devoluciones pedidas que nadie decidió.
  update public.reservation_refund_requests
     set status = 'vencida', decided_at = now(),
         decision_note = 'Nadie la autorizó ni la rechazó en 72 horas: si todavía hace falta, se pide de nuevo.'
   where status = 'pendiente' and requested_at < now() - c_refund_ttl;
  get diagnostics v_expired = row_count;
  -- Las reservas de días pasados sin cerrar: un aviso por negocio.
  for v_tenant in
    select r.tenant_id, count(*) as n
      from public.reservations r
     where r.status = 'abierta' and r.reserved_at < now() - c_after
       -- Un aviso al día, no uno por corrida.
       and not exists (select 1 from public.automation_notices x
                        where x.tenant_id = r.tenant_id and x.jobname = 'reservations-closeout-daily'
                          and x.created_at > now() - interval '20 hours')
     group by r.tenant_id
  loop
    insert into public.automation_notices (tenant_id, jobname, message)
    values (v_tenant.tenant_id, 'reservations-closeout-daily',
            left(format('Hay %s reservas de días pasados sin cerrar: márcalas «Entregado», ciérralas como «No llegó» o devuelve el anticipo (Órdenes → Reservas).', v_tenant.n), 300));
    v_open := v_open + v_tenant.n;
  end loop;
  return jsonb_build_object('ok', true, 'uninvoiced', v_sales, 'open_past', v_open, 'refunds_expired', v_expired);
end $$;
revoke all on function public.reservations_closeout_daily() from public, anon, authenticated;
comment on function public.reservations_closeout_daily() is
  'F-162 (B11.5): la tarea reservations-closeout-daily: las cuentas de reserva cobradas y no entregadas de días pasados van a «Ventas sin comprobante», las reservas pasadas sin cerrar dejan un aviso y las devoluciones del anticipo pedidas hace más de 72 horas vencen.';

do $$
begin
  if not exists (select 1 from cron.job where jobname = 'reservations-closeout-daily' and username = current_user) then
    perform cron.schedule('reservations-closeout-daily', '0 10 * * *', $c$select public.reservations_closeout_daily()$c$);
  end if;
end $$;

-- Los libros: la devolución y lo retenido.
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
      jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_q.branch_id, 'amt', -v_q.amount));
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
  'B11.5: el asiento de una devolución del anticipo autorizada: «Anticipos de clientes» contra «Valores por devolver»; en efectivo, su movimiento de caja salda el pasivo (como en los pedidos). Interna.';

create or replace function public.acct_reservation_retained_target(p_reservation uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_r      public.reservations%rowtype;
  v_entity uuid;
  v_bname  text;
  v_lines  jsonb := '[]'::jsonb;
begin
  select * into v_r from public.reservations where id = p_reservation;
  if not found then
    return null;
  end if;
  select b.legal_entity_id, b.name into v_entity, v_bname from public.branches b where b.id = v_r.branch_id;
  if v_r.advance_retained > 0 then
    v_lines := jsonb_build_array(
      jsonb_build_object('key', 'customer_advances', 'branch_id', v_r.branch_id, 'amt', v_r.advance_retained),
      jsonb_build_object('key', 'retained_advances', 'branch_id', v_r.branch_id, 'amt', -v_r.advance_retained));
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_r.branch_id, 'family', 'sales',
    'group', 'sales:' || v_r.branch_id,
    'memo', 'Ventas cobradas y cambios del {date} · ' || coalesce(v_bname, ''),
    'date', (coalesce(v_r.advance_retained_at, v_r.cancelled_at, v_r.created_at) at time zone 'America/Guayaquil')::date,
    'change_date', (coalesce(v_r.advance_retained_at, v_r.cancelled_at, v_r.created_at) at time zone 'America/Guayaquil')::date,
    'lines', v_lines,
    'state', jsonb_build_object('code', 'N-' || upper(left(v_r.id::text, 8)), 'amount', v_r.advance_retained));
end $$;
revoke all on function public.acct_reservation_retained_target(uuid) from public, anon, authenticated;
comment on function public.acct_reservation_retained_target(uuid) is
  'B11.5 (F-162): el asiento del anticipo retenido de una reserva cerrada como «No llegó»: «Anticipos de clientes» contra «Anticipos retenidos» (4.2.04, otros ingresos). Interna.';

insert into public.ledger_roles (key, expected_type, is_suspense, family, sort_order)
values ('retained_advances', 'income', false, 'sales', 61)
on conflict (key) do update set expected_type = excluded.expected_type, family = excluded.family,
  sort_order = excluded.sort_order;

create or replace function public.acct_source_target(p_type text, p_id text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_t     jsonb;
  v_state jsonb;
  v_start date := (select start_date from public.accounting_settings where tenant_id = public.current_tenant_id());
  v_any   boolean := exists (select 1 from public.journal_source_postings sp
                              where sp.tenant_id = public.current_tenant_id() and sp.source_type = p_type
                                and sp.source_id = p_id);
begin
  v_t := case p_type
    when 'order' then public.acct_order_target(public.try_uuid(p_id))
    when 'driver_cost' then public.acct_driver_cost_target(public.try_uuid(p_id))
    when 'cash_movement' then public.acct_cash_movement_target(public.try_uuid(p_id))
    when 'cash_close' then public.acct_cash_close_target(public.try_uuid(p_id))
    when 'purchase' then public.acct_purchase_target(public.try_uuid(p_id))
    when 'expense' then public.acct_expense_target(p_id)
    when 'payroll_run' then public.acct_payroll_target(p_id)
    when 'termination' then public.acct_termination_target(public.try_uuid(p_id))
    when 'profit_sharing' then public.acct_profit_sharing_target(public.try_uuid(p_id))
    -- G15b: la depreciación de un mes cerrado, una baja o el impuesto diferido.
    when 'depreciation_period' then public.acct_depreciation_target(public.try_uuid(p_id))
    when 'asset_event' then public.acct_asset_event_target(p_id)
    -- H34: el costo de ventas de un día (método perpetuo).
    when 'inventory_day' then public.acct_inventory_day_target(p_id)
    -- 6.1 B: un pago de la reserva (el anticipo).
    when 'reservation_payment' then public.acct_reservation_payment_target(public.try_uuid(p_id))
    -- B11.5: la devolución del anticipo y lo retenido cuando el cliente no llegó.
    when 'reservation_refund' then public.acct_reservation_refund_target(public.try_uuid(p_id))
    when 'reservation_retained' then public.acct_reservation_retained_target(public.try_uuid(p_id))
  end;
  if v_t is null then
    if not v_any then
      return null;
    end if;
    select sp.state into v_state from public.journal_source_postings sp
     where sp.tenant_id = public.current_tenant_id() and sp.source_type = p_type and sp.source_id = p_id
     order by sp.created_at desc limit 1;
    return jsonb_build_object('entity', null, 'branch', v_state->>'branch', 'family', v_state->>'family',
      'group', v_state->>'group', 'memo', v_state->>'memo',
      'change_date', case when p_type in ('order', 'driver_cost')
                          then (select (max(e.at) at time zone 'America/Guayaquil')::date from public.order_events e
                                 where e.order_id = public.try_uuid(p_id)) end,
      'lines', '[]'::jsonb, 'state', jsonb_build_object('deleted', true));
  end if;
  if v_start is null or (public.try_date(v_t->>'date') < v_start and not v_any) then
    return null;
  end if;
  return v_t;
end $$;

revoke all on function public.acct_source_target(text, text) from public, anon, authenticated;

create or replace function public.acct_generate_core(p_from date, p_to date, p_after text default null,
                                                     p_limit int default null)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_errors constant int := 50;
  v_s         public.accounting_settings%rowtype;
  v_after_t   text := split_part(p_after, ':', 1);
  v_after_id  text := substr(p_after, strpos(p_after, ':') + 1);
  v_last      text;
  v_more      boolean := false;
  v_done      int := 0;
  v_today     date := (now() at time zone 'America/Guayaquil')::date;
  v_tenant    uuid := public.current_tenant_id();
  v_from      date;
  v_to        date;
  v_tf        timestamptz;
  v_tt        timestamptz;
  v_missing   text;
  v_src       record;
  v_r         text;
  v_j         jsonb;
  v_touched   uuid[] := '{}';
  v_synced    int := 0;
  v_unchanged int := 0;
  v_skipped   int := 0;
  v_nerr      int := 0;
  v_errors    jsonb := '[]'::jsonb;
begin
  select * into v_s from public.accounting_settings where tenant_id = v_tenant;
  if v_s.start_date is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Primero el dueño pone la fecha de inicio de los libros (Contabilidad → Periodos).');
  end if;
  select string_agg(r.key, ', ' order by r.sort_order) into v_missing from public.ledger_roles r
   where not exists (select 1 from public.ledger_role_accounts m where m.tenant_id = v_tenant and m.role = r.key);
  if v_missing is not null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', format('Asigna una cuenta a cada rol del sistema (Contabilidad → Plan de cuentas): falta %s.', v_missing));
  end if;
  -- Una corrida a la vez (la del cron, la del botón y la del cierre).
  perform pg_advisory_xact_lock(hashtext('ojo.acct_generate:' || v_tenant::text));
  v_from := greatest(p_from, v_s.start_date);
  v_to := least(p_to, v_today);
  if v_to >= v_from then
    v_tf := v_from::timestamp at time zone 'America/Guayaquil';
    v_tt := (v_to + 1)::timestamp at time zone 'America/Guayaquil';
    for v_src in
      with months as (
        select g::date as m from generate_series(date_trunc('month', v_from::timestamp),
                                                 date_trunc('month', v_to::timestamp), interval '1 month') g
         where (g + interval '1 month')::date - 1 <= v_to)
      select x.t, x.id from (
        select 'order'::text as t, o.id::text as id from public.orders o
         where o.payment_status <> 'pendiente'
           and coalesce(o.paid_at, o.created_at) >= v_tf and coalesce(o.paid_at, o.created_at) < v_tt
        union select 'order', e.order_id::text from public.order_events e
         where e.at >= v_tf and e.at < v_tt
           and (exists (select 1 from public.orders o where o.id = e.order_id)
                or exists (select 1 from public.journal_source_postings sp
                            where sp.tenant_id = v_tenant and sp.source_type = 'order'
                              and sp.source_id = e.order_id::text))
        union select 'driver_cost', d.order_id::text from public.order_delivery d
         where d.tenant_id = v_tenant and d.dispatched_at >= v_tf and d.dispatched_at < v_tt
        union select 'driver_cost', e.order_id::text from public.order_events e
         where e.at >= v_tf and e.at < v_tt and e.event in ('estado', 'eliminado')
           and (exists (select 1 from public.order_delivery d
                         where d.order_id = e.order_id and d.dispatched_at is not null)
                or exists (select 1 from public.journal_source_postings sp
                            where sp.tenant_id = v_tenant and sp.source_type = 'driver_cost'
                              and sp.source_id = e.order_id::text))) x
       -- Un pedido aprobado después de su último cambio (eventos y facturas) no cambió
       -- (estrictamente después: en una misma transacción now() no avanza).
       where x.t <> 'order'
          or not exists (select 1 from public.journal_source_postings sp
                           join public.journal_entries je on je.id = sp.entry_id and je.status = 'posted'
                          where sp.tenant_id = v_tenant and sp.source_type = 'order' and sp.source_id = x.id
                            and sp.created_at > greatest(
                                  coalesce((select max(ev.at) from public.order_events ev
                                             where ev.order_id = public.try_uuid(x.id)), sp.created_at),
                                  coalesce((select max(greatest(i.created_at, i.authorized_at))
                                              from public.electronic_invoices i
                                             where i.order_id = public.try_uuid(x.id)), sp.created_at)))
      -- 6.1 B: los pagos de las reservas verificados o revisados en el rango.
      union select 'reservation_payment', p.id::text from public.reservation_payments p
        join public.reservations r on r.id = p.reservation_id
       where r.tenant_id = v_tenant
         and ((p.verified_at >= v_tf and p.verified_at < v_tt) or (p.created_at >= v_tf and p.created_at < v_tt))
      -- B11.5: las devoluciones del anticipo decididas y lo retenido en el rango.
      union select 'reservation_refund', q.id::text from public.reservation_refund_requests q
       where q.tenant_id = v_tenant and q.decided_at >= v_tf and q.decided_at < v_tt
      union select 'reservation_retained', r.id::text from public.reservations r
       where r.tenant_id = v_tenant and r.advance_retained_at >= v_tf and r.advance_retained_at < v_tt
      union select 'cash_movement', m.id::text from public.cash_movements m
       where m.tenant_id = v_tenant
         and ((m.created_at >= v_tf and m.created_at < v_tt) or (m.approved_at >= v_tf and m.approved_at < v_tt)
              or (m.rejected_at >= v_tf and m.rejected_at < v_tt))
      union select 'cash_close', s.id::text from public.cash_sessions s
       where s.tenant_id = v_tenant and s.status = 'closed' and s.closed_at >= v_tf and s.closed_at < v_tt
      union select 'purchase', p.id::text from public.purchases p
       where (p.purchased_at >= v_tf and p.purchased_at < v_tt) or (p.created_at >= v_tf and p.created_at < v_tt)
      union select 'expense', e.id::text || ':' || to_char(mo.m, 'YYYY-MM') from public.expenses e cross join months mo
       where e.scope = 'restaurante' and e.start_date <= (mo.m + interval '1 month')::date - 1
         and (e.end_date is null or e.end_date >= mo.m)
      union select 'expense', sp.source_id from public.journal_source_postings sp cross join months mo
       where sp.tenant_id = v_tenant and sp.source_type = 'expense' and split_part(sp.source_id, ':', 2) = to_char(mo.m, 'YYYY-MM')
      union select 'payroll_run', r.id::text || ':' || coalesce(sl.snapshot->>'legal_entity_id', b.legal_entity_id::text)
        from public.payroll_runs r join public.payroll_slips sl on sl.run_id = r.id
        join public.branches b on b.id = sl.branch_id
       where r.tenant_id = v_tenant and r.status = 'closed'
         and ((r.period + interval '1 month')::date - 1 between v_from and v_to
              or (r.closed_at >= v_tf and r.closed_at < v_tt))
      union select 'termination', t.id::text from public.employee_terminations t
       where t.tenant_id = v_tenant and t.status in ('approved', 'paid', 'cancelled')
         and (t.terminated_on between v_from and v_to or (t.approved_at >= v_tf and t.approved_at < v_tt)
              or (t.paid_at >= v_tf and t.paid_at < v_tt) or (t.cancelled_at >= v_tf and t.cancelled_at < v_tt))
      union select 'profit_sharing', r.id::text from public.profit_sharing_runs r
       where r.tenant_id = v_tenant and r.status in ('approved', 'paid')
         and (make_date(r.fiscal_year, 12, 31) between v_from and v_to
              or (r.approved_at >= v_tf and r.approved_at < v_tt))
      -- G15b: los meses de depreciación cerrados (por su último día o por
      -- cuándo se cerraron), las bajas y los cierres del ejercicio.
      union select 'depreciation_period', dp.id::text from public.depreciation_periods dp
       where dp.tenant_id = v_tenant
         and (((dp.period + interval '1 month' - interval '1 day')::date between v_from and v_to)
              or (dp.closed_at >= v_tf and dp.closed_at < v_tt))
      union select 'asset_event', 'disposal:' || d.asset_id from public.asset_disposals d
       where d.tenant_id = v_tenant
         and (d.disposed_on between v_from and v_to or (d.created_at >= v_tf and d.created_at < v_tt))
      union select 'asset_event', 'deferred:' || y.id from public.asset_year_closes y
       where y.tenant_id = v_tenant
         and (make_date(y.fiscal_year, 12, 31) between v_from and v_to
              or (y.closed_at >= v_tf and y.closed_at < v_tt))
      -- H34: los días con salidas o devoluciones de inventario (costo de ventas).
      union select 'inventory_day', to_char(m.at at time zone 'America/Guayaquil', 'YYYY-MM-DD')
        from public.inventory_movements m
       where m.tenant_id = v_tenant and m.kind in ('venta', 'merma', 'ajuste', 'devolucion', 'cortesia')
         and m.at >= v_tf and m.at < v_tt
      -- Lo pendiente se recalcula siempre (una cuenta reasignada, un cambio).
      union select sp.source_type, sp.source_id from public.journal_source_postings sp
        join public.journal_entries e on e.id = sp.entry_id
       where e.tenant_id = v_tenant and e.status = 'draft'
      -- Lo que contabilidad clasificó en el rango (de un gasto, cada mes que tenga).
      union select x.source_type, x.source_id::text from public.journal_source_accounts x
       where x.tenant_id = v_tenant and x.source_type <> 'expense' and x.set_at >= v_tf and x.set_at < v_tt
      union select 'expense', sp.source_id from public.journal_source_postings sp
        join public.journal_source_accounts x on x.tenant_id = sp.tenant_id and x.source_type = 'expense'
                                             and split_part(sp.source_id, ':', 1) = x.source_id::text
       where sp.tenant_id = v_tenant and sp.source_type = 'expense' and x.set_at >= v_tf and x.set_at < v_tt
      -- Lo borrado (o la compra anulada, R6b-2) que quedó en los libros se
      -- revierte con lo guardado.
      union select sp.source_type, sp.source_id from public.journal_source_postings sp
       where sp.tenant_id = v_tenant
         and ((sp.source_type = 'order' and not exists (select 1 from public.orders o where o.id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'driver_cost'
                  and not exists (select 1 from public.order_delivery d where d.order_id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'purchase'
                  and not exists (select 1 from public.purchases p where p.id = public.try_uuid(sp.source_id)
                                                                      and p.voided_at is null))
              or (sp.source_type = 'cash_movement'
                  and not exists (select 1 from public.cash_movements m where m.id = public.try_uuid(sp.source_id))))
      order by 1, 2
    loop
      continue when p_after is not null and (v_src.t, v_src.id) <= (v_after_t, v_after_id);
      if p_limit is not null and v_done >= p_limit then
        v_more := true;
        exit;
      end if;
      v_done := v_done + 1;
      v_last := v_src.t || ':' || v_src.id;
      begin
        v_j := public.acct_sync_one(v_src.t, v_src.id, true);
        v_r := v_j->>'result';
        v_touched := v_touched || array(select (x #>> '{}')::uuid
                                          from jsonb_array_elements(coalesce(v_j->'touched', '[]'::jsonb)) x);
        if v_r = 'synced' then v_synced := v_synced + 1;
        elsif v_r = 'unchanged' then v_unchanged := v_unchanged + 1;
        else v_skipped := v_skipped + 1; end if;
      exception when others then
        v_nerr := v_nerr + 1;
        if v_nerr <= c_max_errors then
          v_errors := v_errors || jsonb_build_object('source_type', v_src.t, 'source_id', v_src.id, 'message', sqlerrm);
        end if;
      end;
    end loop;
    -- Las líneas de cada borrador tocado, una sola vez (no por cada origen).
    perform public.acct_rebuild_entry_lines(x) from (select distinct unnest(v_touched) as x) u;
  end if;
  return jsonb_build_object('ok', true, 'from', v_from, 'to', v_to, 'synced', v_synced, 'unchanged', v_unchanged,
    'skipped', v_skipped, 'error_count', v_nerr, 'errors', v_errors,
    'next', case when v_more then v_last end,
    'drafts', (select count(*) from public.journal_entries
                where tenant_id = v_tenant and origin = 'auto' and status = 'draft'));
end $$;

revoke all on function public.acct_generate_core(date, date, text, int) from public, anon, authenticated;

create or replace function public.acct_seed_chart(p_tenant uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_a record;
  v_id uuid;
begin
  insert into public.accounting_settings (tenant_id) values (p_tenant) on conflict (tenant_id) do nothing;
  -- Agrega solo lo que falta: una cuenta cuyo código ya existe no se toca
  -- (el contador puede haberla cambiado) y un rol ya asignado tampoco. Así
  -- una migración posterior suma sus cuentas nuevas a los planes de siempre.
  for v_a in
    select * from (values
      ('1', 'Activo', null, 'asset', 'current', false, null),
      ('1.1', 'Activo corriente', '1', 'asset', 'current', false, null),
      ('1.1.01', 'Caja', '1.1', 'asset', 'current', true, 'cash_on_hand'),
      ('1.1.02', 'Efectivo por depositar', '1.1', 'asset', 'current', true, 'cash_in_transit'),
      ('1.1.03', 'Bancos', '1.1', 'asset', 'current', true, 'bank'),
      ('1.1.04', 'Tarjetas por cobrar', '1.1', 'asset', 'current', true, 'card_receivables'),
      ('1.1.05', 'Anticipos a empleados', '1.1', 'asset', 'current', true, 'employee_advances'),
      ('1.1.06', 'Inventario de alimentos y bebidas', '1.1', 'asset', 'current', true, 'food_inventory'),
      ('1.1.07', 'IVA en compras (crédito tributario)', '1.1', 'asset', 'current', true, 'vat_credit'),
      ('1.1.90', 'Cobros por identificar', '1.1', 'asset', 'current', true, 'unidentified_receipts'),
      ('1.1.91', 'Movimientos de caja por clasificar', '1.1', 'asset', 'current', true, 'cash_unclassified'),
      ('1.2', 'Activo no corriente', '1', 'asset', 'non_current', false, null),
      ('1.2.01', 'Propiedad, planta y equipo', '1.2', 'asset', 'non_current', true, null),
      ('1.2.02', 'Activo por impuesto diferido', '1.2', 'asset', 'non_current', true, 'deferred_tax_asset'),
      ('2', 'Pasivo', null, 'liability', 'current', false, null),
      ('2.1', 'Pasivo corriente', '2', 'liability', 'current', false, null),
      ('2.1.01', 'Proveedores por pagar', '2.1', 'liability', 'current', true, 'suppliers_payable'),
      ('2.1.02', 'Compras por conciliar', '2.1', 'liability', 'current', true, 'purchases_clearing'),
      ('2.1.03', 'Gastos por pagar', '2.1', 'liability', 'current', true, 'expenses_payable'),
      ('2.1.04', 'Motorizados por pagar', '2.1', 'liability', 'current', true, 'drivers_payable'),
      ('2.1.05', 'IVA en ventas por pagar', '2.1', 'liability', 'current', true, 'vat_payable'),
      ('2.1.06', 'Retenciones del IR en relación de dependencia por pagar', '2.1', 'liability', 'current', true,
       'ir_withholding_payable'),
      ('2.1.07', 'IESS por pagar', '2.1', 'liability', 'current', true, 'iess_payable'),
      ('2.1.08', 'Sueldos por pagar', '2.1', 'liability', 'current', true, 'salaries_payable'),
      ('2.1.09', 'Décimo tercero por pagar', '2.1', 'liability', 'current', true, 'd13_payable'),
      ('2.1.10', 'Décimo cuarto por pagar', '2.1', 'liability', 'current', true, 'd14_payable'),
      ('2.1.11', 'Provisión de vacaciones', '2.1', 'liability', 'current', true, 'vacation_provision'),
      ('2.1.12', 'Descuentos de nómina por pagar', '2.1', 'liability', 'current', true, 'payroll_other_payable'),
      ('2.1.13', 'Propinas y 10 % por distribuir', '2.1', 'liability', 'current', true, 'tips_payable'),
      ('2.1.14', 'Valores por devolver a clientes', '2.1', 'liability', 'current', true, 'customer_refunds_payable'),
      ('2.1.15', 'Participación de trabajadores por pagar', '2.1', 'liability', 'current', true,
       'profit_sharing_payable'),
      ('2.1.16', 'Anticipos de clientes', '2.1', 'liability', 'current', true, 'customer_advances'),
      ('2.1.17', 'Servicio por distribuir al personal', '2.1', 'liability', 'current', true, 'service_charge_payable'),
      ('3', 'Patrimonio', null, 'equity', 'equity', false, null),
      ('3.1', 'Capital o patrimonio del propietario', '3', 'equity', 'equity', true, 'opening_balance_equity'),
      ('3.2', 'Resultados acumulados', '3', 'equity', 'equity', true, 'retained_earnings'),
      ('3.3', 'Resultado del ejercicio', '3', 'equity', 'equity', true, 'current_year_result'),
      ('4', 'Ingresos', null, 'income', 'operating_income', false, null),
      ('4.1', 'Ingresos de actividades ordinarias', '4', 'income', 'operating_income', false, null),
      ('4.1.01', 'Ventas con tarifa general de IVA', '4.1', 'income', 'operating_income', true, 'sales_revenue_taxed'),
      ('4.1.02', 'Ventas con tarifa 0 %', '4.1', 'income', 'operating_income', true, 'sales_revenue_zero'),
      ('4.1.03', 'Ventas no objeto o exentas de IVA', '4.1', 'income', 'operating_income', true, 'sales_revenue_exempt'),
      ('4.1.04', 'Ingresos por servicio de entrega', '4.1', 'income', 'operating_income', true, 'delivery_revenue'),
      ('4.1.09', '(−) Devoluciones en ventas', '4.1', 'income', 'operating_income', true, 'sales_returns'),
      ('4.2', 'Otros ingresos', '4', 'income', 'other_income', false, null),
      ('4.2.01', 'Sobrantes de caja', '4.2', 'income', 'other_income', true, 'cash_overage'),
      ('4.2.02', 'Ingreso por impuesto diferido', '4.2', 'income', 'other_income', true, 'deferred_tax_income'),
      ('4.2.03', 'Multas del reglamento interno', '4.2', 'income', 'other_income', true, 'other_income_fines'),
      ('4.2.04', 'Anticipos retenidos (reservas no presentadas)', '4.2', 'income', 'other_income', true, 'retained_advances'),
      ('5', 'Costos y gastos', null, 'expense', 'operating_expense', false, null),
      ('5.1', 'Costo de ventas', '5', 'expense', 'cost_of_sales', false, null),
      ('5.1.01', 'Costo de alimentos y bebidas', '5.1', 'expense', 'cost_of_sales', true, 'cost_of_sales_food'),
      ('5.2', 'Gastos de personal', '5', 'expense', 'operating_expense', false, null),
      ('5.2.01', 'Sueldos y salarios', '5.2', 'expense', 'operating_expense', true, 'payroll_salaries'),
      ('5.2.02', 'Aporte patronal al IESS', '5.2', 'expense', 'operating_expense', true, 'payroll_employer_iess'),
      ('5.2.03', 'IECE y SECAP', '5.2', 'expense', 'operating_expense', true, 'payroll_iece_secap'),
      ('5.2.04', 'Décimo tercero', '5.2', 'expense', 'operating_expense', true, 'payroll_d13'),
      ('5.2.05', 'Décimo cuarto', '5.2', 'expense', 'operating_expense', true, 'payroll_d14'),
      ('5.2.06', 'Fondos de reserva', '5.2', 'expense', 'operating_expense', true, 'payroll_reserve_fund'),
      ('5.2.07', 'Vacaciones', '5.2', 'expense', 'operating_expense', true, 'payroll_vacation'),
      ('5.2.08', 'Indemnizaciones y desahucio', '5.2', 'expense', 'operating_expense', true, 'severance_expense'),
      ('5.2.09', 'Participación de trabajadores en las utilidades', '5.2', 'expense', 'operating_expense', true,
       'profit_sharing_expense'),
      ('5.2.10', 'Compensación del salario digno', '5.2', 'expense', 'operating_expense', true,
       'dignified_wage_expense'),
      ('5.3', 'Otros gastos de operación', '5', 'expense', 'operating_expense', false, null),
      ('5.3.01', 'Gastos por clasificar', '5.3', 'expense', 'operating_expense', true, 'expense_unclassified'),
      ('5.3.02', 'Envíos a domicilio', '5.3', 'expense', 'operating_expense', true, 'delivery_expense'),
      ('5.3.03', 'Faltantes de caja', '5.3', 'expense', 'operating_expense', true, 'cash_shortage'),
      ('5.3.04', 'Diferencias de redondeo', '5.3', 'expense', 'operating_expense', true, 'rounding_differences'),
      ('5.3.05', 'Cortesías y pérdidas de servicio', '5.3', 'expense', 'operating_expense', true,
       'service_losses'),
      ('5.5', 'Otros gastos', '5', 'expense', 'other_expense', false, null),
      ('5.5.01', 'Pérdida o ganancia en venta de activos', '5.5', 'expense', 'other_expense', true, 'gain_loss_ppe')
    ) as x(code, name, parent_code, type, section, postable, role)
  loop
    select id into v_id from public.ledger_accounts where tenant_id = p_tenant and code = v_a.code;
    if v_id is null then
      continue when v_a.parent_code is not null
                    and not exists (select 1 from public.ledger_accounts
                                     where tenant_id = p_tenant and code = v_a.parent_code and not is_postable);
      insert into public.ledger_accounts (tenant_id, code, name, parent_id, type, section, is_postable, is_suspense, seeded)
      values (p_tenant, v_a.code, v_a.name,
              (select id from public.ledger_accounts where tenant_id = p_tenant and code = v_a.parent_code),
              v_a.type, v_a.section, v_a.postable,
              coalesce((select is_suspense from public.ledger_roles where key = v_a.role), false), true)
      returning id into v_id;
    end if;
    if v_a.role is not null then
      insert into public.ledger_role_accounts (tenant_id, role, account_id)
      select p_tenant, v_a.role, v_id
       where exists (select 1 from public.ledger_accounts a join public.ledger_roles r on r.key = v_a.role
                      where a.id = v_id and a.type = r.expected_type and a.is_postable and a.active)
      on conflict (tenant_id, role) do nothing;
    end if;
  end loop;
end $$;

revoke all on function public.acct_seed_chart(uuid) from public, anon, authenticated;

do $$
declare t record;
begin
  for t in select id from public.tenants loop
    perform public.acct_seed_chart(t.id);
  end loop;
end $$;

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
  -- ... y el anticipo entra el día que se verifica.
  advances as (
    select (coalesce(rp.verified_at, rp.created_at) at time zone 'America/Guayaquil')::date as day,
           rp.method::text as method, rp.amount, rp.amount as advance
      from public.reservation_payments rp
     where rp.status = 'verificado'
       and coalesce(rp.verified_at, rp.created_at) >= v_tf and coalesce(rp.verified_at, rp.created_at) < v_tt
       -- B11.5: el anticipo devuelto no entró (como un pedido cancelado).
       and not exists (select 1 from public.reservation_refund_requests q
                        where q.reservation_id = rp.reservation_id and q.status = 'autorizada')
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
  rows_ as (
    select d.day,
      coalesce((select jsonb_object_agg(i.method, round(i.amount, 2)) from inflow i where i.day = d.day), '{}'::jsonb) as by_method,
      coalesce((select sum(i.amount) from inflow i where i.day = d.day), 0) as inflow,
      coalesce((select sum(i.advance) from inflow i where i.day = d.day), 0) as advances,
      coalesce((select pu.amount from purchases pu where pu.day = d.day), 0) as purchases,
      coalesce((select ex.amount from expenses ex where ex.day = d.day), 0) as expenses,
      coalesce((select dr.amount from drivers dr where dr.day = d.day), 0) as drivers
    from days d
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'day', x.day, 'by_method', x.by_method, 'inflow', round(x.inflow, 2), 'advances', round(x.advances, 2),
           'purchases', round(x.purchases, 2), 'expenses', round(x.expenses, 2), 'drivers', round(x.drivers, 2),
           'outflow', round(x.purchases + x.expenses + x.drivers, 2),
           'net', round(x.inflow - x.purchases - x.expenses - x.drivers, 2),
           'balance', round(x.balance, 2)
         ) order by x.day), '[]'::jsonb)
    into v_days
    from (select r.*, sum(r.inflow - r.purchases - r.expenses - r.drivers) over (order by r.day) as balance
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
    'outflow', (select coalesce(round(sum((r->>'outflow')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'net', (select coalesce(round(sum((r->>'net')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'receivable', v_receivable, 'payable_30', v_payable,
    'daily_trend', round(v_trend, 2),
    'projected_30', round(v_trend * c_horizon + v_receivable - v_payable, 2));
end $$;

comment on function public.finance_cashflow(date, date) is
  'H35 (docs/38 §4): el flujo de caja por día. Desde B6.7 el anticipo de una reserva entra el día que se verifica (advances) y la cuenta cobrada suma solo lo que faltaba; lo por cobrar resta lo que ya pagó el anticipo.';
revoke all on function public.finance_cashflow(date, date) from public, anon;
grant execute on function public.finance_cashflow(date, date) to authenticated;

create or replace function public.automation_catalog()
returns table (
  jobname       text,
  title         text,
  description   text,
  category      text,
  pausable      boolean,
  schedule_kind text,
  sort_order    int
)
language sql
immutable
set search_path = public
as $$
  values
    ('sri-dispatch', 'Envío de facturas al SRI (respaldo)',
     'Cada cobro ya envía su factura al SRI en el acto. Esta tarea es el respaldo: cada minuto manda las que quedaron en cola y reintenta las que fallaron, como máximo cada 15 minutos. El SRI pide enviarlas sin demora: no se pausa ni cambia de horario.',
     'legal', false, 'fixed', 10),
    ('payphone-reverse', 'Anulaciones en PayPhone',
     'Cada 5 minutos anula en PayPhone los cobros con tarjeta en línea cuya devolución se autorizó y que la pantalla de quien autorizó no alcanzó a anular. PayPhone solo anula el mismo día: después, la devolución va por transferencia. Es el dinero del cliente: no se pausa. Con PayPhone apagado no hace nada.',
     'legal', false, 'fixed', 15),
    ('retention-monthly', 'Conservación de datos personales',
     'Retira los datos de contacto y de facturación que cumplieron su plazo (Configuración → Datos) y cancela los pedidos abandonados. La exige la LOPDP.',
     'legal', false, 'monthly', 20),
    ('delivery-coords-daily', 'Ubicaciones de entrega vencidas',
     'Borra las coordenadas de los domicilios que pasaron el plazo de contacto.',
     'legal', false, 'daily', 30),
    ('loyalty-unlink-daily', 'Plazo de clientes frecuentes',
     'Desvincula del programa de clientes frecuentes los pedidos de más de 24 meses y borra el nombre y la cédula de quien no pidió en ese tiempo.',
     'legal', false, 'daily', 40),
    ('delivery-drivers-daily', 'Motorizados dados de baja',
     'Borra los datos de los motorizados desactivados que cumplieron su plazo.',
     'legal', false, 'daily', 50),
    ('receipt-cleanup-daily', 'Archivos vencidos',
     'Borra del almacenamiento los comprobantes, los documentos del personal, las facturas y las imágenes con IA que cumplieron su plazo de conservación, y las capturas de pago que nadie usó en 24 horas.',
     'legal', false, 'daily', 60),
    ('audit-log-monthly', 'Plazo de la bitácora',
     'Borra las filas de la bitácora de más de 5 años.',
     'legal', false, 'monthly', 70),
    ('legal-watch-purge-monthly', 'Copias del vigilante normativo',
     'Borra las copias de fuentes oficiales de más de 400 días que no respaldan ninguna detección.',
     'legal', false, 'monthly', 80),
    ('unpaid-expiry', 'Pedidos sin pagar vencidos',
     'Cada 15 minutos cancela los pedidos nuevos que nadie pagó en el plazo de Configuración → Datos (las reservas cuentan desde su fecha), con el motivo «No llegó el pago», y devuelve su stock.',
     'negocio', true, 'fixed', 100),
    ('refund-expiry', 'Devoluciones sin decidir',
     'Cada 15 minutos vence las devoluciones pedidas que nadie autorizó ni rechazó en 72 horas y libera su pedido; si todavía hace falta, se pide de nuevo.',
     'negocio', true, 'fixed', 105),
    ('reservations-closeout-daily', 'Reservas de días pasados',
     'Lleva a «Ventas sin comprobante» las cuentas de reserva cobradas que no se marcaron «Entregado», avisa de las reservas pasadas sin cerrar y vence las devoluciones del anticipo que nadie decidió en 72 horas.',
     'negocio', true, 'daily', 107),
    ('accounting-daily', 'Asientos contables automáticos',
     'Pasa al libro diario lo del día anterior: ventas, caja, compras, gastos y nómina. Sin la contabilidad encendida no hace nada.',
     'negocio', true, 'daily', 110),
    ('compliance-daily', 'Calendario de obligaciones',
     'Pone al día las fechas de declaraciones y pagos (SRI e IESS) y manda los recordatorios por correo.',
     'negocio', true, 'daily', 120),
    ('legal-watch-checks-daily', 'Valores legales por vencer',
     'Revisa qué valores legales de la nómina se acaban pronto o no llegaron, y deja el aviso.',
     'negocio', true, 'daily', 130),
    ('translation-dispatch', 'Traducción de la carta con IA',
     'Cada 5 minutos traduce con la IA lo que cambió en la carta (platos, opciones, ingredientes y categorías), dentro de su tope del mes. Con la traducción en el navegador, la de fábrica, no hace nada.',
     'negocio', true, 'fixed', 140),
    ('cron-history-weekly', 'Historial de las tareas',
     'Cada semana borra el registro de las corridas de las tareas programadas de más de 30 días; deja la última de cada tarea, la que se ve aquí.',
     'negocio', true, 'weekly', 150),
    ('zone-stats-daily', 'Ventas por sector',
     'Recalcula las ventas por sector del mapa de Marketing.',
     'marketing', true, 'daily', 210),
    ('sources-weekly', 'Fuentes oficiales (YouTube e Instagram)',
     'Recoge las publicaciones de las cuentas que sigues en YouTube e Instagram; conviene que corra antes del lote de la IA. Sin claves no hace nada.',
     'marketing', true, 'weekly', 220),
    ('ai-weekly', 'Lote semanal de la IA',
     'Prepara las propuestas de contenido de la semana, dentro del tope de gasto. Si la semana ya está lista, no hace nada.',
     'marketing', true, 'weekly', 230)
$$;

revoke all on function public.automation_catalog() from public, anon, authenticated;
comment on function public.automation_catalog() is
  '2.5: las tareas de pg_cron que ve el dueño en Configuración → Automatizaciones: qué hacen, tipo, si se pausan (las legales no) y qué forma de horario admiten. 3.1: sri-dispatch queda de respaldo cada minuto. B7.1: translation-dispatch cada 5 minutos. B8.8: la limpieza diaria también borra las imágenes con IA. B9.1: refund-expiry cada 15 minutos y cron-history-weekly (el historial de las tareas). F-140: payphone-reverse cada 5 minutos (no se pausa). F-174: la limpieza diaria también borra las capturas de pago sin usar. F-181: el plazo de clientes frecuentes también borra a quien no volvió. B11.5: reservations-closeout-daily (las reservas de días pasados).';
