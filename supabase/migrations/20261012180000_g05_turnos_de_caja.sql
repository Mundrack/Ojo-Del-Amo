-- =====================================================================
-- G05 · Turnos de caja (docs/21 G05, docs/25 §5.2, R23)
--
-- El encargado abre su turno en una caja con un fondo inicial, registra
-- entradas y salidas de efectivo con motivo (sobre un umbral, autoriza otra
-- persona) y al cerrar cuenta el dinero sin ver cuánto debería haber
-- (conteo ciego, hasta dos intentos). El esperado lo calcula Postgres. La
-- diferencia la revisa quien ve las finanzas; si pasa el umbral del negocio,
-- la revisión es obligatoria. Los faltantes se registran, pero no se
-- descuentan del sueldo (Código del Trabajo, art. 44).
--
-- Todo detrás de module_caja (apagado). Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Tablas
-- ---------------------------------------------------------------------
create table if not exists public.cash_sessions (
  id               uuid primary key default gen_random_uuid(),
  tenant_id        uuid not null default public.current_tenant_id()
                   references public.tenants(id) on delete cascade,
  cash_register_id uuid not null references public.cash_registers(id) on delete restrict,
  branch_id        uuid not null references public.branches(id) on delete restrict,
  opened_by        uuid not null,
  opened_at        timestamptz not null default now(),
  opening_float    numeric(12,2) not null check (opening_float >= 0 and opening_float <= 100000),
  status           text not null default 'open' check (status in ('open', 'closed')),
  -- Se llenan al cerrar: antes, el esperado no existe en ninguna fila.
  expected_cash    numeric(12,2),
  counted_cash     numeric(12,2),
  difference       numeric(12,2),
  closed_by        uuid,
  closed_at        timestamptz,
  forced           boolean not null default false,
  needs_review     boolean not null default false,
  reviewed_by      uuid,
  reviewed_at      timestamptz,
  review_note      text check (review_note is null or char_length(review_note) <= 500),
  constraint cash_sessions_closed check (
    status = 'open' or (expected_cash is not null and counted_cash is not null and closed_at is not null)
  )
);
-- Una sola sesión abierta por caja y una por persona.
create unique index if not exists cash_sessions_one_open_per_register
  on public.cash_sessions (cash_register_id) where status = 'open';
create unique index if not exists cash_sessions_one_open_per_person
  on public.cash_sessions (opened_by) where status = 'open';
create index if not exists cash_sessions_branch_idx on public.cash_sessions (branch_id, opened_at desc);

create table if not exists public.cash_movements (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null default public.current_tenant_id()
              references public.tenants(id) on delete cascade,
  session_id  uuid not null references public.cash_sessions(id) on delete cascade,
  kind        text not null check (kind in ('in', 'out', 'withdrawal', 'refund')),
  amount      numeric(12,2) not null check (amount > 0 and amount <= 100000),
  reason      text not null check (char_length(btrim(reason)) between 3 and 200),
  created_by  uuid not null,
  created_at  timestamptz not null default now(),
  -- Sobre el umbral: queda pendiente hasta que otra persona la autoriza.
  needs_approval boolean not null default false,
  approved_by uuid,
  approved_at timestamptz,
  rejected_at timestamptz,
  constraint cash_movements_one_decision check (approved_at is null or rejected_at is null)
);
create index if not exists cash_movements_session_idx on public.cash_movements (session_id);

create table if not exists public.cash_counts (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null default public.current_tenant_id()
              references public.tenants(id) on delete cascade,
  session_id  uuid not null references public.cash_sessions(id) on delete cascade,
  attempt     int not null check (attempt between 1 and 2),
  counted     numeric(12,2) not null check (counted >= 0 and counted <= 1000000),
  counted_by  uuid not null,
  created_at  timestamptz not null default now(),
  unique (session_id, attempt)
);

do $$
declare t text;
begin
  foreach t in array array['cash_sessions', 'cash_movements', 'cash_counts'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete, truncate on public.%I from authenticated', t);
  end loop;
end $$;

-- Lee cada turno quien lo abrió y quien revisa las finanzas (el dueño
-- incluido). Las escrituras van por las funciones de abajo.
drop policy if exists cash_sessions_select on public.cash_sessions;
create policy cash_sessions_select on public.cash_sessions for select to authenticated
  using (tenant_id = public.current_tenant_id()
         and (opened_by = (select auth.uid()) or (select public.has_permission('finance.view'))));
drop policy if exists cash_movements_select on public.cash_movements;
create policy cash_movements_select on public.cash_movements for select to authenticated
  using (exists (select 1 from public.cash_sessions s where s.id = session_id));
drop policy if exists cash_counts_select on public.cash_counts;
create policy cash_counts_select on public.cash_counts for select to authenticated
  using (exists (select 1 from public.cash_sessions s where s.id = session_id));

-- ---------------------------------------------------------------------
-- 2) Ajustes del negocio (el dueño los cambia; nacen con valores prudentes)
-- ---------------------------------------------------------------------
insert into public.app_settings (key, value) values
  ('cash_default_float', '50'::jsonb),
  ('cash_approval_threshold', '50'::jsonb),
  ('cash_difference_threshold', '5'::jsonb)
on conflict (key) do nothing;

-- ---------------------------------------------------------------------
-- 3) Cada cobro en efectivo del panel queda en el turno de quien cobra
-- ---------------------------------------------------------------------
alter table public.orders add column if not exists cash_session_id uuid
  references public.cash_sessions(id) on delete set null;
create index if not exists orders_cash_session_idx on public.orders (cash_session_id)
  where cash_session_id is not null;
comment on column public.orders.cash_session_id is
  'Turno de caja donde entró el cobro en efectivo (G05). Solo con module_caja encendido.';

-- Con module_caja encendido, un cobro en efectivo del personal necesita su
-- turno abierto en esa sucursal; el del dueño se enlaza si tiene uno. Los
-- pedidos de la web (sin sesión del panel) no se tocan.
create or replace function public.orders_cash_session()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid     uuid := auth.uid();
  v_session uuid;
  v_paid    boolean;
begin
  if tg_op = 'UPDATE' and new.payment_status is not distinct from old.payment_status then
    return new;
  end if;
  if new.payment_status is distinct from 'pagada' then
    -- Se revirtió el cobro: deja de contar en el turno.
    new.cash_session_id := null;
    return new;
  end if;
  v_paid := new.payment_method = 'efectivo';
  if not v_paid or v_uid is null or not public.is_module_enabled('module_caja')
     or not exists (select 1 from public.profiles where id = v_uid and role in ('admin', 'personal')) then
    return new;
  end if;
  select id into v_session from public.cash_sessions
   where opened_by = v_uid and status = 'open' and branch_id = new.branch_id;
  if v_session is null and not public.is_admin() then
    raise exception 'Abre tu turno de caja en esta sucursal antes de cobrar en efectivo.'
      using errcode = 'P0001';
  end if;
  new.cash_session_id := v_session;
  return new;
end $$;
revoke all on function public.orders_cash_session() from public, anon, authenticated;
drop trigger if exists trg_orders_cash_session on public.orders;
create trigger trg_orders_cash_session
  before insert or update of payment_status on public.orders
  for each row execute function public.orders_cash_session();

-- ---------------------------------------------------------------------
-- 4) Cálculos internos
-- ---------------------------------------------------------------------
-- El efectivo que debería haber: fondo + cobros en efectivo del turno +
-- entradas − salidas, retiros y devoluciones (las pendientes de autorizar y
-- las rechazadas no cuentan). Nunca se muestra antes del conteo.
create or replace function public.cash_expected(p_session uuid)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select s.opening_float
       + coalesce((select sum(o.total) from public.orders o
                    where o.cash_session_id = s.id and o.payment_status = 'pagada'), 0)
       + coalesce((select sum(case when m.kind = 'in' then m.amount else -m.amount end)
                     from public.cash_movements m
                    where m.session_id = s.id and m.rejected_at is null
                      and (not m.needs_approval or m.approved_at is not null)), 0)
    from public.cash_sessions s
   where s.id = p_session;
$$;
revoke all on function public.cash_expected(uuid) from public, anon, authenticated;

-- Ajuste numérico del negocio (app_settings), con un valor si falta.
create or replace function public.cash_setting(p_key text, p_default numeric)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select coalesce((select public.try_numeric(value #>> '{}') from public.app_settings where key = p_key),
                  p_default);
$$;
revoke all on function public.cash_setting(text, numeric) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 5) Abrir turno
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
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opening_float)
  values (v_register, v_branch, auth.uid(), round(v_float, 2))
  returning id into v_id;
  perform public.log_audit('cash.session_opened', 'cash_session', v_id::text,
    jsonb_build_object('float', round(v_float, 2)));
  return jsonb_build_object('ok', true, 'id', v_id);
exception when unique_violation then
  return jsonb_build_object('ok', false, 'error', 'invalid_state',
    'message', 'Esa caja ya tiene un turno abierto.');
end $$;
revoke all on function public.open_cash_session(jsonb) from public, anon;
grant execute on function public.open_cash_session(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 6) Movimientos de efectivo (en el turno propio abierto)
-- ---------------------------------------------------------------------
create or replace function public.register_cash_movement(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_kind    text := p->>'kind';
  v_amount  numeric := public.try_numeric(p->>'amount');
  v_reason  text := btrim(coalesce(p->>'reason', ''));
  v_session public.cash_sessions%rowtype;
  v_needs   boolean;
  v_id      uuid;
begin
  select * into v_session from public.cash_sessions where opened_by = auth.uid() and status = 'open';
  if not found then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'No tienes un turno abierto.');
  end if;
  if not public.has_permission('cash.operate', v_session.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Ya no tienes permiso de caja en esta sucursal.');
  end if;
  if v_kind not in ('in', 'out', 'withdrawal', 'refund') or v_amount is null
     or v_amount <= 0 or v_amount > 100000 or char_length(v_reason) not between 3 and 200 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el tipo, escribe un monto mayor que cero y el motivo.');
  end if;
  v_needs := round(v_amount, 2) > public.cash_setting('cash_approval_threshold', 50);
  insert into public.cash_movements (session_id, kind, amount, reason, created_by, needs_approval)
  values (v_session.id, v_kind, round(v_amount, 2), v_reason, auth.uid(), v_needs)
  returning id into v_id;
  perform public.log_audit('cash.movement_registered', 'cash_movement', v_id::text,
    jsonb_build_object('kind', v_kind, 'amount', round(v_amount, 2), 'needs_approval', v_needs));
  return jsonb_build_object('ok', true, 'id', v_id, 'needs_approval', v_needs);
end $$;
revoke all on function public.register_cash_movement(jsonb) from public, anon;
grant execute on function public.register_cash_movement(jsonb) to authenticated;

-- Autorizar o rechazar un movimiento grande: otra persona, con
-- cash.grant_temporary en la sucursal (el dueño, RRHH o un supervisor).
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
  if v_move.created_by = auth.uid() or not public.has_permission('cash.grant_temporary', v_branch) then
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

-- ---------------------------------------------------------------------
-- 7) Conteo ciego y cierre
-- ---------------------------------------------------------------------
-- Cuentas abiertas: pedidos sin cobrar ni cancelar que la persona registró
-- en esa sucursal durante el turno. Con ellos, el turno no se cierra.
create or replace function public.cash_open_tabs(p_session uuid)
returns int
language sql stable security definer
set search_path = public
as $$
  select count(*)::int
    from public.orders o join public.cash_sessions s on s.id = p_session
   where o.created_by = s.opened_by and o.branch_id = s.branch_id
     and o.created_at >= s.opened_at
     and o.status <> 'cancelada' and o.payment_status = 'pendiente';
$$;
revoke all on function public.cash_open_tabs(uuid) from public, anon, authenticated;

-- Cierra el turno con el esperado y la diferencia, y decide si va a revisión.
create or replace function public.cash_close(p_session uuid, p_counted numeric, p_forced boolean)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_expected numeric := round(public.cash_expected(p_session), 2);
  v_diff     numeric := round(p_counted - v_expected, 2);
  v_review   boolean := p_forced or abs(v_diff) > public.cash_setting('cash_difference_threshold', 5);
begin
  update public.cash_sessions
     set status = 'closed', expected_cash = v_expected, counted_cash = round(p_counted, 2),
         difference = v_diff, closed_by = auth.uid(), closed_at = now(), forced = p_forced,
         needs_review = v_review
   where id = p_session;
  perform public.log_audit(case when p_forced then 'cash.session_forced' else 'cash.session_closed' end,
    'cash_session', p_session::text, jsonb_build_object('difference', v_diff, 'needs_review', v_review));
  return jsonb_build_object('ok', true, 'closed', true, 'difference', v_diff, 'needs_review', v_review);
end $$;
revoke all on function public.cash_close(uuid, numeric, boolean) from public, anon, authenticated;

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
  if public.cash_open_tabs(v_session.id) > 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Tienes pedidos sin cobrar ni cancelar: ciérralos antes de contar la caja.');
  end if;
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
    return public.cash_close(v_session.id, v_counted, false);
  end if;
  return jsonb_build_object('ok', true, 'closed', false, 'attempts_left', 2 - v_attempt);
end $$;
revoke all on function public.submit_cash_count(jsonb) from public, anon;
grant execute on function public.submit_cash_count(jsonb) to authenticated;

-- Cierre forzado de un turno que quedó abierto (por ejemplo, el encargado
-- se fue): lo hace el dueño o un supervisor de caja contando él mismo. Va
-- siempre a revisión.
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
  if v_owner = auth.uid() or not public.has_permission('cash.grant_temporary', v_branch) then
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

-- La revisión de la diferencia: quien ve las finanzas (el dueño, contabilidad).
create or replace function public.review_cash_session(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id   uuid := public.try_uuid(p->>'session_id');
  v_note text := btrim(coalesce(p->>'note', ''));
begin
  if not public.has_permission('finance.view') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para revisar los turnos de caja.');
  end if;
  if char_length(v_note) not between 3 and 500 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe qué se revisó.');
  end if;
  update public.cash_sessions
     set reviewed_by = auth.uid(), reviewed_at = now(),
         review_note = left(concat_ws(' · ', review_note, v_note), 500)
   where id = v_id and status = 'closed' and reviewed_at is null and tenant_id = public.current_tenant_id()
     -- Nadie revisa su propio turno, salvo el dueño (negocio familiar).
     and (opened_by <> auth.uid() or public.is_admin());
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Ese turno no está cerrado, ya se revisó o es tuyo.');
  end if;
  perform public.log_audit('cash.session_reviewed', 'cash_session', v_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.review_cash_session(jsonb) from public, anon;
grant execute on function public.review_cash_session(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 8) Lecturas de la pantalla Gerencia → Caja
-- ---------------------------------------------------------------------
-- Lo que necesita quien atiende la caja: las cajas donde puede abrir, su
-- turno abierto (sin el esperado), los valores por defecto y lo que espera
-- su autorización.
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
    'difference_threshold', public.cash_setting('cash_difference_threshold', 5),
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
         and public.has_permission('cash.grant_temporary', s.branch_id)), '[]'::jsonb));
end $$;
revoke all on function public.my_cash_context() from public, anon;
grant execute on function public.my_cash_context() to authenticated;

-- Los turnos para revisar (finance.view) y los abiertos que un supervisor
-- puede cerrar a la fuerza (cash.grant_temporary): los últimos 60 días.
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

-- Permisos temporales de caja (G03) para la pantalla: los vigentes y los de
-- la última semana en las sucursales donde la persona puede darlos, y a
-- quién se le pueden dar (cuentas del personal activas).
create or replace function public.temporary_grants_overview()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if not public.has_permission('cash.grant_temporary') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para dar permisos temporales.');
  end if;
  return jsonb_build_object(
    'ok', true,
    'grants', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', g.id, 'email', pr.email, 'full_name', pr.full_name, 'permission_key', g.permission_key,
               'branch_name', b.name, 'starts_at', g.starts_at, 'ends_at', g.ends_at, 'reason', g.reason,
               'active', now() >= g.starts_at and now() < g.ends_at)
             order by g.ends_at desc)
        from public.temporary_grants g
        join public.branches b on b.id = g.branch_id
        left join public.profiles pr on pr.id = g.user_id
       where g.tenant_id = public.current_tenant_id() and g.ends_at > now() - interval '7 days'
         and public.has_permission('cash.grant_temporary', g.branch_id)), '[]'::jsonb),
    'people', coalesce((
      select jsonb_agg(jsonb_build_object('user_id', pr.id, 'email', pr.email, 'full_name', pr.full_name)
             order by pr.full_name, pr.email)
        from public.profiles pr
       where pr.role = 'personal' and pr.id <> auth.uid()
         and not exists (select 1 from public.staff_members sm
                          where sm.user_id = pr.id and sm.status <> 'active')), '[]'::jsonb),
    'branches', coalesce((
      select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name) order by b.is_default desc, b.name)
        from public.branches b
       where b.tenant_id = public.current_tenant_id() and b.status = 'active'
         and public.has_permission('cash.grant_temporary', b.id)), '[]'::jsonb));
end $$;
revoke all on function public.temporary_grants_overview() from public, anon;
grant execute on function public.temporary_grants_overview() to authenticated;

-- ---------------------------------------------------------------------
-- 9) validate_app_setting · versión G03 + G05 (montos de la caja)
-- ---------------------------------------------------------------------
create or replace function public.validate_app_setting(p_key text, p_value jsonb)
returns text
language plpgsql stable
set search_path = public
as $$
declare v text := p_value #>> '{}';
begin
  if p_key = 'rate_limits_disabled_until' then
    if p_value is null or jsonb_typeof(p_value) = 'null' or public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'rate_limits_disabled_until debe ser una fecha y hora, o null.';
  elsif p_key = 'privacy_version' then
    if v ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'privacy_version debe ser una fecha AAAA-MM-DD.';
  elsif p_key in ('abandoned_new_days', 'abandoned_other_days') then
    if public.try_int(v) between 1 and 60 then return null; end if;
    return 'Los días para cancelar un pedido abandonado van de 1 a 60.';
  elsif p_key = 'contact_retention_days' then
    if public.try_int(v) between 30 and 3650 then return null; end if;
    return 'El plazo de contacto va de 30 a 3650 días.';
  elsif p_key = 'billing_retention_years' then
    if public.try_int(v) between 1 and 20 then return null; end if;
    return 'El plazo de facturación va de 1 a 20 años.';
  elsif p_key = 'admin_mfa_required' then
    if p_value is not null and jsonb_typeof(p_value) = 'boolean' then return null; end if;
    return 'admin_mfa_required debe ser true o false.';
  elsif p_key = 'prep_window_weeks' then
    if public.try_int(v) between 2 and 26 then return null; end if;
    return 'La ventana de la sugerencia de preparación va de 2 a 26 semanas.';
  elsif p_key = 'prep_percentile' then
    if public.try_int(v) between 50 and 95 then return null; end if;
    return 'El percentil de la sugerencia de preparación va de 50 a 95.';
  elsif p_key = 'loyalty_consent_version' then
    if v ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'La versión del consentimiento debe ser una fecha AAAA-MM-DD.';
  elsif p_key = 'loyalty_window_months' then
    if public.try_int(v) between 6 and 36 then return null; end if;
    return 'La ventana del programa va de 6 a 36 meses.';
  elsif p_key = 'mkt_k_min' then
    if public.try_int(v) between 3 and 20 then return null; end if;
    return 'El umbral k (mínimo de personas para mostrar un número) va de 3 a 20.';
  elsif p_key = 'ai_weekly_budget_usd' then
    if jsonb_typeof(p_value) = 'number' and public.try_numeric(v) between 0 and 50 then return null; end if;
    return 'El tope semanal de la IA va de 0 a 50 dólares.';
  elsif p_key = 'purchase_lead_days' then
    if public.try_int(v) between 1 and 30 then return null; end if;
    return 'El plazo de reposición va de 1 a 30 días.';
  elsif p_key = 'purchase_safety_days' then
    if public.try_int(v) between 0 and 30 then return null; end if;
    return 'El margen de seguridad va de 0 a 30 días.';
  elsif p_key = 'driver_retention_days' then
    if public.try_int(v) between 7 and 365 then return null; end if;
    return 'El plazo de los motorizados desactivados va de 7 a 365 días.';
  elsif p_key = 'delivery_message_template' then
    -- Solo los marcadores conocidos; nada de cédula, alergias ni factura.
    if jsonb_typeof(p_value) = 'string' and char_length(v) between 10 and 500
       and regexp_replace(v, '[{](codigo|direccion|referencia|mapa|monto|pago)[}]', '', 'g') !~ '[{}]' then
      return null;
    end if;
    return 'El mensaje va de 10 a 500 caracteres y solo usa {codigo}, {direccion}, {referencia}, {mapa}, {monto} y {pago}.';
  elsif p_key = 'delivery_fee_tiers' then
    return public.delivery_fee_tiers_error(p_value);
  elsif p_key = 'staff_mfa_required' then
    if p_value is not null and jsonb_typeof(p_value) = 'boolean' then return null; end if;
    return 'staff_mfa_required debe ser true o false.';
  elsif p_key in ('cash_default_float', 'cash_approval_threshold', 'cash_difference_threshold') then
    if jsonb_typeof(p_value) = 'number' and public.try_numeric(v) between 0 and 10000 then return null; end if;
    return 'Los montos de la caja van de 0 a 10 000 dólares.';
  elsif p_key = 'delivery_fee_beyond' then
    if v in ('whatsapp', 'reject') then return null; end if;
    return 'Fuera del último tramo: «whatsapp» (se acuerda por WhatsApp) o «reject» (no se entrega).';
  end if;
  return 'Clave de configuración desconocida.';
end $$;

revoke all on function public.validate_app_setting(text, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 10) create_order · versión H06b + H11a + H15a + H16 + DR22 + G02 + G03 + G05 (turno de caja)
-- ---------------------------------------------------------------------
create or replace function public.create_order(p_order jsonb, p_items jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_uid          uuid := auth.uid();
  v_is_admin     boolean;
  v_order_id     uuid := gen_random_uuid();
  v_client_ref   uuid;
  v_existing     record;
  v_order_type   text;
  v_payment      text;
  v_billing_type text;
  v_status       text := 'nueva';
  v_pay_status   text := 'pendiente';
  v_name         text;
  v_phone        text;
  v_phone_raw    text;
  v_address      text;
  v_email        text;
  v_ip           text;
  v_consent      text;
  v_policy       text;
  v_allergy      text;
  v_health       boolean;
  v_reservation  timestamptz;
  v_lines        jsonb := '[]'::jsonb;
  v_total        numeric(12,2) := 0;
  v_in_count     int := 0;
  v_out_count    int := 0;
  v_ids          uuid[];
  v_needs        numeric[];
  v_consumed     jsonb := '{}'::jsonb;
  v_qty          numeric;
  v_ing          text;
  v_affected     text;
  v_bad          text;
  i              int;
  -- H15a · ubicación de entrega (opcional, detrás de module_mapa)
  v_location     jsonb;
  v_loc_info     jsonb;
  v_loc_lat      numeric;
  v_loc_lng      numeric;
  v_loc_source   text;
  v_loc_acc      numeric;
  -- H16 · cliente frecuente del local (opcional, detrás de module_clientes)
  v_loyalty      uuid;
  -- DR22 · tarifa de envío por distancia, o la que fija el admin
  v_fee          numeric(10,2) := 0;
  v_fee_source   text;
  v_fee_quote    jsonb;
  v_fee_raw      numeric;
  -- G02 · sucursal y canal, siempre del servidor
  v_branch       uuid;
  v_channel      text;
  -- G03 · el dueño puede todo; el personal, lo que digan sus permisos
  v_is_owner     boolean;
begin
  v_is_owner := public.is_admin();
  -- Desde G03, el personal con orders.create registra pedidos como el panel
  -- (sin límites de intentos ni consentimiento); su sucursal se valida abajo.
  v_is_admin := v_is_owner or public.has_permission('orders.create');

  -- ================= -1) Idempotencia (DR42) ===========================
  -- Si el navegador reintenta con la misma clave, se devuelve el pedido
  -- que ya existe sin volver a descontar stock.
  v_client_ref := public.try_uuid(p_order->>'client_ref');
  if v_client_ref is not null then
    select id, total into v_existing from public.orders where client_ref = v_client_ref;
    if found then
      return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
        'items', (select count(*) from public.order_items where order_id = v_existing.id),
        'duplicate', true);
    end if;
  end if;

  -- ================= 0) Límite de intentos (antes de cualquier trabajo) ==
  v_phone_raw := nullif(trim(coalesce(p_order->>'customer_phone', '')), '');
  v_phone := nullif(regexp_replace(coalesce(v_phone_raw, ''), '[^0-9]', '', 'g'), '');
  if not v_is_admin then
    v_ip := public.client_ip();
    if public.rate_limit_hit('order_ip_min', v_ip, 10, 60)
       or public.rate_limit_hit('order_ip_hour', v_ip, 40, 3600)
       or (v_phone is not null and public.rate_limit_hit('order_phone_hour', v_phone, 10, 3600))
       -- Red de seguridad global: aunque alguien invente cabeceras, el
       -- total de pedidos públicos por 10 minutos tiene tope.
       or public.rate_limit_hit('order_global', 'all', 120, 600) then
      return jsonb_build_object('ok', false, 'error', 'rate_limited',
        'message', 'Has hecho demasiados intentos seguidos. Espera un minuto y vuelve a intentar.');
    end if;
  end if;

  -- ================= 1) Validación de forma (sin casts) ================
  if p_order is null or jsonb_typeof(p_order) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los datos del pedido no tienen el formato esperado.');
  end if;

  v_order_type := p_order->>'order_type';
  if v_order_type is null or v_order_type not in ('restaurante','domicilio','reserva','para_llevar') then
    return jsonb_build_object('ok', false, 'error', 'invalid_order_type',
      'message', 'El tipo de pedido no es válido.');
  end if;

  v_payment := coalesce(p_order->>'payment_method', 'pendiente');
  if v_payment not in ('efectivo','tarjeta','transferencia','pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_payment_method',
      'message', 'El método de pago no es válido.');
  end if;

  v_billing_type := coalesce(p_order->>'billing_type', 'consumidor_final');
  if v_billing_type not in ('consumidor_final','factura') then
    return jsonb_build_object('ok', false, 'error', 'invalid_billing_type',
      'message', 'El tipo de comprobante no es válido.');
  end if;

  v_name := nullif(trim(coalesce(p_order->>'customer_name', '')), '');
  if v_name is null then
    return jsonb_build_object('ok', false, 'error', 'missing_name',
      'message', 'Necesitamos un nombre para el pedido.');
  end if;

  -- ================= 1a) Consentimiento informado (LOPDP) ==============
  v_consent := nullif(trim(coalesce(p_order->>'consent_version', '')), '');
  if v_consent is not null and v_consent !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
    v_consent := null;
  end if;
  if not v_is_admin and v_consent is null then
    return jsonb_build_object('ok', false, 'error', 'missing_consent',
      'message', 'Para hacer el pedido necesitamos que aceptes la política de privacidad y los términos.');
  end if;
  -- La versión vigente vive en la base (seguridad-bd-6): una aceptación
  -- anterior no vale.
  select value #>> '{}' into v_policy from public.app_settings where key = 'privacy_version';
  if not v_is_admin and v_policy ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and v_consent < v_policy then
    return jsonb_build_object('ok', false, 'error', 'consent_outdated',
      'message', 'La política de privacidad cambió. Vuelve a aceptarla para continuar.');
  end if;

  v_allergy := nullif(trim(coalesce(p_order->>'allergy_notes', '')), '');
  v_health  := lower(coalesce(p_order->>'health_consent', 'false')) in ('true', 't', '1');
  if v_allergy is not null and not v_health then
    return jsonb_build_object('ok', false, 'error', 'missing_consent',
      'message', 'Para guardar tus alergias necesitamos tu autorización expresa: es un dato de salud.');
  end if;

  if char_length(v_name) > 120
     or char_length(coalesce(v_phone_raw, '')) > 30
     or char_length(coalesce(p_order->>'notes', '')) > 500
     or char_length(coalesce(v_allergy, '')) > 300
     or char_length(coalesce(p_order->>'address', '')) > 300
     or char_length(coalesce(p_order->>'delivery_reference', '')) > 300
     or char_length(coalesce(p_order->>'billing_name', '')) > 120
     or char_length(coalesce(p_order->>'billing_email', '')) > 254
     or char_length(coalesce(p_order->>'billing_address', '')) > 300
     or char_length(coalesce(p_order->>'payment_receipt_url', '')) > 500 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Alguno de los datos es demasiado largo.');
  end if;

  -- ================= 1b) Teléfono y dirección (regla B12) ===============
  -- El teléfono es la llave de los límites y el único contacto en domicilio
  -- y reserva: si viene, tiene de 7 a 15 dígitos; para esos dos tipos el
  -- público lo necesita sí o sí.
  if v_phone_raw is not null and (v_phone is null or char_length(v_phone) not between 7 and 15) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El teléfono debe tener entre 7 y 15 dígitos.');
  end if;
  v_address := nullif(trim(coalesce(p_order->>'address', '')), '');
  if v_order_type = 'domicilio' and v_address is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Necesitamos la dirección de entrega.');
  end if;

  -- ================= 1b-0) Sucursal y canal (G02) ======================
  -- Los pone el servidor. La web va a la sucursal predeterminada; el personal
  -- puede indicar otra sucursal abierta. El canal sale de quién registra el
  -- pedido: «web» si es el cliente; si es el personal, según el tipo.
  v_branch := public.default_branch_id();
  if v_is_admin and coalesce(p_order->>'branch_id', '') <> '' then
    select id into v_branch from public.branches
     where id = public.try_uuid(p_order->>'branch_id')
       and tenant_id = public.current_tenant_id() and status = 'active';
    if v_branch is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Esa sucursal no existe o no está abierta.');
    end if;
  end if;
  -- G03: el personal solo registra en las sucursales de su alcance.
  if v_is_admin and not v_is_owner and not public.has_permission('orders.create', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar pedidos en esa sucursal.');
  end if;
  v_channel := case
    when not v_is_admin then 'web'
    when v_order_type = 'para_llevar' then 'takeaway'
    when v_order_type = 'domicilio' then 'delivery'
    else 'dine_in'
  end;

  -- ================= 1b-bis) Ubicación de entrega (H15a) ================
  -- Opcional: solo en domicilio y con el mapa encendido (module_mapa, H14).
  -- Con el módulo apagado o sin `location`, se ignora: un navegador viejo
  -- o un pedido sin pin funcionan igual. La dirección en texto sigue siendo
  -- obligatoria. Se valida aquí, antes de reservar stock o escribir nada.
  if v_order_type = 'domicilio'
     and jsonb_typeof(p_order->'location') = 'object'
     and public.is_module_enabled('module_mapa') then
    v_location   := p_order->'location';
    v_loc_lat    := round(public.try_numeric(v_location->>'lat'), 4);
    v_loc_lng    := round(public.try_numeric(v_location->>'lng'), 4);
    v_loc_source := coalesce(nullif(v_location->>'source', ''), 'pin');
    v_loc_acc    := round(public.try_numeric(v_location->>'accuracy_m'));
    if v_loc_source not in ('gps', 'pin', 'search')
       or (v_location->>'accuracy_m' is not null
           and (v_loc_acc is null or v_loc_acc not between 0 and 10000)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_location',
        'message', 'No pudimos leer la ubicación del mapa. Vuelve a marcarla.');
    end if;
    v_loc_info := public.delivery_location_info(v_loc_lat, v_loc_lng);
    if not coalesce((v_loc_info->>'ok')::boolean, false) then
      return v_loc_info;
    end if;
  end if;

  -- ================= 1b-bis-2) Tarifa de envío (DR22) ==================
  -- Con ubicación, la tarifa sale de los tramos de Configuración → Envíos
  -- según la distancia en línea recta al pin del local. Fuera del último
  -- tramo manda `delivery_fee_beyond`: se acuerda por WhatsApp (sin tarifa)
  -- o se rechaza. Sin ubicación, sin pin del local o sin tramos no hay
  -- tarifa y se acuerda por WhatsApp, como antes.
  if v_loc_info is not null then
    v_fee_quote := public.delivery_fee_quote((v_loc_info->>'distance_km')::numeric);
    if v_fee_quote->>'status' = 'quoted' then
      v_fee := (v_fee_quote->>'fee')::numeric;
      v_fee_source := 'tarifa';
    elsif v_fee_quote->>'status' = 'beyond' and v_fee_quote->>'mode' = 'reject'
          and not v_is_admin then
      return jsonb_build_object('ok', false, 'error', 'out_of_delivery_range',
        'message', 'Esa dirección está fuera de nuestra zona de entrega. Puedes retirar tu pedido en el local.');
    end if;
  end if;
  -- El admin puede fijar la tarifa a mano (pedido por teléfono, un acuerdo).
  if v_is_admin and v_order_type = 'domicilio'
     and jsonb_typeof(p_order->'delivery_fee') in ('number', 'string') then
    -- Se valida en un numeric sin límite antes de pasarlo al de dos decimales.
    v_fee_raw := round(public.try_numeric(p_order->>'delivery_fee'), 2);
    if v_fee_raw is null or v_fee_raw < 0 or v_fee_raw > 100 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La tarifa de envío va de 0 a 100 dólares.');
    end if;
    v_fee := v_fee_raw;
    v_fee_source := 'manual';
  end if;

  -- ================= 1b-ter) Cliente frecuente del local (H16) ===========
  -- Solo el admin vincula, solo con module_clientes encendido y solo si el
  -- miembro tiene vigente el consentimiento cliente_frecuente. Si no, se
  -- ignora: sin consentimiento no se vincula nada.
  if v_is_admin and public.is_module_enabled('module_clientes') then
    v_loyalty := public.try_uuid(p_order->>'loyalty_member_id');
    if v_loyalty is not null and not exists (
      select 1
      from public.customer_consents c
      join public.loyalty_members m on m.id = c.member_id
      where c.member_id = v_loyalty and c.purpose = 'cliente_frecuente'
        and c.withdrawn_at is null and m.withdrawn_at is null
    ) then
      v_loyalty := null;
    end if;
  end if;

  if v_billing_type = 'factura'
     and not public.is_valid_billing_id(p_order->>'billing_id') then
    return jsonb_build_object('ok', false, 'error', 'invalid_billing_id',
      'message', 'Para factura necesitamos una cédula (10 dígitos) o RUC (13 dígitos) válidos. Revisa los dígitos.');
  end if;

  -- El correo solo se pide (y se guarda) para la factura: minimización.
  v_email := case when v_billing_type = 'factura'
                  then nullif(trim(coalesce(p_order->>'billing_email', '')), '') end;
  if v_email is not null and v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El correo de facturación no es válido.');
  end if;

  if nullif(p_order->>'payment_receipt_url', '') is not null
     and not public.is_receipt_url(p_order->>'payment_receipt_url') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El comprobante no tiene una dirección válida.');
  end if;

  if v_order_type = 'reserva' then
    v_reservation := public.try_timestamptz(p_order->>'reservation_at');
    if v_reservation is null or not isfinite(v_reservation)
       or v_reservation < now() - interval '5 minutes'
       or v_reservation > now() + interval '90 days' then
      return jsonb_build_object('ok', false, 'error', 'invalid_reservation',
        'message', 'La reserva necesita una fecha y hora futuras, dentro de los próximos 90 días.');
    end if;
    if public.try_int(p_order->>'people_count') is null
       or public.try_int(p_order->>'people_count') not between 1 and 50 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Indica para cuántas personas es la reserva (1 a 50).');
    end if;
  end if;

  -- El teléfono es el único contacto en domicilio y reserva: el público lo
  -- necesita sí o sí. Va después de validar la fecha de la reserva para que
  -- una reserva sin fecha siga respondiendo invalid_reservation.
  if not v_is_admin and v_order_type in ('domicilio', 'reserva') and v_phone is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Necesitamos un teléfono para contactarte por tu pedido.');
  end if;

  if v_order_type = 'restaurante'
     and nullif(p_order->>'table_number', '') is not null
     and (public.try_int(p_order->>'table_number') is null
          or public.try_int(p_order->>'table_number') not between 1 and 9) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La mesa debe ser un número del 1 al 9.');
  end if;

  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    if v_is_admin and v_order_type = 'reserva' then
      p_items := '[]'::jsonb;
    else
      return jsonb_build_object('ok', false, 'error', 'empty_cart',
        'message', 'El carrito está vacío.');
    end if;
  end if;

  if jsonb_array_length(p_items) > 50 then
    return jsonb_build_object('ok', false, 'error', 'too_many_items',
      'message', 'Máximo 50 productos distintos por pedido.');
  end if;

  select string_agg(coalesce(it->>'menu_item_id', '(vacío)'), ', ')
    into v_bad
  from jsonb_array_elements(p_items) it
  where jsonb_typeof(it) <> 'object'
     or public.try_uuid(it->>'menu_item_id') is null;
  if v_bad is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Alguno de los productos ya no está disponible. Actualiza la carta.');
  end if;

  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where public.try_int(coalesce(it->>'quantity', '1')) is null
       or public.try_int(coalesce(it->>'quantity', '1')) not between 1 and 99
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_quantity',
      'message', 'La cantidad de cada producto debe estar entre 1 y 99.');
  end if;

  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where char_length(coalesce(it->>'notes', '')) > 300
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las notas de cada producto no pueden pasar de 300 caracteres.');
  end if;

  -- ================= 1c) Tope de pedidos sin pagar por teléfono =========
  if not v_is_admin and v_phone is not null then
    if (select count(*) from public.orders
         where regexp_replace(coalesce(customer_phone, ''), '[^0-9]', '', 'g') = v_phone
           and payment_status = 'pendiente'
           and status in ('nueva', 'preparando', 'motorizado')
           and created_at > now() - interval '24 hours') >= 5 then
      return jsonb_build_object('ok', false, 'error', 'too_many_unpaid',
        'message', 'Ya tienes varios pedidos pendientes de pago con este teléfono. Escríbenos y te ayudamos.');
    end if;
  end if;

  -- ================= 2) Estado: lo fija el servidor ====================
  if v_is_admin then
    if p_order->>'status' in ('nueva','preparando','motorizado','retirada','entregado') then
      v_status := p_order->>'status';
    end if;
    if p_order->>'payment_status' in ('pendiente','pagada','reembolsada') then
      v_pay_status := p_order->>'payment_status';
    end if;
    -- G03: registrar un cobro pide payments.confirm en la sucursal.
    if v_pay_status <> 'pendiente' and not v_is_owner
       and not public.has_permission('payments.confirm', v_branch) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'No tienes permiso para registrar cobros en esta sucursal.');
    end if;
    -- G05: con turnos de caja, el cobro en efectivo del personal entra en su
    -- turno abierto de esa sucursal (el trigger orders_cash_session lo enlaza).
    if v_pay_status = 'pagada' and v_payment = 'efectivo' and not v_is_owner
       and public.is_module_enabled('module_caja')
       and not exists (select 1 from public.cash_sessions
                        where opened_by = auth.uid() and status = 'open' and branch_id = v_branch) then
      return jsonb_build_object('ok', false, 'error', 'cash_session_required',
        'message', 'Abre tu turno de caja en esta sucursal antes de cobrar en efectivo.');
    end if;
  end if;

  -- ================= 3) Precios desde la base ==========================
  with raw as (
    select
      (it->>'menu_item_id')::uuid                             as menu_item_id,
      coalesce(nullif(it->>'variant_key', ''), nullif(it->>'variant_label', '')) as variant_key,
      coalesce(public.try_int(it->>'quantity'), 1)            as quantity,
      (lower(coalesce(it->>'combo', 'false')) in ('true', 't', '1')) as combo,
      nullif(trim(coalesce(it->>'notes', '')), '')            as notes
    from jsonb_array_elements(p_items) it
  ),
  resolved as (
    select
      jsonb_build_object(
        'menu_item_id',  r.menu_item_id,
        'name',          m.name || case when r.combo then ' (Combo)' else '' end,
        'variant_label', v.label,
        'quantity',      r.quantity,
        'unit_price',    u.unit_price,
        'subtotal',      round(u.unit_price * r.quantity, 2),
        'combo',         r.combo,
        'notes',         r.notes
      ) as line,
      round(u.unit_price * r.quantity, 2) as subtotal
    from raw r
    join public.menu_items m on m.id = r.menu_item_id and m.is_active
    left join lateral (
      select e->>'label' as label, (e->>'price')::numeric as price
      from jsonb_array_elements(coalesce(m.variants, '[]'::jsonb)) e
      where r.variant_key is not null
        and (e->>'key' = r.variant_key or e->>'label' = r.variant_key)
      limit 1
    ) v on true
    cross join lateral (
      select round(
        coalesce(v.price, m.price, 0)
        + case when r.combo then coalesce(m.combo_extra_price, 0) else 0 end
      , 2) as unit_price
    ) u
    where u.unit_price > 0
  )
  select coalesce(jsonb_agg(line), '[]'::jsonb), coalesce(sum(subtotal), 0)
    into v_lines, v_total
  from resolved;

  v_in_count  := jsonb_array_length(p_items);
  v_out_count := jsonb_array_length(v_lines);
  if v_out_count <> v_in_count then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Alguno de los productos ya no está disponible. Actualiza la carta.');
  end if;

  if v_total <= 0 and not (v_is_admin and v_order_type = 'reserva') then
    return jsonb_build_object('ok', false, 'error', 'invalid_total',
      'message', 'No pudimos calcular el total del pedido.');
  end if;

  -- ================= 4) Reserva de stock (solo platos con receta) ======
  with raw as (
    select (it->>'menu_item_id')::uuid as menu_item_id,
           coalesce(public.try_int(it->>'quantity'), 1) as quantity
    from jsonb_array_elements(p_items) it
  )
  select array_agg(iid order by iid), array_agg(needed order by iid)
    into v_ids, v_needs
  from (
    select rc.inventory_item_id as iid,
           round(sum(rc.quantity_needed * r.quantity), 3) as needed
    from raw r
    join public.recipes rc on rc.menu_item_id = r.menu_item_id
    group by rc.inventory_item_id
    having sum(rc.quantity_needed * r.quantity) > 0
  ) n;

  if v_ids is not null and array_length(v_ids, 1) > 0 then
    perform 1 from public.inventory_items where id = any(v_ids) order by id for update;

    for i in 1 .. array_length(v_ids, 1) loop
      select quantity, name into v_qty, v_ing from public.inventory_items where id = v_ids[i];

      if v_qty is null then
        return jsonb_build_object('ok', false, 'error', 'invalid_items',
          'message', 'Un ingrediente de tu pedido ya no existe en el inventario.');
      end if;

      if v_qty < v_needs[i] then
        select string_agg(distinct m.name, ', ')
          into v_affected
        from jsonb_array_elements(p_items) it
        join public.recipes rc on rc.menu_item_id = (it->>'menu_item_id')::uuid
        join public.menu_items m on m.id = rc.menu_item_id
        where rc.inventory_item_id = v_ids[i];

        return jsonb_build_object(
          'ok', false, 'error', 'out_of_stock',
          'item', v_affected, 'ingredient', v_ing,
          'available', v_qty, 'needed', v_needs[i],
          'message', 'Hace un momento alguien pidió lo que tú querías. Se nos acabó '
                     || coalesce(v_affected, v_ing)
                     || '. Lo sentimos mucho, por favor elige otra cosa.'
        );
      end if;
    end loop;

    for i in 1 .. array_length(v_ids, 1) loop
      update public.inventory_items
         set quantity = quantity - v_needs[i], updated_at = now()
       where id = v_ids[i];
    end loop;

    select coalesce(jsonb_object_agg(t.id::text, t.n), '{}'::jsonb)
      into v_consumed
    from unnest(v_ids, v_needs) as t(id, n);
  end if;

  -- ================= 5) Escritura =====================================
  insert into public.orders (
    id, client_ref, customer_name, customer_phone, customer_id, created_by,
    order_type, status, payment_status, payment_method, paid_at, paid_by,
    subtotal, total, delivery_fee, delivery_fee_source, branch_id, channel, notes,
    reservation_at, people_count, table_number,
    address, delivery_reference,
    billing_type, billing_name, billing_id, billing_email, billing_address,
    payment_receipt_url, stock_consumed,
    consent_version, consent_at, allergy_notes, health_consent_at, loyalty_member_id
  ) values (
    v_order_id,
    v_client_ref,
    v_name,
    v_phone,
    -- H11a: un pedido que registra el admin no es suyo; queda sin cliente
    -- y con el admin como creador (canal «local»).
    case when v_is_admin then null else v_uid end,
    case when v_is_admin then v_uid end,
    v_order_type::public.order_type,
    v_status::public.order_status,
    v_pay_status::public.payment_status,
    v_payment::public.payment_method,
    case when v_pay_status = 'pagada' then now() end,
    case when v_pay_status = 'pagada' then v_uid end,
    v_total,
    v_total + v_fee,
    v_fee,
    v_fee_source,
    v_branch,
    v_channel,
    nullif(trim(coalesce(p_order->>'notes', '')), ''),
    case when v_order_type = 'reserva' then v_reservation end,
    case when v_order_type = 'reserva' then public.try_int(p_order->>'people_count') end,
    case when v_order_type = 'restaurante' then nullif(public.try_int(p_order->>'table_number'), 0)::smallint end,
    case when v_order_type = 'domicilio' then v_address end,
    case when v_order_type = 'domicilio' then nullif(trim(coalesce(p_order->>'delivery_reference', '')), '') end,
    v_billing_type::public.billing_type,
    nullif(trim(coalesce(p_order->>'billing_name', '')), ''),
    case when v_billing_type = 'factura' then p_order->>'billing_id' end,
    v_email,
    case when v_billing_type = 'factura' then nullif(trim(coalesce(p_order->>'billing_address', '')), '') end,
    nullif(p_order->>'payment_receipt_url', ''),
    case when v_consumed = '{}'::jsonb then null else v_consumed end,
    v_consent,
    case when v_consent is not null then now() end,
    v_allergy,
    case when v_allergy is not null then now() end,
    v_loyalty
  );

  insert into public.order_items (
    order_id, menu_item_id, name, variant_label, quantity, unit_price, subtotal, combo, notes
  )
  select
    v_order_id,
    (l->>'menu_item_id')::uuid,
    l->>'name',
    l->>'variant_label',
    (l->>'quantity')::int,
    (l->>'unit_price')::numeric,
    (l->>'subtotal')::numeric,
    (l->>'combo')::boolean,
    l->>'notes'
  from jsonb_array_elements(v_lines) l;

  -- H15a: la ubicación validada arriba (coordenadas ya redondeadas a ~11 m).
  if v_loc_info is not null then
    insert into public.order_delivery (order_id, lat, lng, source, accuracy_m, zone_id, cell_id, distance_km)
    values (v_order_id, v_loc_lat, v_loc_lng, v_loc_source, v_loc_acc::int,
            (v_loc_info->>'zone_id')::uuid, v_loc_info->>'cell_id',
            (v_loc_info->>'distance_km')::numeric);
  end if;

  return jsonb_build_object('ok', true, 'order_id', v_order_id, 'total', v_total + v_fee,
    'delivery_fee', v_fee, 'items', v_out_count);

exception
  when unique_violation then
    -- Dos reintentos a la vez con la misma clave: el segundo devuelve el
    -- pedido que ganó la carrera (el stock ya se descontó una sola vez).
    if v_client_ref is not null then
      select id, total into v_existing from public.orders where client_ref = v_client_ref;
      if found then
        return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
          'items', (select count(*) from public.order_items where order_id = v_existing.id),
          'duplicate', true);
      end if;
    end if;
    raise warning 'create_order falló: % / %', sqlstate, sqlerrm;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No pudimos procesar el pedido. Intenta de nuevo en un momento.');
  when others then
    raise warning 'create_order falló: % / %', sqlstate, sqlerrm;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No pudimos procesar el pedido. Intenta de nuevo en un momento.');
end;
$fn$;

revoke all on function public.create_order(jsonb, jsonb) from public;
grant execute on function public.create_order(jsonb, jsonb) to anon, authenticated;
comment on function public.create_order(jsonb, jsonb) is
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento vigente, guarda alergias solo con autorización, valida cédula/RUC, teléfono y dirección, limita intentos por IP, teléfono y en total, es idempotente por client_ref, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo. Desde H11a, un pedido creado por el admin queda sin customer_id y con created_by = admin. Desde H15a acepta una ubicación de entrega opcional (module_mapa). Desde H16 el admin puede vincular un cliente frecuente con consentimiento vigente (module_clientes). Desde DR22 suma al total la tarifa de envío por distancia (o la que fija el admin) y la guarda en delivery_fee con su origen. Desde G02 pone la sucursal y el canal del pedido. Desde G03 el personal con orders.create registra pedidos en su alcance, y cobrar pide payments.confirm. Desde G05, con module_caja, cobrar en efectivo pide el turno abierto.';

