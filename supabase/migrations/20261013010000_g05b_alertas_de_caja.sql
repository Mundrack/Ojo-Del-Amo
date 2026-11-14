-- =====================================================================
-- G05b · Alertas de caja: anulaciones en efectivo y faltantes repetidos
-- (pedido del dueño, 2026-10-12; docs/25 §5.2 y docs/28 caja).
--
-- El conteo ciego de G05 ya no entrega el esperado antes de contar. Esto
-- cierra lo que quedaba abierto:
--   · un cobro en efectivo que se cancela, se marca reembolsado, se borra o
--     cambia a otra forma de pago sale de lo que «debería» haber en la
--     caja. Ahora cada uno queda con su foto (forma de pago, total y turno)
--     en order_events, y también el cambio de forma de pago (evento
--     «metodo»), que antes no se registraba;
--   · cash_voids_report: la lista de esas anulaciones, quién y cuánto, para
--     quien ve las finanzas (el dueño y contabilidad);
--   · cash_alerts: alerta por persona si llega a N anulaciones en D días
--     (cash_alert_count y cash_alert_days, 3 y 7 por defecto), o si cierra
--     con faltante N veces en D días aunque cada faltante quede bajo el
--     umbral de revisión. Las anulaciones del dueño no generan alerta;
--   · al cerrar su turno, el cajero ya no ve la diferencia ni si va a
--     revisión, y my_cash_context ya no le dice el umbral de revisión: con
--     esos dos datos se podía sacar de a poco sin que nadie lo note.
-- Los faltantes no se descuentan del sueldo (CT art. 44, docs/25 §5.2).
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) La foto de cada evento del pedido
-- ---------------------------------------------------------------------
alter table public.order_events add column if not exists payment_method text;
alter table public.order_events add column if not exists total numeric(12,2);
alter table public.order_events add column if not exists cash_session_id uuid;
create index if not exists order_events_actor_at_idx on public.order_events (actor, at desc)
  where actor is not null;

create or replace function public.log_order_event()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    insert into public.order_events (order_id, actor, event, to_status, to_payment,
      payment_method, total, cash_session_id)
    values (new.id, auth.uid(), 'creado', new.status, new.payment_status,
      new.payment_method::text, new.total, new.cash_session_id);
  else
    if new.status is distinct from old.status then
      insert into public.order_events (order_id, actor, event, from_status, to_status,
        payment_method, total, cash_session_id)
      values (new.id, auth.uid(), 'estado', old.status, new.status,
        new.payment_method::text, new.total, coalesce(new.cash_session_id, old.cash_session_id));
    end if;
    if new.payment_status is distinct from old.payment_status then
      insert into public.order_events (order_id, actor, event, from_payment, to_payment,
        payment_method, total, cash_session_id)
      values (new.id, auth.uid(), 'pago', old.payment_status, new.payment_status,
        new.payment_method::text, new.total, coalesce(new.cash_session_id, old.cash_session_id));
    end if;
    -- G05b: el cambio de forma de pago (de efectivo a otra sale de la caja).
    if new.payment_method is distinct from old.payment_method then
      insert into public.order_events (order_id, actor, event, payment_method, total, cash_session_id, note)
      values (new.id, auth.uid(), 'metodo', new.payment_method::text, new.total,
        coalesce(new.cash_session_id, old.cash_session_id),
        left(coalesce(old.payment_method::text, '-') || ' → ' || coalesce(new.payment_method::text, '-'), 300));
    end if;
  end if;
  return null;
end $$;
revoke all on function public.log_order_event() from public, anon, authenticated;
drop trigger if exists trg_log_order_event on public.orders;
create trigger trg_log_order_event
  after insert or update of status, payment_status, payment_method on public.orders
  for each row execute function public.log_order_event();

create or replace function public.log_order_delete()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  insert into public.order_events (order_id, actor, event, from_status, from_payment,
    payment_method, total, cash_session_id, note)
  values (old.id, auth.uid(), 'eliminado', old.status, old.payment_status,
    old.payment_method::text, old.total, old.cash_session_id,
    left('total ' || old.total::text || ' · ' || old.order_type::text, 300));
  return old;
end $$;
revoke all on function public.log_order_delete() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) Los ajustes de la alerta (el dueño los cambia)
-- ---------------------------------------------------------------------
insert into public.app_settings (key, value) values
  ('cash_alert_count', '3'::jsonb),
  ('cash_alert_days', '7'::jsonb)
on conflict (key) do nothing;

-- validate_app_setting · versión G03 + G05 + G05b (alerta de caja)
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
  elsif p_key = 'cash_alert_count' then
    if jsonb_typeof(p_value) = 'number' and public.try_int(v) between 1 and 50 then return null; end if;
    return 'La alerta de caja se dispara desde 1 hasta 50 casos.';
  elsif p_key = 'cash_alert_days' then
    if jsonb_typeof(p_value) = 'number' and public.try_int(v) between 1 and 90 then return null; end if;
    return 'La ventana de la alerta de caja va de 1 a 90 días.';
  elsif p_key = 'delivery_fee_beyond' then
    if v in ('whatsapp', 'reject') then return null; end if;
    return 'Fuera del último tramo: «whatsapp» (se acuerda por WhatsApp) o «reject» (no se entrega).';
  end if;
  return 'Clave de configuración desconocida.';
end $$;
revoke all on function public.validate_app_setting(text, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) Las anulaciones en efectivo desde una fecha (interna): cancelado,
--    reembolsado, eliminado, cambio de forma de pago y devoluciones en caja.
--    Los eventos de antes de G05b no tienen foto: se completan con el pedido.
-- ---------------------------------------------------------------------
create or replace function public.cash_voids(p_since timestamptz)
returns table (at timestamptz, kind text, order_id uuid, person uuid, total numeric,
               branch_id uuid, cash_session_id uuid, note text)
language sql stable security definer
set search_path = public
as $$
  select e.at,
         case when e.event = 'estado' then 'cancelado'
              when e.event = 'pago' then 'reembolsado'
              when e.event = 'eliminado' then 'eliminado'
              else 'cambio_de_pago' end,
         e.order_id, e.actor, coalesce(e.total, o.total),
         o.branch_id, coalesce(e.cash_session_id, o.cash_session_id), e.note
    from public.order_events e
    left join public.orders o on o.id = e.order_id
   where e.at >= p_since and e.actor is not null
     and ((e.event = 'estado' and e.to_status = 'cancelada'
           and coalesce(e.payment_method, o.payment_method::text) = 'efectivo')
       or (e.event = 'pago' and e.to_payment = 'reembolsada'
           and coalesce(e.payment_method, o.payment_method::text) = 'efectivo')
       or (e.event = 'eliminado' and e.payment_method = 'efectivo')
       or (e.event = 'metodo' and e.note like 'efectivo →%'))
  union all
  select m.created_at, 'devolucion_caja', null, m.created_by, m.amount, s.branch_id, m.session_id, m.reason
    from public.cash_movements m join public.cash_sessions s on s.id = m.session_id
   where m.created_at >= p_since and m.kind = 'refund' and m.rejected_at is null;
$$;
revoke all on function public.cash_voids(timestamptz) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 4) Las alertas
-- ---------------------------------------------------------------------
create table if not exists public.cash_alerts (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null default public.current_tenant_id()
              references public.tenants(id) on delete cascade,
  kind        text not null check (kind in ('voids', 'shortages')),
  person_id   uuid not null,
  window_days int not null check (window_days between 1 and 90),
  threshold   int not null check (threshold between 1 and 50),
  events      int not null check (events >= 0),
  amount      numeric(12,2) not null default 0,
  first_at    timestamptz,
  last_at     timestamptz,
  created_at  timestamptz not null default now(),
  reviewed_by uuid,
  reviewed_at timestamptz,
  review_note text check (review_note is null or char_length(review_note) <= 500)
);
-- Una alerta abierta por persona y tipo: se va actualizando hasta que se revisa.
create unique index if not exists cash_alerts_open_uidx
  on public.cash_alerts (person_id, kind) where reviewed_at is null;

alter table public.cash_alerts enable row level security;
revoke all on public.cash_alerts from anon;
revoke insert, update, delete, truncate on public.cash_alerts from authenticated;
drop policy if exists cash_alerts_select on public.cash_alerts;
create policy cash_alerts_select on public.cash_alerts for select to authenticated
  using (tenant_id = public.current_tenant_id() and (select public.has_permission('finance.view')));

-- Revisa si una persona llegó al umbral y abre o actualiza su alerta.
create or replace function public.cash_alert_check(p_person uuid, p_kind text)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_days   int := coalesce(public.try_int((select value #>> '{}' from public.app_settings where key = 'cash_alert_days')), 7);
  v_min    int := coalesce(public.try_int((select value #>> '{}' from public.app_settings where key = 'cash_alert_count')), 3);
  v_since  timestamptz := now() - make_interval(days => v_days);
  v_events int;
  v_amount numeric;
  v_first  timestamptz;
  v_last   timestamptz;
begin
  -- El dueño anula como parte de su trabajo; las alertas son del personal.
  if p_person is null or exists (select 1 from public.profiles where id = p_person and role = 'admin') then
    return;
  end if;
  if p_kind = 'voids' then
    select count(*), coalesce(sum(v.total), 0), min(v.at), max(v.at)
      into v_events, v_amount, v_first, v_last
      from public.cash_voids(v_since) v where v.person = p_person;
  else
    select count(*), coalesce(sum(-s.difference), 0), min(s.closed_at), max(s.closed_at)
      into v_events, v_amount, v_first, v_last
      from public.cash_sessions s
     where s.opened_by = p_person and s.status = 'closed' and s.difference < 0 and s.closed_at >= v_since;
  end if;
  if v_events < v_min then
    return;
  end if;
  update public.cash_alerts
     set events = v_events, amount = v_amount, first_at = v_first, last_at = v_last,
         window_days = v_days, threshold = v_min
   where person_id = p_person and kind = p_kind and reviewed_at is null;
  if not found then
    insert into public.cash_alerts (kind, person_id, window_days, threshold, events, amount, first_at, last_at)
    values (p_kind, p_person, v_days, v_min, v_events, v_amount, v_first, v_last);
    insert into public.audit_log (actor, action, target_type, target_id, detail)
    values (null, 'cash.alert', 'profile', p_person::text,
            jsonb_build_object('kind', p_kind, 'events', v_events, 'amount', v_amount, 'days', v_days));
  end if;
end $$;
revoke all on function public.cash_alert_check(uuid, text) from public, anon, authenticated;

-- Los disparadores: anulación de un pedido, devolución en caja y cierre con faltante.
create or replace function public.order_events_cash_alert()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if exists (select 1 from public.cash_voids(new.at) v
              where v.person = new.actor and v.order_id = new.order_id and v.at = new.at) then
    perform public.cash_alert_check(new.actor, 'voids');
  end if;
  return null;
end $$;
revoke all on function public.order_events_cash_alert() from public, anon, authenticated;
drop trigger if exists trg_order_events_cash_alert on public.order_events;
create trigger trg_order_events_cash_alert
  after insert on public.order_events
  for each row when (new.actor is not null and new.event in ('estado', 'pago', 'eliminado', 'metodo'))
  execute function public.order_events_cash_alert();

create or replace function public.cash_movements_cash_alert()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  perform public.cash_alert_check(new.created_by, 'voids');
  return null;
end $$;
revoke all on function public.cash_movements_cash_alert() from public, anon, authenticated;
drop trigger if exists trg_cash_movements_cash_alert on public.cash_movements;
create trigger trg_cash_movements_cash_alert
  after insert on public.cash_movements
  for each row when (new.kind = 'refund')
  execute function public.cash_movements_cash_alert();

create or replace function public.cash_sessions_cash_alert()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  perform public.cash_alert_check(new.opened_by, 'shortages');
  return null;
end $$;
revoke all on function public.cash_sessions_cash_alert() from public, anon, authenticated;
drop trigger if exists trg_cash_sessions_cash_alert on public.cash_sessions;
create trigger trg_cash_sessions_cash_alert
  after update of status on public.cash_sessions
  for each row when (old.status = 'open' and new.status = 'closed' and new.difference < 0)
  execute function public.cash_sessions_cash_alert();

-- ---------------------------------------------------------------------
-- 5) Lo que ve quien revisa las finanzas: las anulaciones, por persona, y
--    las alertas; y la revisión de cada alerta.
-- ---------------------------------------------------------------------
create or replace function public.cash_voids_report(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_days  int := coalesce(public.try_int(p->>'days'), 30);
  v_since timestamptz;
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
       where v.branch_id is null or b.tenant_id = public.current_tenant_id()), '[]'::jsonb),
    'people', coalesce((
      select jsonb_agg(jsonb_build_object(
               'person', coalesce(nullif(pr.full_name, ''), pr.email, '—'),
               'events', x.events, 'amount', x.amount, 'owner', pr.role = 'admin')
             order by x.events desc)
        from (select person, count(*) as events, sum(total) as amount
                from public.cash_voids(v_since) group by person) x
        left join public.profiles pr on pr.id = x.person), '[]'::jsonb),
    'alerts', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', a.id, 'kind', a.kind, 'person', coalesce(nullif(pr.full_name, ''), pr.email, '—'),
               'events', a.events, 'amount', a.amount, 'window_days', a.window_days,
               'threshold', a.threshold, 'first_at', a.first_at, 'last_at', a.last_at,
               'reviewed_at', a.reviewed_at, 'review_note', a.review_note,
               'own', a.person_id = auth.uid())
             order by a.reviewed_at nulls first, a.last_at desc)
        from public.cash_alerts a left join public.profiles pr on pr.id = a.person_id
       where a.tenant_id = public.current_tenant_id()
         and (a.reviewed_at is null or a.reviewed_at >= now() - interval '90 days')), '[]'::jsonb));
end $$;
revoke all on function public.cash_voids_report(jsonb) from public, anon;
grant execute on function public.cash_voids_report(jsonb) to authenticated;

create or replace function public.review_cash_alert(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id   uuid := public.try_uuid(p->>'alert_id');
  v_note text := btrim(coalesce(p->>'note', ''));
begin
  if not public.has_permission('finance.view') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para revisar las alertas de caja.');
  end if;
  if char_length(v_note) not between 3 and 500 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe qué se revisó.');
  end if;
  update public.cash_alerts
     set reviewed_by = auth.uid(), reviewed_at = now(), review_note = v_note
   where id = v_id and reviewed_at is null and tenant_id = public.current_tenant_id()
     -- Nadie revisa su propia alerta, salvo el dueño.
     and (person_id <> auth.uid() or public.is_admin());
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Esa alerta ya se revisó o es tuya.');
  end if;
  perform public.log_audit('cash.alert_reviewed', 'cash_alert', v_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.review_cash_alert(jsonb) from public, anon;
grant execute on function public.review_cash_alert(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 6) Conteo ciego más estricto
-- ---------------------------------------------------------------------
-- submit_cash_count · versión G05 + G05b: al cerrar, el cajero no ve la
-- diferencia ni si va a revisión (lo ve quien revisa las finanzas).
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
    return public.cash_close(v_session.id, v_counted, false) - 'difference' - 'needs_review';
  end if;
  return jsonb_build_object('ok', true, 'closed', false, 'attempts_left', 2 - v_attempt);
end $$;
revoke all on function public.submit_cash_count(jsonb) from public, anon;
grant execute on function public.submit_cash_count(jsonb) to authenticated;

-- my_cash_context · versión G05 + G05b: el umbral de revisión solo lo ve
-- quien revisa las finanzas o el dueño.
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
         and public.has_permission('cash.grant_temporary', s.branch_id)), '[]'::jsonb));
end $$;
revoke all on function public.my_cash_context() from public, anon;
grant execute on function public.my_cash_context() to authenticated;
