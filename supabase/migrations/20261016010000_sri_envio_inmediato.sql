-- =====================================================================
-- 3.1 · El envío al SRI: automático e inmediato al cobrar, para toda venta
-- cobrada y sin duplicados (fila 3.1 del plan de la fase 2 del dueño,
-- bloque 3; docs/22 §3.2 y §3.8, docs/02 «Envío inmediato al SRI», D44).
--
-- Texto de la fila, decidido por el dueño: «Base del envío: automático e
-- inmediato al cobrar. El reloj automático queda de respaldo cada minuto
-- (hoy, cada 5) y reintenta como máximo cada 15 minutos (hoy, hasta cada 6
-- horas). Toda venta cobrada se factura sola, también a consumidor final
-- (hoy no). Si una venta no se puede facturar, queda a la vista como
-- "Venta cobrada sin comprobante". Permisos nuevos "ver facturas" y
-- "enviar facturas"; la base de datos impide que quien cobra en caja
-- envíe.» El envío automático sale SOLO cuando se confirma el pago.
--
--   1) Permisos invoices.view («Ver facturas electrónicas») e invoices.send
--      («Enviar al SRI y emitir notas de crédito»), área invoices. Ningún
--      rol del sistema los recibe: los tiene el dueño y él los da en
--      Gerencia → Roles. Valen para todo el negocio (has_tenant_permission).
--   2) electronic_invoices suma claimed_until (la reserva de quien la está
--      enviando), sent_at (la primera respuesta de recepción) y rejected_at
--      (la primera devolución o no autorización); cada intento suma su
--      origen (cobro, reloj, manual o reintento) y quién lo pidió.
--   3) uninvoiced_sales: una fila por venta cobrada que no se pudo facturar,
--      con el mensaje real de la base. Se resuelve sola cuando la venta se
--      factura, se cancela o se revierte su cobro.
--   4) orders_auto_invoice v2: factura toda venta cobrada (con datos o a
--      consumidor final), salvo las canceladas y las de la semilla de
--      demostración, también al reactivar un pedido cobrado (el disparador
--      mira el cobro y el estado). La semilla solo se reconoce con señales
--      del servidor: la marca client_ref (que manda el navegador) más el
--      cobro registrado por el dueño al crear el pedido o en el mismo cambio
--      que le fija su fecha real. Si sale bien, despierta al firmador en el
--      acto con el id de la factura (sri_dispatch_now: pg_net encola la
--      petición dentro de la transacción y la manda después del commit; si
--      el cobro se deshace, no sale nada). Si falla, la venta queda «cobrada
--      sin comprobante».
--   5) La cola sin duplicados: sri_claim_invoices reserva las facturas con
--      for update skip locked (la Edge Function, de una en una);
--      sri_due_invoices v2 no ve lo reservado; record_invoice_result v3 es
--      monotónica (nunca sale de autorizada ni de anulada), guarda sent_at,
--      rejected_at, el origen y el actor, y libera la reserva al terminar.
--   6) La espera entre reintentos tiene tope de 15 minutos (sri_retry_delay
--      v2; antes, 6 horas).
--   7) Separación de funciones: invoice_send_allowed() es el dueño, o
--      invoices.send sin payments.confirm ni cash.operate en ninguna
--      sucursal (también un permiso temporal cuenta). La exigen
--      sri_send_authorize v2, sri_queue_authorize (nueva) y prepare_invoice
--      v4; save_role rechaza un rol que junte invoices.send con cobrar o
--      con la caja.
--   8) invoices.view lee las facturas, sus líneas e intentos, las
--      solicitudes de nota de crédito, las ventas sin comprobante y los
--      archivos del bucket invoices.
--   9) El reloj sri-dispatch pasa de */5 a */1 (de respaldo) con
--      cron.alter_job, que conserva si está activo; jobs_dispatch usa el
--      nuevo jobs_post, el mismo que usa sri_dispatch_now con su origen.
--
-- Idempotente y no destructiva: columnas con if not exists, tabla nueva,
-- create or replace (cada función copia el cuerpo vigente más reciente),
-- drop policy/trigger/constraint if exists + create, on conflict.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Los permisos «ver facturas» y «enviar facturas»
-- ---------------------------------------------------------------------
insert into public.permissions (key, area, sort_order) values
  ('invoices.view', 'invoices', 40),
  ('invoices.send', 'invoices', 41)
on conflict (key) do update set area = excluded.area, sort_order = excluded.sort_order;

-- ---------------------------------------------------------------------
-- 2) Columnas: la reserva, las fechas que prueban el envío y el origen
-- ---------------------------------------------------------------------
alter table public.electronic_invoices add column if not exists claimed_until timestamptz;
alter table public.electronic_invoices add column if not exists sent_at timestamptz;
alter table public.electronic_invoices add column if not exists rejected_at timestamptz;
comment on column public.electronic_invoices.claimed_until is
  '3.1: hasta cuándo la tiene reservada el proceso que la envía (sri_claim_invoices); null = libre.';
comment on column public.electronic_invoices.sent_at is
  '3.1: la primera respuesta de recepción del SRI (RECIBIDA o DEVUELTA): la prueba de que se transmitió.';
comment on column public.electronic_invoices.rejected_at is
  '3.1: la primera vez que quedó devuelta o no autorizada; desde ahí corren las 24 horas para corregirla.';

alter table public.electronic_invoice_attempts add column if not exists origin text;
alter table public.electronic_invoice_attempts add column if not exists actor uuid;
alter table public.electronic_invoice_attempts drop constraint if exists electronic_invoice_attempts_origin_check;
alter table public.electronic_invoice_attempts add constraint electronic_invoice_attempts_origin_check
  check (origin is null or origin in ('cobro', 'reloj', 'manual', 'reintento'));
comment on column public.electronic_invoice_attempts.origin is
  '3.1: qué despertó el envío: el cobro (envío inmediato), el reloj de respaldo, una persona (manual) o un reintento automático. Null en los intentos de antes de 3.1.';
comment on column public.electronic_invoice_attempts.actor is
  '3.1: quién pidió el envío manual (null si fue automático).';

-- La cola que mira el reloj cada minuto: solo las que faltan enviar.
create index if not exists electronic_invoices_queue_idx
  on public.electronic_invoices (tenant_id, created_at)
  where status in ('pendiente', 'firmada', 'recibida');

-- ---------------------------------------------------------------------
-- 3) «Venta cobrada sin comprobante»: una fila por pedido
-- ---------------------------------------------------------------------
create table if not exists public.uninvoiced_sales (
  order_id        uuid primary key references public.orders(id) on delete cascade,
  tenant_id       uuid not null default public.current_tenant_id()
                  references public.tenants(id) on delete cascade,
  branch_id       uuid references public.branches(id) on delete set null,
  error           text not null check (char_length(error) between 1 and 40),
  message         text not null check (char_length(message) between 1 and 300),
  attempts        int not null default 1 check (attempts >= 1),
  first_failed_at timestamptz not null default now(),
  last_attempt_at timestamptz not null default now(),
  resolved_at     timestamptz,
  resolution      text check (resolution is null or resolution in ('facturada', 'cancelada', 'descartada')),
  resolved_by     uuid,
  note            text check (note is null or char_length(note) <= 300),
  constraint uninvoiced_sales_resolved_check check ((resolved_at is null) = (resolution is null))
);
comment on table public.uninvoiced_sales is
  '3.1: ventas cobradas que no se pudieron facturar solas, con el mensaje de la base (por ejemplo, el tope de consumidor final o la configuración incompleta). No se reintentan solas (la fecha de emisión sería otra): se emiten a mano. Se resuelven solas al facturarse (facturada) o al cancelarse o revertirse el cobro (cancelada).';
create index if not exists uninvoiced_sales_tenant_idx
  on public.uninvoiced_sales (tenant_id, resolved_at, first_failed_at);
create index if not exists uninvoiced_sales_branch_idx on public.uninvoiced_sales (branch_id);

alter table public.uninvoiced_sales enable row level security;
revoke all on public.uninvoiced_sales from anon;
revoke insert, update, delete, truncate on public.uninvoiced_sales from authenticated;
drop policy if exists uninvoiced_sales_viewer_select on public.uninvoiced_sales;
create policy uninvoiced_sales_viewer_select on public.uninvoiced_sales
  for select to authenticated
  using (tenant_id = (select public.current_tenant_id())
         and (select public.has_tenant_permission('invoices.view')));

-- ---------------------------------------------------------------------
-- 4) Quién puede enviar: el dueño, o «enviar facturas» sin cobrar ni caja
-- ---------------------------------------------------------------------
-- Interna. La mira cada acción de envío o emisión en el momento, así que
-- cubre también un permiso temporal de caja (temporary_grants) que llegue
-- después de dar «enviar facturas».
create or replace function public.invoice_send_allowed()
returns boolean
language plpgsql stable security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    return false;
  end if;
  if public.is_admin() then
    return true;
  end if;
  -- Quien cobra (payments.confirm) u opera la caja (cash.operate) en alguna
  -- sucursal no envía al SRI (separación de funciones, D-f del bloque 3).
  return public.has_tenant_permission('invoices.send')
     and cardinality(public.permission_branches('payments.confirm')) = 0
     and cardinality(public.permission_branches('cash.operate')) = 0;
end $$;
revoke all on function public.invoice_send_allowed() from public, anon, authenticated;

-- La respuesta única cuando no puede enviar, con el porqué.
create or replace function public.invoice_send_denied()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if auth.uid() is not null and public.has_tenant_permission('invoices.send') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Quien cobra o abre la caja no envía facturas al SRI: lo hace otra persona (separación de funciones).');
  end if;
  return jsonb_build_object('ok', false, 'error', 'forbidden',
    'message', 'Solo el dueño o quien tiene el permiso «Enviar facturas» envía facturas al SRI.');
end $$;
revoke all on function public.invoice_send_denied() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 5) La espera entre intentos: 1, 2, 4, 8 y 15 minutos (antes, hasta 6 h)
-- ---------------------------------------------------------------------
create or replace function public.sri_retry_delay(p_attempt int)
returns interval
language plpgsql immutable
set search_path = ''
as $$
declare
  -- Tope de la espera (fila 3.1). Gemela de RETRY_MAX_MINUTES en
  -- supabase/functions/sri-invoices/soap.ts; tests/unit/sri-xml.test.ts
  -- compara las dos.
  c_max_minutes  constant int := 15;
  -- 2^30 todavía cabe en un int (antes, del intento 33 en adelante, el
  -- exponente desbordaba el cast); más allá manda el tope igual.
  c_max_exponent constant int := 30;
begin
  return make_interval(mins => least(
    power(2, least(greatest(coalesce(p_attempt, 1) - 1, 0), c_max_exponent))::int,
    c_max_minutes));
end $$;
revoke all on function public.sri_retry_delay(int) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 6) La cola: lo que toca enviar (sin lo reservado) y la reserva
-- ---------------------------------------------------------------------
-- sri_due_invoices · versión H26 + 3.1: no ve lo que otro proceso reservó.
-- La usan jobs_dispatch y sri_dispatch_now para saber si hay algo que hacer.
create or replace function public.sri_due_invoices(p_limit int)
returns uuid[]
language sql stable security definer
set search_path = public
as $$
  select coalesce(array_agg(id), '{}') from (
    select id from public.electronic_invoices
     where tenant_id = public.current_tenant_id()
       and status in ('pendiente', 'firmada', 'recibida')
       and (next_attempt_at is null or next_attempt_at <= now())
       and (claimed_until is null or claimed_until <= now())
       and public.is_module_enabled('module_facturacion')
     order by created_at
     limit greatest(least(coalesce(p_limit, 10), 50), 1)) due;
$$;
revoke all on function public.sri_due_invoices(int) from public, anon, authenticated;
grant execute on function public.sri_due_invoices(int) to service_role;

-- La reserva (solo service_role, el firmador): toma hasta p_limit facturas
-- que nadie tiene, con for update skip locked, y las marca por 2 minutos.
-- Dos procesos a la vez (el envío inmediato, el reloj y una persona) nunca
-- toman la misma mientras la reserva esté vigente. Por eso la Edge Function
-- reserva de una en una, justo antes de procesarla: cada paso renueva la
-- reserva (record_invoice_result) y cada llamada al SRI corta a los 20 s
-- (SRI_TIMEOUT_MS de soap.ts), así que un paso siempre cabe en los 2
-- minutos. Si la corrida muere a mitad, la factura vuelve a la cola cuando
-- vence su reserva. Una autorizada o anulada nunca se entrega.
--   · p_ids: solo esas (el envío de una factura, «enviar todo lo
--     pendiente»); null = la cola.
--   · p_force: sin esperar su próximo intento (lo pide una persona). Con
--     ids explícitos y force, también una devuelta o no autorizada, que la
--     persona corrigió y reenvía con la misma clave (docs/22 §3.7).
create or replace function public.sri_claim_invoices(p_limit int, p_ids uuid[], p_force boolean)
returns uuid[]
language plpgsql security definer
set search_path = public
as $$
declare
  -- Lo que dura la reserva; record_invoice_result la extiende mientras avanza.
  c_claim         constant interval := interval '2 minutes';
  c_default_batch constant int := 10;
  c_max_batch     constant int := 50;
  v_force         boolean := coalesce(p_force, false);
  v_ids           uuid[];
begin
  if not public.is_module_enabled('module_facturacion') then
    return '{}';
  end if;
  with due as (
    select i.id from public.electronic_invoices i
     where i.tenant_id = public.current_tenant_id()
       and (i.claimed_until is null or i.claimed_until <= now())
       and (i.status in ('pendiente', 'firmada', 'recibida')
            or (p_ids is not null and v_force and i.status in ('devuelta', 'no_autorizada')))
       and (p_ids is null or i.id = any (p_ids))
       and (v_force or i.next_attempt_at is null or i.next_attempt_at <= now())
     order by i.created_at, i.id
     limit greatest(least(coalesce(p_limit, c_default_batch), c_max_batch), 1)
       for update skip locked
  ), claimed as (
    update public.electronic_invoices e set claimed_until = now() + c_claim
      from due where e.id = due.id
    returning e.id, e.created_at
  )
  select coalesce(array_agg(id order by created_at, id), '{}') into v_ids from claimed;
  return v_ids;
end $$;
revoke all on function public.sri_claim_invoices(int, uuid[], boolean) from public, anon, authenticated;
grant execute on function public.sri_claim_invoices(int, uuid[], boolean) to service_role;

-- ---------------------------------------------------------------------
-- 7) record_invoice_result · versión H26 + H27 + 3.1: monotónica, con las
--    fechas que prueban el envío, el origen y la reserva
-- ---------------------------------------------------------------------
create or replace function public.record_invoice_result(p_invoice uuid, p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- La misma duración de la reserva que sri_claim_invoices.
  c_claim       constant interval := interval '2 minutes';
  c_service_max constant int := 40;
  c_outcome_max constant int := 200;
  c_note_max    constant int := 200;
  v_inv         public.electronic_invoices%rowtype;
  v_status      text;
  v_origin      text;
  v_transient   boolean;
  v_release     boolean;
  v_locked      boolean;
  v_ignored     boolean := false;
  v_final       text;
  v_attempts    int;
begin
  -- Se valida antes de castear: los booleanos se comparan como JSON.
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Resultado no válido.');
  end if;
  v_status := p->>'status';
  v_origin := nullif(p->>'origin', '');
  v_transient := coalesce(p->'transient' = 'true'::jsonb, false);
  v_release := coalesce(p->'release' = 'true'::jsonb, false);
  if v_status is not null and v_status not in
     ('pendiente', 'firmada', 'recibida', 'devuelta', 'autorizada', 'no_autorizada') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Estado no válido.');
  end if;
  if v_origin is not null and v_origin not in ('cobro', 'reloj', 'manual', 'reintento') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Origen no válido.');
  end if;
  select * into v_inv from public.electronic_invoices where id = p_invoice for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa factura no existe.');
  end if;

  -- Monotónica (3.1): una autorizada o una anulada no vuelve atrás. Un
  -- intento tardío (otro proceso, una respuesta que llegó después) queda en
  -- la bitácora de intentos y no cambia nada más.
  v_locked := v_inv.status in ('autorizada', 'anulada');
  if v_locked and v_status is not null and v_status <> v_inv.status then
    v_ignored := true;
    v_status := null;
    v_transient := false;
  end if;
  v_final := coalesce(v_status, v_inv.status);
  v_attempts := v_inv.attempts + 1;

  insert into public.electronic_invoice_attempts (invoice_id, service, outcome, messages, origin, actor)
  values (p_invoice, left(coalesce(p->>'service', 'firma'), c_service_max),
          left(coalesce(p->>'outcome', ''), c_outcome_max),
          coalesce(p->'messages', '[]'::jsonb), v_origin, public.try_uuid(p->>'actor'));
  update public.electronic_invoices set
    status = v_final,
    attempts = v_attempts,
    sri_messages = case when p ? 'messages' and not v_ignored then p->'messages' else sri_messages end,
    authorization_number = case when v_locked then authorization_number
                                else coalesce(p->>'authorization_number', authorization_number) end,
    authorized_at = case when v_locked then authorized_at
                         else coalesce(public.try_timestamptz(p->>'authorized_at'), authorized_at) end,
    xml_path = case when v_locked then xml_path else coalesce(p->>'xml_path', xml_path) end,
    ride_path = coalesce(p->>'ride_path', ride_path),
    emailed_at = case when p->'emailed' = 'true'::jsonb then now() else emailed_at end,
    email_note = case when p ? 'email_note' then left(p->>'email_note', c_note_max) else email_note end,
    -- La primera respuesta de recepción y la primera devolución (3.1).
    sent_at = coalesce(sent_at, case when p->>'service' = 'recepcion'
                                      and v_status in ('recibida', 'devuelta') then now() end),
    rejected_at = coalesce(rejected_at, case when v_status in ('devuelta', 'no_autorizada') then now() end),
    -- Un corte (o «en proceso») vuelve a la cola con espera creciente.
    next_attempt_at = case when v_ignored then next_attempt_at
                           when v_transient or v_status = 'recibida'
                           then now() + public.sri_retry_delay(v_attempts) end,
    -- La reserva se libera al terminar el paso (lo dice el firmador con
    -- release, o es un corte, o la factura llegó a un estado final); si
    -- sigue avanzando, se extiende.
    claimed_until = case
      when v_release or v_transient
           or v_final in ('autorizada', 'devuelta', 'no_autorizada', 'anulada') then null
      when claimed_until is not null then greatest(claimed_until, now() + c_claim)
      end
  where id = p_invoice;

  if v_status = 'autorizada' and v_inv.status <> 'autorizada' then
    insert into public.audit_log (actor, action, target_type, target_id, detail)
    values (null, 'sri.invoice_authorized', 'electronic_invoice', p_invoice::text,
            jsonb_build_object('environment', v_inv.environment));
  elsif v_status in ('devuelta', 'no_autorizada') then
    insert into public.audit_log (actor, action, target_type, target_id, detail)
    values (null, 'sri.invoice_rejected', 'electronic_invoice', p_invoice::text,
            jsonb_build_object('status', v_status));
  end if;
  return jsonb_build_object('ok', true, 'attempts', v_attempts, 'status', v_final, 'ignored', v_ignored);
end $$;
revoke all on function public.record_invoice_result(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.record_invoice_result(uuid, jsonb) to service_role;

-- ---------------------------------------------------------------------
-- 8) Pedir un envío: una factura (sri_send_authorize v2) o la cola
--    (sri_queue_authorize, nueva). Las llama la Edge Function con el JWT.
-- ---------------------------------------------------------------------
create or replace function public.sri_send_authorize(p_invoice uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_inv public.electronic_invoices%rowtype;
begin
  if not public.invoice_send_allowed() then
    return public.invoice_send_denied();
  end if;
  select * into v_inv from public.electronic_invoices where id = p_invoice and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa factura no existe.');
  end if;
  -- Desde aquí la respuesta lleva quién pide: «Reenviar» (el correo de una
  -- autorizada) sigue adelante con invalid_state o module_disabled y anota
  -- su intento con esa persona.
  if not public.is_module_enabled('module_facturacion') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled', 'actor', auth.uid(),
      'message', 'La facturación electrónica está apagada (Configuración → Módulos).');
  end if;
  if v_inv.status in ('autorizada', 'anulada') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'actor', auth.uid(),
      'message', 'Esa factura ya está autorizada.');
  end if;
  return jsonb_build_object('ok', true, 'invoice_id', v_inv.id, 'actor', auth.uid());
end $$;
revoke all on function public.sri_send_authorize(uuid) from public, anon;
grant execute on function public.sri_send_authorize(uuid) to authenticated;

-- La cola y «enviar todo lo pendiente»: quién puede, cuántas faltan y, de
-- las libres, las más viejas (la Edge Function las reserva de una en una).
--   · pending: todas las que faltan (pendiente, firmada o recibida);
--   · due: las que se pueden enviar ahora (libres y sin espera por un
--     intento anterior). «Enviar todo lo pendiente» devuelve esta cuenta como
--     remaining: lo que acaba de fallar espera su próximo intento y no cuenta,
--     así quien repite la llamada termina (revisión de 3.1);
--   · ids: primero las que se pueden enviar ahora, después las que esperan,
--     cada grupo de la más vieja a la más nueva.
create or replace function public.sri_queue_authorize()
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_ids_max constant int := 50;
  v_pending int;
  v_due     int;
  v_ids     uuid[];
begin
  if not public.invoice_send_allowed() then
    return public.invoice_send_denied();
  end if;
  if not public.is_module_enabled('module_facturacion') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'La facturación electrónica está apagada (Configuración → Módulos).');
  end if;
  select count(*),
         count(*) filter (where (claimed_until is null or claimed_until <= now())
                            and (next_attempt_at is null or next_attempt_at <= now()))
    into v_pending, v_due
    from public.electronic_invoices
   where tenant_id = public.current_tenant_id() and status in ('pendiente', 'firmada', 'recibida');
  select coalesce(array_agg(q.id order by q.waiting, q.created_at, q.id), '{}') into v_ids from (
    select id, created_at, coalesce(next_attempt_at > now(), false) as waiting
      from public.electronic_invoices
     where tenant_id = public.current_tenant_id() and status in ('pendiente', 'firmada', 'recibida')
       and (claimed_until is null or claimed_until <= now())
     order by waiting, created_at, id
     limit c_ids_max) q;
  return jsonb_build_object('ok', true, 'actor', auth.uid(), 'pending', v_pending, 'due', v_due,
    'ids', to_jsonb(v_ids));
end $$;
revoke all on function public.sri_queue_authorize() from public, anon;
grant execute on function public.sri_queue_authorize() to authenticated;

-- ---------------------------------------------------------------------
-- 9) El despertador: jobs_post (interna) y jobs_dispatch · versión H24 +
--    3.1 (el mismo cuerpo, con la petición en jobs_post)
-- ---------------------------------------------------------------------
-- Una petición a una Edge Function con la URL base y el token de Vault.
-- net.http_post solo encola una fila en net.http_request_queue: la manda
-- el worker de pg_net después del commit; si la transacción se deshace, no
-- sale nada. Sin los secretos (así está la pila local) no hace nada.
create or replace function public.jobs_post(p_function text, p_body jsonb)
returns boolean
language plpgsql security definer
set search_path = public
as $$
declare
  c_timeout_ms constant int := 30000;
  v_base       text;
  v_token      text;
begin
  if p_function is null or p_function !~ '^[a-z][a-z-]{0,39}$' then
    return false;
  end if;
  select decrypted_secret into v_base from vault.decrypted_secrets where name = 'jobs_base_url';
  select decrypted_secret into v_token from vault.decrypted_secrets where name = 'jobs_dispatch_token';
  if v_base is null or v_token is null then
    return false;
  end if;
  perform net.http_post(
    url := rtrim(v_base, '/') || '/' || p_function,
    body := coalesce(p_body, '{}'::jsonb),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-dispatch-token', v_token),
    timeout_milliseconds := c_timeout_ms);
  return true;
end $$;
revoke all on function public.jobs_post(text, jsonb) from public, anon, authenticated;

create or replace function public.jobs_dispatch(p_function text)
returns void
language plpgsql security definer
set search_path = public
as $$
begin
  if p_function not in ('sri-invoices', 'receipt-cleanup', 'compliance-reminders', 'ai-weekly', 'sources-collect') then
    return;
  end if;
  -- Solo si hay algo que hacer: la cola del SRI, archivos por borrar,
  -- recordatorios por mandar o una semana de la IA que todavía no está lista.
  if p_function = 'sri-invoices' and (not public.is_module_enabled('module_facturacion')
     or cardinality(public.sri_due_invoices(1)) = 0) then
    return;
  end if;
  if p_function = 'receipt-cleanup'
     and not exists (select 1 from public.receipt_cleanup_queue where processed_at is null)
     and jsonb_array_length(public.invoices_expired(1)) = 0
     and jsonb_array_length(public.employee_documents_to_remove(1)) = 0
     and jsonb_array_length(public.compliance_receipts_to_remove(1)) = 0 then
    return;
  end if;
  if p_function = 'compliance-reminders' and not public.compliance_reminders_pending() then
    return;
  end if;
  if p_function = 'ai-weekly' and exists (
       select 1 from public.weekly_briefs
        where tenant_id = public.current_tenant_id()
          and week_start = (date_trunc('week', now() at time zone 'America/Guayaquil'))::date
          and status = 'listo') then
    return;
  end if;
  -- Sin claves de YouTube ni de Meta no hay nada que recolectar.
  if p_function = 'sources-collect' and not exists (
       select 1 from public.integration_secrets
        where tenant_id = public.current_tenant_id() and provider in ('youtube', 'meta')) then
    return;
  end if;
  perform public.jobs_post(p_function, jsonb_build_object('action', 'process_queue'));
end $$;
revoke all on function public.jobs_dispatch(text) from public, anon, authenticated;

-- El envío inmediato al cobrar: una sola petición por transacción (un lote
-- de cobros despierta al firmador una vez), solo si hay algo en la cola. El
-- cuerpo lleva origin = cobro y el id de la factura que la despertó: la
-- Edge Function la reserva antes que el resto de la cola (así no espera
-- detrás de un atraso) y solo esa lleva el origen «cobro» en la bitácora;
-- las demás de la tanda, y las de otros cobros del mismo lote, salen como
-- la cola de respaldo (revisión de 3.1). La primera versión no tenía
-- parámetros: se quita (la migración no se publicó, pero una base local
-- pudo tenerla).
drop function if exists public.sri_dispatch_now();
create or replace function public.sri_dispatch_now(p_invoice uuid)
returns boolean
language plpgsql security definer
set search_path = public
as $$
begin
  if coalesce(current_setting('ojo.sri_dispatched', true), '') = '1' then
    return false;
  end if;
  if not public.is_module_enabled('module_facturacion')
     or cardinality(public.sri_due_invoices(1)) = 0 then
    return false;
  end if;
  perform set_config('ojo.sri_dispatched', '1', true);
  return public.jobs_post('sri-invoices', jsonb_build_object('action', 'process_queue', 'origin', 'cobro',
    'invoice_ids', case when p_invoice is null then '[]'::jsonb else jsonb_build_array(p_invoice) end));
end $$;
revoke all on function public.sri_dispatch_now(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 10) prepare_invoice · versión H25 + H26 + G16b + 3.1: también la
--     prepara quien puede enviar (invoice_send_allowed) y, desde la
--     revisión de P2, bloquea el pedido antes de mirarlo; el resto igual
-- ---------------------------------------------------------------------
create or replace function public.prepare_invoice(p_order uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_order    public.orders%rowtype;
  v_entity   public.legal_entities%rowtype;
  v_cfg      public.sri_issuer_settings%rowtype;
  v_estab    public.sri_establishments%rowtype;
  v_point    public.sri_emission_points%rowtype;
  v_register uuid;
  v_today    date := (now() at time zone 'America/Guayaquil')::date;
  v_type     text;
  v_bid      text;
  v_bname    text;
  v_payment  text;
  v_numeric  text;
  v_key48    text;
  v_key      text;
  v_id       uuid;
  v_line     int := 0;
  v_l        record;
  v_subtotal numeric := 0;
  v_taxsum   numeric := 0;
  v_tip      numeric := 0;
  v_rates    jsonb := '{}'::jsonb;
begin
  -- H26: también la factura automática del cobro (orders_auto_invoice
  -- marca la transacción con ojo.invoice_auto; un cliente no puede fijarla
  -- por la API). 3.1: y quien tiene «enviar facturas» sin cobrar ni caja.
  if not public.is_admin() and coalesce(current_setting('ojo.invoice_auto', true), '') <> '1'
     and not public.invoice_send_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño o quien envía facturas prepara facturas.');
  end if;
  if not public.is_module_enabled('module_facturacion') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'La facturación electrónica está apagada (Configuración → Módulos).');
  end if;
  -- El pedido se bloquea antes de mirarlo, como en confirm_payment y
  -- revert_payment (revisión de P2, P2-08): si alguien revierte el cobro a la
  -- vez, una de las dos espera a la otra. Así nunca queda un pedido pendiente
  -- con factura (la reversión ve la factura y responde has_invoice, o esta ve
  -- el pedido pendiente y responde invalid_state). En el cobro, el pedido ya
  -- está bloqueado por la misma transacción.
  select * into v_order from public.orders where id = p_order for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if v_order.payment_status <> 'pagada' or v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se factura un pedido cobrado: una factura a consumidor final ya no se anula.');
  end if;
  if exists (select 1 from public.electronic_invoices where order_id = p_order) then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Ese pedido ya tiene factura.');
  end if;

  -- Emisor, establecimiento y punto de emisión del pedido.
  select le.* into v_entity from public.branches b join public.legal_entities le on le.id = b.legal_entity_id
   where b.id = v_order.branch_id;
  select * into v_cfg from public.sri_issuer_settings where legal_entity_id = v_entity.id;
  select * into v_estab from public.sri_establishments where branch_id = v_order.branch_id;
  if v_entity.ruc is null or v_cfg.legal_entity_id is null or v_estab.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Completa el RUC, los datos del emisor y el establecimiento en Configuración → Facturación.');
  end if;
  -- La caja del cobro en efectivo; la web, su caja propia; si no, la principal.
  v_register := coalesce(
    (select cash_register_id from public.cash_sessions where id = v_order.cash_session_id),
    case when v_order.channel = 'web' then
      (select id from public.cash_registers where branch_id = v_order.branch_id and kind = 'web' limit 1) end,
    (select id from public.cash_registers where branch_id = v_order.branch_id and kind = 'pos' and active
      order by created_at limit 1));
  -- Un bloqueo por punto de emisión: numeración sin huecos.
  select * into v_point from public.sri_emission_points
   where cash_register_id = v_register and environment = v_cfg.environment and doc_type = '01'
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'La caja de este pedido no tiene punto de emisión (Configuración → Facturación).');
  end if;

  -- Comprador: RUC (04), cédula (05) o consumidor final (07).
  v_bid := nullif(regexp_replace(coalesce(v_order.billing_id, ''), '\D', '', 'g'), '');
  if v_order.billing_type = 'factura' and v_bid ~ '^[0-9]{13}$' then
    v_type := '04';
  elsif v_order.billing_type = 'factura' and v_bid ~ '^[0-9]{10}$' then
    v_type := '05';
  else
    v_type := '07';
    v_bid := '9999999999999';
  end if;
  v_bname := case when v_type = '07' then 'CONSUMIDOR FINAL'
                  else left(btrim(coalesce(v_order.billing_name, v_order.customer_name)), 300) end;
  v_payment := case v_order.payment_method
    when 'efectivo' then '01' when 'transferencia' then '20'
    when 'tarjeta' then v_cfg.card_payment_code end;
  if v_payment is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'El pedido no tiene una forma de pago válida.');
  end if;

  -- Numeración y clave de acceso (una sola vez, en esta transacción).
  v_numeric := lpad(floor(random() * 100000000)::bigint::text, 8, '0');
  v_key48 := to_char(v_today, 'DDMMYYYY') || '01' || v_entity.ruc || v_cfg.environment::text
          || v_estab.code || v_point.code || lpad(v_point.next_sequential::text, 9, '0')
          || v_numeric || '1';
  v_key := v_key48 || public.sri_access_key_check_digit(v_key48)::text;
  update public.sri_emission_points set next_sequential = next_sequential + 1 where id = v_point.id;

  insert into public.electronic_invoices (
    order_id, customer_id, legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id,
    buyer_name, buyer_address, buyer_email, subtotal, tax_total, total, payment_code,
    totals_by_rate, keep_until, created_by)
  values (
    p_order, v_order.customer_id, v_entity.id, v_point.id, v_cfg.environment, v_estab.code,
    v_point.code, v_point.next_sequential, v_key, v_today,
    jsonb_build_object(
      'ruc', v_entity.ruc, 'legal_name', v_entity.legal_name, 'trade_name', v_cfg.trade_name,
      'head_office_address', v_cfg.head_office_address, 'establishment_address', v_estab.address,
      'keeps_books', v_entity.keeps_books, 'regime', v_entity.regime,
      'rimpe_legend', public.sri_rimpe_legend(v_entity.regime),
      'special_taxpayer', v_cfg.special_taxpayer, 'withholding_agent', v_cfg.withholding_agent,
      'provider_ruc', v_cfg.provider_ruc),
    v_type, v_bid, v_bname,
    case when v_type <> '07' then left(v_order.billing_address, 300) end,
    case when v_type <> '07' then left(v_order.billing_email, 254) end,
    0, 0, 0, v_payment, '[]'::jsonb,
    case when v_cfg.environment = 2 then v_today + interval '7 years' end, auth.uid())
  returning id into v_id;

  -- Líneas (docs/22 §3.9): las de order_tax_lines; los totales son la suma
  -- exacta de las líneas.
  for v_l in select * from public.order_tax_lines(p_order, v_today) loop
    if v_l.rate is null then
      raise exception 'No hay una tarifa de IVA vigente el %: revísala en Configuración → Facturación.',
        to_char(v_today, 'DD/MM/YYYY') using errcode = 'P0001';
    end if;
    insert into public.electronic_invoice_lines (invoice_id, line_no, main_code, description, quantity,
      unit_price, subtotal, rate_code, rate, tax_base, tax_value)
    values (v_id, v_l.line_no, v_l.main_code, v_l.description, v_l.quantity, v_l.unit_price, v_l.base,
            v_l.rate_code, v_l.rate, v_l.base, v_l.tax);
    v_line := v_l.line_no;
    v_subtotal := v_subtotal + v_l.base;
    v_taxsum := v_taxsum + v_l.tax;
    v_rates := jsonb_set(v_rates, array[v_l.rate_code], jsonb_build_object(
      'code', v_l.rate_code, 'rate', v_l.rate,
      'base', coalesce((v_rates->v_l.rate_code->>'base')::numeric, 0) + v_l.base,
      'value', coalesce((v_rates->v_l.rate_code->>'value')::numeric, 0) + v_l.tax));
  end loop;
  if v_line = 0 then
    raise exception 'El pedido no tiene platos que facturar.' using errcode = 'P0001';
  end if;
  v_tip := round(v_subtotal * v_cfg.service_charge_pct / 100, 2);

  -- Consumidor final: tope del importe total (docs/22 §2.4).
  if v_type = '07' and v_subtotal + v_taxsum + v_tip > v_cfg.final_consumer_cap then
    raise exception 'A consumidor final se factura hasta % dólares: pide los datos del comprador.',
      v_cfg.final_consumer_cap using errcode = 'P0001';
  end if;

  update public.electronic_invoices
     set subtotal = v_subtotal, tax_total = v_taxsum, tip = v_tip,
         total = v_subtotal + v_taxsum + v_tip,
         totals_by_rate = (select coalesce(jsonb_agg(value order by key), '[]'::jsonb) from jsonb_each(v_rates))
   where id = v_id;
  perform public.log_audit('sri.invoice_prepared', 'electronic_invoice', v_id::text,
    jsonb_build_object('number', v_estab.code || '-' || v_point.code || '-' || lpad(v_point.next_sequential::text, 9, '0'),
                       'environment', v_cfg.environment));
  return jsonb_build_object('ok', true, 'invoice_id', v_id, 'access_key', v_key,
    'number', v_estab.code || '-' || v_point.code || '-' || lpad(v_point.next_sequential::text, 9, '0'),
    'total', v_subtotal + v_taxsum + v_tip);
exception when sqlstate 'P0001' then
  return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', sqlerrm);
end $$;
revoke all on function public.prepare_invoice(uuid) from public, anon;
grant execute on function public.prepare_invoice(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 11) orders_auto_invoice · versión H26 + 3.1: toda venta cobrada, envío
--     inmediato y «venta cobrada sin comprobante» si no se puede
-- ---------------------------------------------------------------------
-- Es un constraint trigger diferido (trg_orders_auto_invoice, de H26; desde
-- 3.1 mira también el estado): corre al final de la transacción del cobro,
-- cuando el pedido ya tiene sus platos. Un fallo nunca impide el cobro.
create or replace function public.orders_auto_invoice()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  -- La marca de la semilla de demostración (DEMO_CLIENT_REF_PREFIX de
  -- lib/demo/plan.ts; la misma de demo_set_delivery_locations).
  c_demo_min    constant uuid := 'de300000-d3a0-4000-8000-000000000000';
  c_demo_max    constant uuid := 'de300000-d3a0-4000-8000-ffffffffffff';
  c_error_max   constant int := 40;
  c_message_max constant int := 300;
  v_order       public.orders%rowtype;
  v_result      jsonb;
  v_reactivated boolean;
begin
  -- Reactivar un pedido cobrado (cancelada → nueva o preparando, con el pago
  -- en pagada) también lo factura: mientras estuvo cancelado no se facturó, o
  -- su venta sin comprobante quedó «cancelada» (revisión de 3.1).
  v_reactivated := tg_op = 'UPDATE' and old.status = 'cancelada' and new.status <> 'cancelada';
  if new.payment_status <> 'pagada'
     or (tg_op = 'UPDATE' and old.payment_status = 'pagada' and not v_reactivated)
     or not public.is_module_enabled('module_facturacion') then
    return null;
  end if;
  -- La semilla de demostración no se factura. Su marca (client_ref) la
  -- manda el navegador y create_order la acepta de cualquiera (la semilla
  -- crea los pedidos web como invitado), así que sola no basta: también
  -- tiene que registrar el cobro el dueño, y hacerlo como la semilla, al
  -- crear el pedido ya cobrado o en el mismo cambio que le fija su fecha
  -- real (created_at, que solo el dueño cambia; finalPatch de
  -- lib/demo/order-payload.ts). «Cobrar» en el panel nunca cambia la fecha:
  -- un pedido con la marca puesta a mano se factura (revisión de 3.1).
  if new.client_ref between c_demo_min and c_demo_max
     and public.is_admin()
     and (tg_op = 'INSERT' or new.created_at is distinct from old.created_at) then
    return null;
  end if;
  -- El pedido como quedó al final de la transacción (pudo cancelarse,
  -- revertirse o borrarse después del cobro).
  select * into v_order from public.orders where id = new.id;
  if not found or v_order.payment_status <> 'pagada' or v_order.status = 'cancelada'
     or exists (select 1 from public.electronic_invoices where order_id = new.id and doc_type = '01') then
    return null;
  end if;

  begin
    perform set_config('ojo.invoice_auto', '1', true);
    v_result := public.prepare_invoice(new.id);
    perform set_config('ojo.invoice_auto', '', true);
  exception when others then
    perform set_config('ojo.invoice_auto', '', true);
    raise warning 'factura automática del pedido % falló: % / %', new.id, sqlstate, sqlerrm;
    v_result := jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'La base no pudo preparar la factura: el detalle quedó en su registro.');
  end;

  if coalesce((v_result->>'ok')::boolean, false) then
    -- Envío inmediato (3.1), con esta factura primero. Si pg_net o Vault
    -- fallan, el reloj de respaldo la manda en menos de un minuto: el cobro
    -- sigue.
    begin
      perform public.sri_dispatch_now(public.try_uuid(v_result->>'invoice_id'));
    exception when others then
      raise warning 'envío inmediato de la factura del pedido % falló: % / %', new.id, sqlstate, sqlerrm;
    end;
  elsif coalesce(v_result->>'error', '') <> 'duplicate' then
    -- «Venta cobrada sin comprobante», con el mensaje real de la base. No se
    -- reintenta sola (la fecha de emisión sería otra): se emite a mano.
    begin
      insert into public.uninvoiced_sales as u (order_id, tenant_id, branch_id, error, message)
      values (new.id,
              coalesce((select b.tenant_id from public.branches b where b.id = v_order.branch_id),
                       public.current_tenant_id()),
              v_order.branch_id,
              left(coalesce(nullif(v_result->>'error', ''), 'internal_error'), c_error_max),
              left(coalesce(nullif(btrim(v_result->>'message'), ''), 'No se pudo preparar la factura.'),
                   c_message_max))
      on conflict (order_id) do update
        set error = excluded.error, message = excluded.message, branch_id = excluded.branch_id,
            attempts = u.attempts + 1, last_attempt_at = now(),
            resolved_at = null, resolution = null, resolved_by = null, note = null;
    exception when others then
      raise warning 'venta sin comprobante del pedido %: % / %', new.id, sqlstate, sqlerrm;
    end;
  end if;
  return null;
end $$;
revoke all on function public.orders_auto_invoice() from public, anon, authenticated;

-- El disparador de H26 miraba solo el cobro; desde 3.1 también el estado
-- (reactivar). Solo se encola con el pago en pagada: el WHEN de un
-- constraint trigger se evalúa en el acto, así un cambio de cocina de un
-- pedido sin cobrar no deja nada para el final de la transacción.
drop trigger if exists trg_orders_auto_invoice on public.orders;
create constraint trigger trg_orders_auto_invoice
  after insert or update of payment_status, status on public.orders
  deferrable initially deferred
  for each row when (new.payment_status = 'pagada')
  execute function public.orders_auto_invoice();

-- ---------------------------------------------------------------------
-- 12) La venta sin comprobante se resuelve sola
-- ---------------------------------------------------------------------
-- Al nacer la factura del pedido (prepare_invoice, también la manual) queda
-- «facturada»; si el pedido se cancela o su cobro se revierte (pendiente o
-- reembolsada), «cancelada». Si después se vuelve a cobrar y falla otra vez,
-- orders_auto_invoice la reabre.
create or replace function public.uninvoiced_sales_resolve()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if tg_table_name = 'electronic_invoices' then
    update public.uninvoiced_sales
       set resolved_at = now(), resolution = 'facturada', resolved_by = auth.uid()
     where order_id = new.order_id and resolved_at is null;
  elsif new.status = 'cancelada' or new.payment_status <> 'pagada' then
    update public.uninvoiced_sales
       set resolved_at = now(), resolution = 'cancelada', resolved_by = auth.uid()
     where order_id = new.id and resolved_at is null;
  end if;
  return null;
end $$;
revoke all on function public.uninvoiced_sales_resolve() from public, anon, authenticated;

drop trigger if exists trg_electronic_invoices_uninvoiced on public.electronic_invoices;
create trigger trg_electronic_invoices_uninvoiced
  after insert on public.electronic_invoices
  for each row when (new.doc_type = '01' and new.order_id is not null)
  execute function public.uninvoiced_sales_resolve();

drop trigger if exists trg_orders_uninvoiced on public.orders;
create trigger trg_orders_uninvoiced
  after update of status, payment_status on public.orders
  for each row when (new.status = 'cancelada' or new.payment_status <> 'pagada')
  execute function public.uninvoiced_sales_resolve();

-- ---------------------------------------------------------------------
-- 13) «Ver facturas» (invoices.view) lee lo de facturación, en todo el
--     negocio. Las policies del dueño y del cliente siguen como estaban.
-- ---------------------------------------------------------------------
drop policy if exists electronic_invoices_viewer_select on public.electronic_invoices;
create policy electronic_invoices_viewer_select on public.electronic_invoices
  for select to authenticated
  using (tenant_id = (select public.current_tenant_id())
         and (select public.has_tenant_permission('invoices.view')));

drop policy if exists electronic_invoice_lines_viewer_select on public.electronic_invoice_lines;
create policy electronic_invoice_lines_viewer_select on public.electronic_invoice_lines
  for select to authenticated
  using ((select public.has_tenant_permission('invoices.view'))
         and exists (select 1 from public.electronic_invoices i
                      where i.id = invoice_id and i.tenant_id = (select public.current_tenant_id())));

drop policy if exists electronic_invoice_attempts_viewer_select on public.electronic_invoice_attempts;
create policy electronic_invoice_attempts_viewer_select on public.electronic_invoice_attempts
  for select to authenticated
  using ((select public.has_tenant_permission('invoices.view'))
         and exists (select 1 from public.electronic_invoices i
                      where i.id = invoice_id and i.tenant_id = (select public.current_tenant_id())));

drop policy if exists credit_note_requests_viewer_select on public.credit_note_requests;
create policy credit_note_requests_viewer_select on public.credit_note_requests
  for select to authenticated
  using (tenant_id = (select public.current_tenant_id())
         and (select public.has_tenant_permission('invoices.view')));

-- El XML autorizado y el RIDE de las facturas del negocio (enlaces firmados).
drop policy if exists "invoices_select_viewer" on storage.objects;
create policy "invoices_select_viewer" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'invoices'
    and (select public.has_tenant_permission('invoices.view'))
    and exists (select 1 from public.electronic_invoices i
                 where i.tenant_id = (select public.current_tenant_id())
                   and storage.objects.name in (i.xml_path, i.ride_path))
  );

-- ---------------------------------------------------------------------
-- 14) save_role · versión G03 + G07 + 3.1: un rol no junta «enviar
--     facturas» con cobrar ni con la caja
-- ---------------------------------------------------------------------
create or replace function public.save_role(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id   uuid := public.try_uuid(p->>'id');
  v_name text := btrim(coalesce(p->>'name', ''));
  v_keys text[];
  v_sys  text;
begin
  -- Cambiar un rol cambia lo que pueden todos los que ya lo tienen: hace
  -- falta administrar el personal de todo el negocio (D31).
  if not public.has_tenant_permission('staff.manage') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Los roles los cambia quien administra el personal de todo el negocio.');
  end if;
  if jsonb_typeof(p->'permissions') is distinct from 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige los permisos del rol.');
  end if;
  select coalesce(array_agg(distinct x), '{}') into v_keys
    from jsonb_array_elements_text(p->'permissions') as x;
  if char_length(v_name) not between 1 and 60
     or exists (select 1 from unnest(v_keys) k where k not in (select key from public.permissions)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El rol necesita un nombre (hasta 60 caracteres) y permisos que existan.');
  end if;
  -- Separación de funciones (3.1): quien cobra o abre la caja no envía al
  -- SRI. invoice_send_allowed() lo vuelve a mirar en cada envío, así que
  -- dos roles separados (o un permiso temporal) tampoco lo abren.
  if 'invoices.send' = any (v_keys)
     and ('payments.confirm' = any (v_keys) or 'cash.operate' = any (v_keys)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Un rol no junta «Enviar facturas» con cobrar o con la caja: quien cobra no envía al SRI (separación de funciones).');
  end if;
  if not public.holds_all_permissions(v_keys) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No puedes dar permisos que tú no tienes.');
  end if;
  if exists (select 1 from public.roles where tenant_id = public.current_tenant_id()
               and lower(btrim(name)) = lower(v_name) and id is distinct from v_id) then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Ya hay un rol con ese nombre.');
  end if;
  if v_id is null then
    insert into public.roles (name) values (v_name) returning id into v_id;
  else
    select system_key into v_sys from public.roles where id = v_id and tenant_id = public.current_tenant_id();
    if not found then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese rol no existe.');
    end if;
    if v_sys is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Los roles del sistema no se editan: crea uno propio.');
    end if;
    update public.roles set name = v_name where id = v_id;
    delete from public.role_permissions where role_id = v_id;
  end if;
  insert into public.role_permissions (role_id, permission_key)
  select v_id, k from unnest(v_keys) as k;
  perform public.log_audit('staff.role_saved', 'role', v_id::text,
    jsonb_build_object('permissions', cardinality(v_keys)));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_role(jsonb) from public, anon;
grant execute on function public.save_role(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 15) automation_catalog · versión 2.5 + 3.1: sri-dispatch, de respaldo
--     cada minuto (el resto igual)
-- ---------------------------------------------------------------------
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
    ('retention-monthly', 'Conservación de datos personales',
     'Retira los datos de contacto y de facturación que cumplieron su plazo (Configuración → Datos) y cancela los pedidos abandonados. La exige la LOPDP.',
     'legal', false, 'monthly', 20),
    ('delivery-coords-daily', 'Ubicaciones de entrega vencidas',
     'Borra las coordenadas de los domicilios que pasaron el plazo de contacto.',
     'legal', false, 'daily', 30),
    ('loyalty-unlink-daily', 'Plazo de clientes frecuentes',
     'Desvincula del programa de clientes frecuentes los pedidos de más de 24 meses.',
     'legal', false, 'daily', 40),
    ('delivery-drivers-daily', 'Motorizados dados de baja',
     'Borra los datos de los motorizados desactivados que cumplieron su plazo.',
     'legal', false, 'daily', 50),
    ('receipt-cleanup-daily', 'Archivos vencidos',
     'Borra del almacenamiento los comprobantes, los documentos del personal y las facturas que cumplieron su plazo de conservación.',
     'legal', false, 'daily', 60),
    ('audit-log-monthly', 'Plazo de la bitácora',
     'Borra las filas de la bitácora de más de 5 años.',
     'legal', false, 'monthly', 70),
    ('legal-watch-purge-monthly', 'Copias del vigilante normativo',
     'Borra las copias de fuentes oficiales de más de 400 días que no respaldan ninguna detección.',
     'legal', false, 'monthly', 80),
    ('accounting-daily', 'Asientos contables automáticos',
     'Pasa al libro diario lo del día anterior: ventas, caja, compras, gastos y nómina. Sin la contabilidad encendida no hace nada.',
     'negocio', true, 'daily', 110),
    ('compliance-daily', 'Calendario de obligaciones',
     'Pone al día las fechas de declaraciones y pagos (SRI e IESS) y manda los recordatorios por correo.',
     'negocio', true, 'daily', 120),
    ('legal-watch-checks-daily', 'Valores legales por vencer',
     'Revisa qué valores legales de la nómina se acaban pronto o no llegaron, y deja el aviso.',
     'negocio', true, 'daily', 130),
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
  '2.5: las tareas de pg_cron que ve el dueño en Configuración → Automatizaciones: qué hacen, tipo, si se pausan (las legales no) y qué forma de horario admiten. 3.1: sri-dispatch queda de respaldo cada minuto.';

-- ---------------------------------------------------------------------
-- 16) El reloj de respaldo: sri-dispatch cada minuto
-- ---------------------------------------------------------------------
-- */1 y no «* * * * *»: el panel lee los horarios fijos con la forma */N
-- (EVERY_N_MINUTES de lib/automations-pure.ts). cron.alter_job cambia solo el
-- horario y conserva si la tarea está activa (docs/08: una migración no pisa
-- lo que eligió el dueño); si la tarea no existe, se crea.
do $$
declare v_job bigint;
begin
  select jobid into v_job from cron.job where jobname = 'sri-dispatch' and username = current_user;
  if v_job is null then
    perform cron.schedule('sri-dispatch', '*/1 * * * *', $c$select public.jobs_dispatch('sri-invoices')$c$);
  else
    perform cron.alter_job(job_id := v_job, schedule := '*/1 * * * *');
  end if;
end $$;
