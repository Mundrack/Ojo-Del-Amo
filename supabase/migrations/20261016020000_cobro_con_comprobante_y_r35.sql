-- =====================================================================
-- 3.3 + 3.4 · Cobrar con comprobante; revertir un cobro con motivo,
-- permiso y contraseña (R35). Filas 3.3 y 3.4 del plan de la fase 2 del
-- dueño, bloque 3, pieza P2 (docs/03 «Cobrar y revertir», docs/02, D45).
--
-- Lo que decidió el dueño (15-oct, tarde): todos, también el dueño, dejan
-- rastro al revertir un cobro: quién fue, con su contraseña confirmada hace
-- menos de 5 minutos y un motivo de la lista. Sin aviso al cliente. Autoriza
-- solo el dueño hasta que él dé el permiso a alguien en Gerencia → Roles. La
-- reserva se factura al cobrarla, y el cuadro de cobro advierte que a
-- consumidor final no se anula.
--
-- Hasta aquí «Cobrar» y «Revertir pago» eran un PATCH directo de
-- orders.payment_status: se revertía sin motivo aunque el pedido tuviera
-- factura, se cobraba sin elegir el comprobante, y a consumidor final por
-- encima del tope (50 USD) la factura fallaba (desde 3.1 queda como «venta
-- cobrada sin comprobante»). Desde aquí el dinero tiene un solo camino:
--
--   1) Permiso nuevo payments.refund («Revertir cobros y devolver dinero»,
--      área orders). Ningún rol del sistema lo recibe.
--   2) order_action_reasons: el catálogo de motivos de todas las acciones
--      del bloque (cancel, revert, void, remake, courtesy, removal; P4 a P6
--      usan las suyas). order_events suma reason_code.
--   3) Internas: recent_password_auth (la contraseña de quien autoriza, de
--      hace menos de 5 minutos, en una sesión viva) y su respuesta única
--      password_reauth_required; order_reason_ok; sri_final_consumer_cap,
--      sri_buyer_required y billing_required_response (el tope de
--      consumidor final, leído de la configuración vigente); order_mark_paid
--      (la marca de cobrado que comparten confirm_payment y, en 3b, PayPhone).
--   4) confirm_payment(p): cobra con el comprobante elegido (consumidor final
--      o con datos); por encima del tope exige cédula o RUC.
--   5) revert_payment(p): motivo de la lista, payments.refund (el dueño
--      pasa), contraseña reciente y bloqueado si el pedido ya tiene factura.
--   6) El guardián orders_action_guard: por la API nadie (tampoco el dueño)
--      cambia el cobro por PATCH, ni la forma de pago de un pedido
--      facturado. La semilla de demostración del dueño queda exenta. El
--      avance de cocina y la cancelación por PATCH siguen igual (cancelar
--      con motivo es la pieza P4).
--   7) log_order_event v4 guarda el motivo y su nota en el evento.
--   8) get_payment_options v2 suma invoicing_on y final_consumer_cap.
--   9) create_order: el público (y el panel cuando el pedido llega cobrado)
--      no pasa a consumidor final por encima del tope (billing_required).
--  10) Nadie inserta pedidos por la API, tampoco el dueño: solo create_order.
--
-- Revisión adversaria de P2 (20-oct, antes de publicar):
--   · client_ref no cambia por la API (el guardián lo rechaza antes de la
--     exención de la semilla) y la exención exige además que el pedido no
--     tenga factura (P2-01);
--   · sin la policy de INSERT del dueño en orders y order_items, y sin el
--     privilegio para anon y authenticated (P2-02);
--   · el tope se compara con el importe de la factura (sri_invoice_amount y
--     sri_order_invoice_amount: base, IVA por línea y recargo de servicio,
--     la cuenta de prepare_invoice), no con orders.total (P2-06), y el
--     cuadro «Cobrar» de la tarjeta lo pide para SU pedido y SU sucursal
--     (get_charge_rule, P2-07);
--   · is_valid_billing_id rechaza las identificaciones de consumidor final,
--     13 y 10 nueves (P2-05);
--   · create_order 3b exime solo la semilla del dueño, no la marca del
--     público (P2-10);
--   · recent_password_auth dice que depende de BYPASSRLS (P2-12).
--   En la migración de 3.1 (20261016010000), prepare_invoice bloquea el
--   pedido antes de mirarlo (P2-08).
--
-- Idempotente y no destructiva: tabla nueva con if not exists, on conflict
-- en las semillas, columnas con if not exists, create or replace (cada
-- función copia su cuerpo vigente más reciente), drop trigger/constraint/
-- policy if exists + create y un drop function if exists donde cambió el
-- nombre de un parámetro (sri_buyer_required).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) El permiso «Revertir cobros y devolver dinero»
-- ---------------------------------------------------------------------
insert into public.permissions (key, area, sort_order) values ('payments.refund', 'orders', 31)
on conflict (key) do update set area = excluded.area, sort_order = excluded.sort_order;

-- ---------------------------------------------------------------------
-- 2) El catálogo de motivos y el motivo de cada evento
-- ---------------------------------------------------------------------
-- Global (como permissions): lo siembran las migraciones y nadie lo escribe
-- por la API. La clave es (acción, código): «other» y «duplicate» se repiten
-- entre acciones. El texto de cada código está en messages
-- (admin.orders.reasons.<código>); tests/unit/motivos.test.ts compara las dos
-- listas. needs_note: el motivo pide una nota de 3 a 300 caracteres.
create table if not exists public.order_action_reasons (
  action     text not null check (action in ('cancel', 'revert', 'void', 'remake', 'courtesy', 'removal')),
  code       text not null check (code ~ '^[a-z_]{1,40}$'),
  sort_order smallint not null default 0,
  needs_note boolean not null default false,
  primary key (action, code)
);
comment on table public.order_action_reasons is
  '3.3/3.4 (bloque 3): los motivos de la lista para revertir un cobro y, desde P4 a P6, cancelar, anular, rehacer un plato, dar una cortesía y quitar un plato. Global y fijo: lo cambia una migración.';
alter table public.order_action_reasons enable row level security;
revoke all on public.order_action_reasons from anon;
revoke insert, update, delete, truncate on public.order_action_reasons from authenticated;
drop policy if exists order_action_reasons_read on public.order_action_reasons;
create policy order_action_reasons_read on public.order_action_reasons
  for select to authenticated using (true);

insert into public.order_action_reasons (action, code, sort_order, needs_note) values
  ('cancel', 'customer_request', 1, false),
  ('cancel', 'duplicate', 2, false),
  ('cancel', 'out_of_stock', 3, false),
  ('cancel', 'payment_not_received', 4, false),
  ('cancel', 'no_show', 5, false),
  ('cancel', 'entry_error', 6, false),
  ('cancel', 'other', 99, true),
  ('revert', 'marked_by_mistake', 1, false),
  ('revert', 'transfer_not_received', 2, false),
  ('revert', 'duplicate_charge', 3, false),
  ('revert', 'wrong_method', 4, false),
  ('revert', 'other', 99, true),
  ('void', 'restaurant_error', 1, false),
  ('void', 'customer_left', 2, false),
  ('void', 'unpaid_left', 3, false),
  ('void', 'duplicate', 4, false),
  ('void', 'other', 99, true),
  ('remake', 'wrong_dish', 1, false),
  ('remake', 'defective', 2, false),
  ('remake', 'quality', 3, false),
  ('remake', 'other', 99, true),
  ('courtesy', 'service_recovery', 1, false),
  ('courtesy', 'regular_customer', 2, false),
  ('courtesy', 'promotion', 3, false),
  ('courtesy', 'guest', 4, false),
  ('courtesy', 'other', 99, true),
  ('removal', 'rejected_replacement', 1, false),
  ('removal', 'defective_not_replaceable', 2, false),
  ('removal', 'out_of_stock_after_payment', 3, false),
  ('removal', 'other', 99, true)
on conflict (action, code) do update
  set sort_order = excluded.sort_order, needs_note = excluded.needs_note;

-- El motivo del evento (lo pone log_order_event v4 desde las RPC). Sin clave
-- foránea, como el resto de order_events: la pista sobrevive a todo.
alter table public.order_events add column if not exists reason_code text;
alter table public.order_events drop constraint if exists order_events_reason_code_fmt;
alter table public.order_events add constraint order_events_reason_code_fmt
  check (reason_code is null or reason_code ~ '^[a-z_]{1,40}$');
comment on column public.order_events.reason_code is
  '3.4 (bloque 3): el motivo de la lista (order_action_reasons) con que se revirtió un cobro y, desde P4, se canceló o anuló; la nota va en note. Lo escriben solo las RPC.';

-- ---------------------------------------------------------------------
-- 3) Internas
-- ---------------------------------------------------------------------
-- La contraseña de quien autoriza, de hace menos de p_max_age_seconds (300
-- por defecto), en una sesión que sigue viva (D-d del bloque 3). Valida la
-- forma de los claims como recent_strong_auth (2.5) antes de castear: en
-- `amr` hay una entrada {method: 'password', timestamp numérico} de hace
-- menos de la ventana (60 s de margen hacia el futuro por los relojes), y
-- `session_id` es un uuid de auth.sessions de la misma persona que no venció
-- ni se cerró (signOut borra la fila: un JWT de una sesión cerrada ya no
-- sirve aunque no haya vencido). NO pide el código TOTP ni una app de 24
-- horas (eso queda para los valores legales del dueño, S15): si la cuenta
-- exige aal2 (admin_mfa_required o staff_mfa_required), is_admin() y
-- staff_permission_ok() ya la exigen, y el cuadro del panel pide el código.
-- SECURITY DEFINER porque lee auth.sessions (los roles de la API no la ven),
-- con search_path vacío y nombres calificados. Nadie de la API la ejecuta.
-- Lo que necesita de la base, como recent_strong_auth (2.5): lee
-- auth.sessions con los permisos de su dueño, postgres (quien aplica la
-- migración). Esa tabla es de supabase_auth_admin y tiene RLS encendida sin
-- policies para postgres, así que postgres necesita SELECT y BYPASSRLS. Sin
-- BYPASSRLS no ve ninguna sesión y responde siempre falso, sin error: nadie
-- revierte, y el panel solo repite «Confirma con la contraseña…». Lo
-- comprueban verificar-reautenticacion-pedidos.sql §1 y, en producción,
-- docs/10 («Antes de publicar» de 3.3 y 3.4).
create or replace function public.recent_password_auth(p_max_age_seconds int default 300)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  c_clock_skew_seconds constant int := 60;
  c_max_window_seconds constant int := 3600;
  v_claims  jsonb;
  v_entry   jsonb;
  v_age     numeric;
  v_uid     uuid;
  v_session uuid;
  v_fresh   boolean := false;
begin
  if p_max_age_seconds is null or p_max_age_seconds not between 1 and c_max_window_seconds then
    return false;
  end if;
  begin
    v_claims := auth.jwt();
  exception when others then
    return false;
  end;
  if v_claims is null or jsonb_typeof(v_claims) <> 'object'
     or jsonb_typeof(v_claims->'amr') is distinct from 'array'
     or jsonb_typeof(v_claims->'sub') is distinct from 'string'
     or jsonb_typeof(v_claims->'session_id') is distinct from 'string' then
    return false;
  end if;
  v_uid := public.try_uuid(v_claims->>'sub');
  v_session := public.try_uuid(v_claims->>'session_id');
  if v_uid is null or v_session is null then
    return false;
  end if;
  for v_entry in select a.value from jsonb_array_elements(v_claims->'amr') a loop
    continue when jsonb_typeof(v_entry) <> 'object'
               or jsonb_typeof(v_entry->'method') is distinct from 'string'
               or jsonb_typeof(v_entry->'timestamp') is distinct from 'number';
    v_age := extract(epoch from now()) - (v_entry->>'timestamp')::numeric;
    if v_entry->>'method' = 'password' and v_age <= p_max_age_seconds
       and v_age >= -c_clock_skew_seconds then
      v_fresh := true;
    end if;
  end loop;
  if not v_fresh then
    return false;
  end if;
  return exists (
    select 1 from auth.sessions s
     where s.id = v_session
       and s.user_id = v_uid
       and (s.not_after is null or s.not_after > now()));
end $$;
revoke all on function public.recent_password_auth(int) from public, anon, authenticated;
comment on function public.recent_password_auth(int) is
  '3.4 (bloque 3, D-d): en amr hay una contraseña de hace menos de N segundos (300 por defecto) y la sesión del JWT existe en auth.sessions, es de la misma persona y no venció. La exigen revert_payment y, desde P4, cancelar cobrado, anular, rehacer, dar cortesía y quitar con devolución. Necesita que su dueño (postgres) tenga SELECT y BYPASSRLS sobre auth.sessions: sin BYPASSRLS responde siempre falso, sin error.';

-- La respuesta única cuando falta la contraseña de quien autoriza.
create or replace function public.password_reauth_required()
returns jsonb
language sql
immutable
set search_path = public
as $$
  select jsonb_build_object('ok', false, 'error', 'password_required',
    'message', 'Confirma con la contraseña de quien autoriza (vale 5 minutos).');
$$;
revoke all on function public.password_reauth_required() from public, anon, authenticated;

-- ¿El motivo es de la lista de esa acción? «Otro motivo» (needs_note) pide
-- una nota de 3 a 300 caracteres; cualquier nota pasa de 300, no.
create or replace function public.order_reason_ok(p_action text, p_code text, p_note text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  c_note_min constant int := 3;
  c_note_max constant int := 300;
  v_needs    boolean;
  v_note     int := char_length(btrim(coalesce(p_note, '')));
begin
  if p_action is null or p_code is null then
    return false;
  end if;
  select needs_note into v_needs from public.order_action_reasons
   where action = p_action and code = p_code;
  if not found or v_note > c_note_max then
    return false;
  end if;
  return not v_needs or v_note >= c_note_min;
end $$;
revoke all on function public.order_reason_ok(text, text, text) from public, anon, authenticated;

-- ¿La client_ref lleva la marca de la semilla de demostración? Es el prefijo
-- de lib/demo/plan.ts (DEMO_CLIENT_REF_PREFIX; el mismo de
-- demo_set_delivery_locations y de orders_auto_invoice). Pura: solo compara
-- un uuid. La marca SOLA no exime de nada: la manda el navegador, y
-- create_order la acepta de cualquiera (la semilla crea los pedidos web como
-- invitado). Quien la usa exige además, como orders_auto_invoice (revisión
-- de 3.1), que el dueño registre el cobro como la semilla: al crear el pedido
-- ya cobrado o en el mismo cambio que le fija su fecha real. Desde la
-- revisión de P2 la marca solo se pone al crear (el guardián rechaza todo
-- cambio de client_ref), create_order 3b exime solo la del dueño y el
-- guardián, solo un pedido sin factura. La consulta el guardián del PATCH
-- (SECURITY INVOKER, corre como authenticated): por eso authenticated la
-- ejecuta.
create or replace function public.is_demo_order(p_client_ref uuid)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select coalesce(p_client_ref between 'de300000-d3a0-4000-8000-000000000000'::uuid
                                   and 'de300000-d3a0-4000-8000-ffffffffffff'::uuid, false);
$$;
revoke all on function public.is_demo_order(uuid) from public, anon;
grant execute on function public.is_demo_order(uuid) to authenticated;

-- ¿El pedido ya tiene su factura? Sí o no, por un uuid, sin datos del
-- comprador. La consulta el guardián del PATCH, que corre como authenticated
-- y no ve electronic_invoices (RLS): por eso es SECURITY DEFINER y
-- authenticated la ejecuta.
create or replace function public.order_has_invoice(p_order uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.electronic_invoices
                  where order_id = p_order and doc_type = '01');
$$;
revoke all on function public.order_has_invoice(uuid) from public, anon;
grant execute on function public.order_has_invoice(uuid) to authenticated;

-- El tope de consumidor final de la sucursal (el de su entidad legal en
-- Configuración → Facturación). Sin emisor configurado, el valor por
-- defecto de la columna.
create or replace function public.sri_final_consumer_cap(p_branch uuid)
returns numeric
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  -- El default de sri_issuer_settings.final_consumer_cap (H25, docs/22 §2.4):
  -- solo vale mientras el dueño no guarde el emisor.
  c_default_cap constant numeric := 50;
  v_cap         numeric;
begin
  select s.final_consumer_cap into v_cap
    from public.branches b
    join public.sri_issuer_settings s on s.legal_entity_id = b.legal_entity_id
   where b.id = coalesce(p_branch, public.default_branch_id());
  return coalesce(v_cap, c_default_cap);
end $$;
revoke all on function public.sri_final_consumer_cap(uuid) from public, anon, authenticated;

-- El importe de la factura de una venta (docs/22 §3.9), con la misma cuenta
-- que prepare_invoice: por línea, la base sin IVA como order_tax_lines (el
-- precio unitario redondeado a 6 decimales y la base a 2) y su IVA a 2
-- decimales; el envío, como servicio con IVA general; y el recargo de
-- servicio de la entidad legal de la sucursal sobre la suma de las bases.
-- Es lo que se compara con el tope de consumidor final (revisión de P2,
-- P2-06): antes se comparaba orders.total, que no lleva el recargo de
-- servicio y difiere en los centavos del IVA por línea, así que una venta de
-- 48 USD con el 10 % de servicio pasaba a consumidor final y su factura (52)
-- fallaba después. p_lines = [{menu_item_id, quantity, subtotal}]: las
-- líneas que create_order ya calculó o las de order_items; p_fee, la tarifa
-- de envío. verificar-reautenticacion-pedidos.sql §5 compara su resultado
-- con el total de la factura que emite prepare_invoice.
create or replace function public.sri_invoice_amount(p_branch uuid, p_lines jsonb, p_fee numeric)
returns numeric
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  c_unit_scale  constant int := 6;
  c_money_scale constant int := 2;
  v_today       date := (now() at time zone 'America/Guayaquil')::date;
  v_entity      public.legal_entities%rowtype;
  v_cfg         public.sri_issuer_settings%rowtype;
  v_tourism     boolean;
  v_line        record;
  v_rate        numeric;
  v_base        numeric;
  v_bases       numeric := 0;
  v_taxes       numeric := 0;
begin
  select le.* into v_entity from public.branches b join public.legal_entities le on le.id = b.legal_entity_id
   where b.id = coalesce(p_branch, public.default_branch_id());
  select * into v_cfg from public.sri_issuer_settings where legal_entity_id = v_entity.id;
  v_tourism := coalesce(v_cfg.tourism_registry and (v_cfg.luaf_until is null or v_cfg.luaf_until >= v_today), false);
  for v_line in
    select greatest(coalesce(public.try_numeric(l->>'quantity'), 1), 1) as qty,
           coalesce(public.try_numeric(l->>'subtotal'), 0) as subtotal,
           coalesce(mi.tax_category, 'general') as category
      from jsonb_array_elements(case when jsonb_typeof(p_lines) = 'array' then p_lines else '[]'::jsonb end) l
      left join public.menu_items mi on mi.id = public.try_uuid(l->>'menu_item_id')
  loop
    -- Sin tarifa vigente, prepare_invoice no emite; aquí cuenta como 0 %.
    select t.rate into v_rate
      from public.sri_tax_rate(v_line.category, v_today, v_entity.regime, v_tourism) t;
    v_rate := coalesce(v_rate, 0);
    v_base := round(v_line.qty * round(v_line.subtotal / v_line.qty / (1 + v_rate / 100), c_unit_scale),
                    c_money_scale);
    v_bases := v_bases + v_base;
    v_taxes := v_taxes + round(v_base * v_rate / 100, c_money_scale);
  end loop;
  if coalesce(p_fee, 0) > 0 then
    select t.rate into v_rate
      from public.sri_tax_rate('general', v_today, v_entity.regime, false) t;
    v_rate := coalesce(v_rate, 0);
    v_base := round(round(p_fee / (1 + v_rate / 100), c_unit_scale), c_money_scale);
    v_bases := v_bases + v_base;
    v_taxes := v_taxes + round(v_base * v_rate / 100, c_money_scale);
  end if;
  return v_bases + v_taxes + round(v_bases * coalesce(v_cfg.service_charge_pct, 0) / 100, c_money_scale);
end $$;
revoke all on function public.sri_invoice_amount(uuid, jsonb, numeric) from public, anon, authenticated;

-- El importe de la factura de un pedido guardado: sus líneas (order_items) y
-- su tarifa de envío, con sri_invoice_amount. Lo usan confirm_payment y el
-- cuadro «Cobrar» (get_charge_rule). Null si el pedido no existe.
create or replace function public.sri_order_invoice_amount(p_order uuid)
returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select public.sri_invoice_amount(o.branch_id,
           (select coalesce(jsonb_agg(jsonb_build_object('menu_item_id', oi.menu_item_id,
                                                         'quantity', oi.quantity,
                                                         'subtotal', oi.subtotal)), '[]'::jsonb)
              from public.order_items oi where oi.order_id = o.id),
           o.delivery_fee)
    from public.orders o where o.id = p_order;
$$;
revoke all on function public.sri_order_invoice_amount(uuid) from public, anon, authenticated;

-- ¿Esta venta necesita los datos del comprador? Con Facturación encendida y
-- el importe de la factura por encima del tope (50,00 exactos todavía van a
-- consumidor final, docs/22 §2.4). p_amount es ese importe
-- (sri_invoice_amount o sri_order_invoice_amount), el mismo que compara
-- prepare_invoice: así la regla de los 50 USD es una sola (revisión de P2,
-- P2-06). El parámetro se llamaba p_total y create or replace no renombra
-- parámetros: por eso el drop de antes.
drop function if exists public.sri_buyer_required(uuid, numeric);
create or replace function public.sri_buyer_required(p_branch uuid, p_amount numeric)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.is_module_enabled('module_facturacion')
     and coalesce(p_amount, 0) > public.sri_final_consumer_cap(p_branch);
$$;
revoke all on function public.sri_buyer_required(uuid, numeric) from public, anon, authenticated;

-- Cédula o RUC de una factura con datos: el cuerpo de 20261009200000 (la
-- cédula con su módulo 10; el RUC solo por formato, D23: ni provincia ni
-- algoritmo) más las identificaciones de consumidor final del SRI, que no
-- son de ningún comprador (revisión de P2, P2-05): con 13 nueves, «escribe
-- la cédula o el RUC» se esquivaba y la factura salía como RUC (04) a
-- consumidor final. Los 10 nueves ya caían por la provincia 99; se nombran
-- igual. La usan create_order, add_billing_to_order, confirm_payment y
-- guard_profile por su nombre.
create or replace function public.is_valid_billing_id(p text)
returns boolean
language plpgsql
immutable
set search_path = public
as $$
begin
  if p is null or p in ('9999999999999', '9999999999') then
    return false;
  end if;
  if p ~ '^[0-9]{10}$' then
    return public.is_valid_cedula(p);
  end if;
  return p ~ '^[0-9]{13}$' and right(p, 3) <> '000';
end $$;
revoke all on function public.is_valid_billing_id(text) from public, anon, authenticated;
comment on function public.is_valid_billing_id(text) is
  'Cédula (10 dígitos, módulo 10) o RUC (13 dígitos, establecimiento distinto de 000). El RUC no se valida por algoritmo: el SRI no lo publica para sociedades ni extranjeros (docs/22 §2.4, D23). Desde la revisión de P2 (3.3) rechaza las identificaciones de consumidor final (9999999999999 y 9999999999).';

-- La respuesta única del tope, con el tope de la sucursal escrito como lo
-- lee la persona (50 o 50,50). El público lee «tu pedido»; el panel, «esta
-- venta».
create or replace function public.billing_required_response(p_branch uuid, p_public boolean)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_cap  numeric := public.sri_final_consumer_cap(p_branch);
  v_text text;
begin
  v_text := case when v_cap = trunc(v_cap) then trunc(v_cap)::text
                 else replace(to_char(v_cap, 'FM999990.00'), '.', ',') end;
  return jsonb_build_object('ok', false, 'error', 'billing_required', 'cap', v_cap,
    'message', case when coalesce(p_public, false)
      then 'Tu pedido pasa de ' || v_text || ' USD: el SRI pide la factura con tu cédula o RUC. Elige «Factura» y escribe tus datos.'
      else 'Esta venta pasa de ' || v_text || ' USD: escribe la cédula o el RUC del cliente.' end);
end $$;
revoke all on function public.billing_required_response(uuid, boolean) from public, anon, authenticated;

-- La marca de cobrado: una sola puerta para confirm_payment y, en 3b, el
-- pago con PayPhone (service_role). Solo un pedido pendiente y no cancelado;
-- la forma de pago, si llega, una de las tres. Los disparadores hacen lo
-- demás: la hora y quién cobró (orders_payment_timestamps, con auth.uid()),
-- el turno de caja, el evento «pago» y, al final de la transacción, la
-- factura y su envío inmediato (orders_auto_invoice, 3.1). La referencia del
-- proveedor de pago, si llega, queda como nota del evento. true si cobró.
create or replace function public.order_mark_paid(p_order uuid, p_method text, p_provider_ref text default null)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  c_ref_max constant int := 120;
  v_rows    int;
begin
  if p_order is null or (p_method is not null and p_method not in ('efectivo', 'tarjeta', 'transferencia')) then
    return false;
  end if;
  if nullif(btrim(coalesce(p_provider_ref, '')), '') is not null then
    perform set_config('ojo.order_reason_note',
      left('Referencia del pago: ' || btrim(p_provider_ref), c_ref_max), true);
  end if;
  update public.orders
     set payment_status = 'pagada',
         payment_method = coalesce(p_method::public.payment_method, payment_method)
   where id = p_order and payment_status = 'pendiente' and status <> 'cancelada';
  get diagnostics v_rows = row_count;
  perform set_config('ojo.order_reason_note', '', true);
  return v_rows = 1;
end $$;
revoke all on function public.order_mark_paid(uuid, text, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 4) confirm_payment · cobrar con el comprobante elegido (3.3)
-- ---------------------------------------------------------------------
-- p = {order_id, from:'pendiente', payment_method?, billing?:{type, id,
-- name, email, address}}. Sin `billing`, vale lo que el pedido ya tiene.
-- Revisa, en orden: forbidden (sin payments.confirm; el dueño pasa),
-- not_found, invalid_state (cancelado, ya cobrado o devuelto),
-- invalid_input (la forma de pago o el comprobante), invalid_billing_id
-- (como add_billing_to_order), billing_required (consumidor final con el
-- importe de la factura por encima del tope: sri_order_invoice_amount, con
-- el recargo de servicio) y cash_session_required (efectivo del personal sin
-- turno, con Caja encendida). Escribe los datos del comprobante solo si el
-- pedido no tiene factura. La factura sale en la misma transacción (el
-- disparador diferido de 3.1 pasa a inmediato aquí) para devolver su número.
create or replace function public.confirm_payment(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  c_name_max    constant int := 120;
  c_email_max   constant int := 254;
  c_address_max constant int := 300;
  v_order       public.orders%rowtype;
  v_id          uuid;
  v_method      text;
  v_billing     jsonb;
  v_type        text;
  v_bid         text;
  v_bname       text;
  v_bemail      text;
  v_baddr       text;
  v_invoiced    boolean;
  v_number      text;
  v_status      text;
  v_pending_msg text;
begin
  if auth.uid() is null or not (public.is_admin() or public.has_permission('payments.confirm')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar cobros.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos del cobro.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('payments.confirm', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar cobros en esta sucursal.');
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Un pedido cancelado no se cobra.');
  end if;
  -- `from` es lo que vio la tarjeta: si otra pantalla ya lo cobró, se avisa.
  if v_order.payment_status <> 'pendiente'
     or coalesce(p->>'from', 'pendiente') <> 'pendiente' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', case when v_order.payment_status = 'reembolsada'
                      then 'Este pedido ya se devolvió: no se vuelve a cobrar.'
                      else 'Este pedido ya está cobrado: cambió en otra pantalla.' end);
  end if;

  -- La forma de pago: la que llega o la del pedido; «pendiente» no cobra.
  v_method := coalesce(nullif(p->>'payment_method', ''), v_order.payment_method::text);
  if v_method is null or v_method not in ('efectivo', 'tarjeta', 'transferencia') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige cómo pagó el cliente: efectivo, tarjeta o transferencia.');
  end if;

  -- El comprobante: el que llega o el que ya tiene el pedido.
  v_billing := p->'billing';
  if v_billing is not null and jsonb_typeof(v_billing) not in ('object', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el comprobante.');
  end if;
  if jsonb_typeof(v_billing) = 'null' then
    v_billing := null;
  end if;
  v_invoiced := exists (select 1 from public.electronic_invoices where order_id = v_id and doc_type = '01');
  if v_billing is null then
    v_type := coalesce(v_order.billing_type::text, 'consumidor_final');
    v_bid := v_order.billing_id;
    v_bname := v_order.billing_name;
    v_bemail := v_order.billing_email;
    v_baddr := v_order.billing_address;
  else
    v_type := coalesce(nullif(v_billing->>'type', ''), 'consumidor_final');
    v_bid := nullif(regexp_replace(coalesce(v_billing->>'id', ''), '\D', '', 'g'), '');
    v_bname := nullif(btrim(coalesce(v_billing->>'name', '')), '');
    v_bemail := nullif(lower(btrim(coalesce(v_billing->>'email', ''))), '');
    v_baddr := nullif(btrim(coalesce(v_billing->>'address', '')), '');
  end if;
  if v_type not in ('consumidor_final', 'factura') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Tipo de comprobante no válido.');
  end if;
  -- Con factura ya emitida, el comprobante no cambia (se corrige con nota de crédito).
  if not v_invoiced then
    if v_type = 'factura' and (v_bid is null or not public.is_valid_billing_id(v_bid) or v_bname is null
       or char_length(v_bname) > c_name_max
       or char_length(coalesce(v_bemail, '')) > c_email_max
       or (v_bemail is not null and v_bemail !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$')
       or char_length(coalesce(v_baddr, '')) > c_address_max) then
      return jsonb_build_object('ok', false, 'error', 'invalid_billing_id',
        'message', 'Revisa la cédula o el RUC, el nombre y el correo de la factura.');
    end if;
    -- Sin excepción para la semilla: un cobro con «Cobrar» siempre se factura
    -- (orders_auto_invoice solo la exime con la fecha real en el mismo cambio).
    -- El tope se mide con el importe de la factura, el mismo que compara
    -- prepare_invoice (revisión de P2): el recargo de servicio cuenta.
    if v_type = 'consumidor_final'
       and public.sri_buyer_required(v_order.branch_id, public.sri_order_invoice_amount(v_id)) then
      return public.billing_required_response(v_order.branch_id, false);
    end if;
  end if;
  -- G05: con turnos de caja, el efectivo del personal entra en su turno abierto.
  if v_method = 'efectivo' and not public.is_admin() and public.is_module_enabled('module_caja')
     and not exists (select 1 from public.cash_sessions
                      where opened_by = auth.uid() and status = 'open' and branch_id = v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'cash_session_required',
      'message', 'Abre tu turno de caja en esta sucursal antes de cobrar en efectivo.');
  end if;

  if not v_invoiced and v_billing is not null then
    update public.orders set
      billing_type = v_type::public.billing_type,
      billing_id = case when v_type = 'factura' then v_bid end,
      billing_name = case when v_type = 'factura' then v_bname end,
      billing_email = case when v_type = 'factura' then v_bemail end,
      billing_address = case when v_type = 'factura' then v_baddr end
    where id = v_id;
  end if;
  if not public.order_mark_paid(v_id, v_method, null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido ya está cobrado: cambió en otra pantalla.');
  end if;

  -- La factura del cobro (3.1) sale ahora y no al final de la transacción:
  -- así se devuelve su número. Mismo disparador, mismas reglas.
  set constraints public.trg_orders_auto_invoice immediate;
  set constraints public.trg_orders_auto_invoice deferred;
  select i.establishment_code || '-' || i.emission_point_code || '-' || lpad(i.sequential::text, 9, '0'), i.status
    into v_number, v_status
    from public.electronic_invoices i where i.order_id = v_id and i.doc_type = '01';
  select u.message into v_pending_msg from public.uninvoiced_sales u
   where u.order_id = v_id and u.resolved_at is null;
  return jsonb_build_object('ok', true, 'order_id', v_id, 'payment_method', v_method,
    'billing_type', v_type, 'number', v_number, 'invoice_status', v_status,
    'invoice_message', v_pending_msg);
end $$;
revoke all on function public.confirm_payment(jsonb) from public, anon;
grant execute on function public.confirm_payment(jsonb) to authenticated;
comment on function public.confirm_payment(jsonb) is
  '3.3 (bloque 3): cobra un pedido pendiente con el comprobante elegido (consumidor final o con datos); si el importe de la factura (con el recargo de servicio, sri_order_invoice_amount) pasa del tope de consumidor final de la configuración vigente, exige cédula o RUC (billing_required). payments.confirm en la sucursal (el dueño pasa). Devuelve el número de la factura si salió.';

-- ---------------------------------------------------------------------
-- 5) revert_payment · revertir un cobro con motivo, permiso y contraseña (3.4, R35)
-- ---------------------------------------------------------------------
-- p = {order_id, reason_code, note?, requested_by?}. La llama el panel con
-- el JWT de QUIEN AUTORIZA (un cliente aislado, lib/services/authorize.ts):
-- auth.uid() es quien autoriza y su permiso es el que cuenta. requested_by
-- es la persona en sesión en el panel (la caja compartida): se guarda solo
-- como dato y solo si es del personal o el dueño. Revisa, en orden:
-- forbidden (sin payments.refund; el dueño pasa), password_required,
-- invalid_input (el motivo), not_found, has_invoice e invalid_state. Deja
-- el pedido pendiente, el evento «pago» con el motivo y la bitácora.
create or replace function public.revert_payment(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  c_note_max  constant int := 300;
  v_order     public.orders%rowtype;
  v_id        uuid;
  v_code      text;
  v_note      text;
  v_requester uuid;
  v_number    text;
  v_rows      int;
begin
  if auth.uid() is null or not (public.is_admin() or public.has_permission('payments.refund')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Revertir un cobro lo autoriza el dueño o quien tiene el permiso «Revertir cobros y devolver dinero».');
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_code := nullif(p->>'reason_code', '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  if not public.order_reason_ok('revert', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('payments.refund', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para revertir cobros en esta sucursal.');
  end if;
  select i.establishment_code || '-' || i.emission_point_code || '-' || lpad(i.sequential::text, 9, '0')
    into v_number
    from public.electronic_invoices i where i.order_id = v_id and i.doc_type = '01';
  if v_number is not null then
    return jsonb_build_object('ok', false, 'error', 'has_invoice', 'number', v_number,
      'message', 'Este pedido ya tiene la factura ' || v_number
                 || ': el cobro ya no se revierte. Para devolver el dinero, cancela el pedido.');
  end if;
  if v_order.payment_status <> 'pagada' or v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido no está cobrado: no hay cobro que revertir.');
  end if;
  v_requester := public.try_uuid(p->>'requested_by');
  if v_requester is not null and not exists (
       select 1 from public.profiles where id = v_requester and role in ('admin', 'personal')) then
    v_requester := null;
  end if;

  -- El motivo llega al evento por log_order_event v4 (solo las RPC lo ponen).
  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  update public.orders set payment_status = 'pendiente'
   where id = v_id and payment_status = 'pagada';
  get diagnostics v_rows = row_count;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  if v_rows <> 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido no está cobrado: no hay cobro que revertir.');
  end if;
  perform public.log_audit('orders.payment_reverted', 'order', v_id::text,
    jsonb_build_object('reason_code', v_code, 'reason', v_note, 'requested_by', v_requester,
                       'total', v_order.total, 'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'order_id', v_id);
end $$;
revoke all on function public.revert_payment(jsonb) from public, anon;
grant execute on function public.revert_payment(jsonb) to authenticated;
comment on function public.revert_payment(jsonb) is
  '3.4 (bloque 3, R35): revierte un cobro sin factura con un motivo de la lista, el permiso payments.refund (el dueño pasa) y la contraseña de quien autoriza de hace menos de 5 minutos (recent_password_auth). Deja el evento «pago» con el motivo y orders.payment_reverted en la bitácora. Sin aviso al cliente.';

-- ---------------------------------------------------------------------
-- 6) El guardián: el cobro no se cambia por PATCH (D-c del bloque 3)
-- ---------------------------------------------------------------------
-- SECURITY INVOKER a propósito, como orders_staff_guard: solo mira los
-- cambios por la API (current_user = 'authenticated'), el dueño incluido.
-- Las RPC SECURITY DEFINER (confirm_payment, revert_payment, el despacho,
-- la conservación…) corren como su dueño y no pasan por aquí. Por orden
-- alfabético corre después de trg_order_status_guard («order_» va antes que
-- «orders_»): si rechaza, Postgres deshace la sentencia entera, también el
-- stock que ese disparador hubiera movido. El cancelar por PATCH sigue (P4).
-- Revisión de P2 (P2-01): también mira client_ref, que por la API ya no
-- cambia nunca. Si no, el dueño (o quien use su sesión en la caja) le ponía
-- la marca de la semilla a un pedido real, revertía o cobraba con la fecha y
-- volvía a dejar todo como estaba, sin motivo, sin bitácora y con la factura
-- viva. Y la exención de la semilla exige que el pedido no tenga factura.
create or replace function public.orders_action_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  if current_user <> 'authenticated' then
    return new;
  end if;
  -- La marca de la semilla (y la clave de idempotencia, DR42) la pone
  -- create_order al crear el pedido; después no cambia. Antes de la exención.
  if new.client_ref is distinct from old.client_ref then
    raise exception 'La referencia del pedido no cambia después de crearlo.' using errcode = '42501';
  end if;
  -- La semilla de demostración (R37): el dueño fija el estado, el cobro y la
  -- fecha real de SUS pedidos sembrados en el mismo PATCH (finalPatch de
  -- lib/demo/order-payload.ts). La marca sola no basta (la manda el
  -- navegador): hace falta también la fecha nueva, que solo el dueño cambia.
  -- Es la misma regla de orders_auto_invoice, que así tampoco la factura. Un
  -- pedido con factura nunca queda exento (invariante 10 de docs/03): un
  -- pedido de la semilla cobrado con «Cobrar» se facturó y ya no se revierte
  -- por PATCH.
  if public.is_admin() and public.is_demo_order(old.client_ref)
     and new.created_at is distinct from old.created_at
     and not public.order_has_invoice(old.id) then
    return new;
  end if;
  if new.payment_status is distinct from old.payment_status then
    if new.payment_status = 'pagada' then
      raise exception 'El cobro se registra con «Cobrar», que pide el comprobante.' using errcode = '42501';
    elsif old.payment_status = 'pagada' and new.payment_status = 'pendiente' then
      raise exception 'Revertir un cobro pide el motivo y la contraseña de quien autoriza: usa «Revertir pago».'
        using errcode = '42501';
    end if;
    raise exception 'El estado del cobro solo lo cambian las acciones del panel.' using errcode = '42501';
  end if;
  if new.payment_method is distinct from old.payment_method and public.order_has_invoice(old.id) then
    raise exception 'Este pedido ya tiene factura: su forma de pago ya no cambia.' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function public.orders_action_guard() from public, anon, authenticated;
drop trigger if exists trg_orders_action_guard on public.orders;
create trigger trg_orders_action_guard
  before update of status, payment_status, payment_method, client_ref on public.orders
  for each row execute function public.orders_action_guard();
comment on trigger trg_orders_action_guard on public.orders is
  '3.3/3.4 (bloque 3, D-c): por la API nadie, tampoco el dueño, cambia el cobro, la forma de pago de un pedido facturado ni client_ref; se cobra con confirm_payment y se revierte con revert_payment. La semilla de demostración del dueño queda exenta mientras no tenga factura.';

-- ---------------------------------------------------------------------
-- 7) log_order_event · versión G05b + 3.4: el motivo y su nota
-- ---------------------------------------------------------------------
create or replace function public.log_order_event()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  -- 3.4: el motivo de la lista y su nota los ponen solo las RPC
  -- (revert_payment; desde P4, cancelar y anular) con set_config local;
  -- un cambio por la API no los trae.
  v_reason text := nullif(current_setting('ojo.order_reason', true), '');
  v_note   text := left(nullif(current_setting('ojo.order_reason_note', true), ''), 300);
begin
  if tg_op = 'INSERT' then
    insert into public.order_events (order_id, actor, event, to_status, to_payment,
      payment_method, total, cash_session_id)
    values (new.id, auth.uid(), 'creado', new.status, new.payment_status,
      new.payment_method::text, new.total, new.cash_session_id);
  else
    if new.status is distinct from old.status then
      insert into public.order_events (order_id, actor, event, from_status, to_status,
        payment_method, total, cash_session_id, reason_code, note)
      values (new.id, auth.uid(), 'estado', old.status, new.status,
        new.payment_method::text, new.total, coalesce(new.cash_session_id, old.cash_session_id),
        v_reason, v_note);
    end if;
    if new.payment_status is distinct from old.payment_status then
      insert into public.order_events (order_id, actor, event, from_payment, to_payment,
        payment_method, total, cash_session_id, reason_code, note)
      values (new.id, auth.uid(), 'pago', old.payment_status, new.payment_status,
        new.payment_method::text, new.total, coalesce(new.cash_session_id, old.cash_session_id),
        v_reason, v_note);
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

-- ---------------------------------------------------------------------
-- 8) get_payment_options · versión 1.7 + 3.3: si Facturación está encendida
--    y el tope de consumidor final (la web y el panel los muestran)
-- ---------------------------------------------------------------------
create or replace function public.get_payment_options()
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object(
    'card_on_site', coalesce(ps.card_on_site, true),
    'cash_on_pickup', coalesce(ps.cash_on_pickup, false),
    'cash_on_delivery', coalesce(ps.cash_on_delivery, false),
    'invoicing_on', public.is_module_enabled('module_facturacion'),
    'final_consumer_cap', public.sri_final_consumer_cap(public.default_branch_id()))
  from (select 1) as one
  left join public.payment_settings ps on ps.id = 1;
$$;
revoke all on function public.get_payment_options() from public;
grant execute on function public.get_payment_options() to anon, authenticated;
comment on function public.get_payment_options() is
  '1.7: formas de pago que la web ofrece al público ({card_on_site, cash_on_pickup, cash_on_delivery}); sin fila, los valores por defecto. 3.3: también invoicing_on (Facturación encendida) y final_consumer_cap (el tope de consumidor final de la sucursal principal, la de la web y la de «Nueva orden»), para pedir los datos del comprador antes de cobrar. El cuadro «Cobrar» de un pedido guardado usa get_charge_rule (el tope de su sucursal y el importe de su factura).';

-- ---------------------------------------------------------------------
-- 8b) get_charge_rule · el tope de un pedido guardado (revisión de P2)
-- ---------------------------------------------------------------------
-- El cuadro «Cobrar» de la tarjeta pregunta por SU pedido (P2-07): el tope
-- de la entidad legal de la sucursal del pedido, que es el que aplica
-- confirm_payment (get_payment_options da el de la principal, el de la web),
-- y el importe que sumaría su factura con la cuenta de confirm_payment y
-- prepare_invoice (P2-06). buyer_required es la respuesta de la base para
-- ese pedido. Solo el dueño o quien cobra en esa sucursal (payments.confirm);
-- el cliente recibe forbidden. Sin datos del comprador.
create or replace function public.get_charge_rule(p_order uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_branch uuid;
  v_amount numeric;
begin
  if auth.uid() is null or not (public.is_admin() or public.has_permission('payments.confirm')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar cobros.');
  end if;
  if p_order is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el pedido.');
  end if;
  select branch_id into v_branch from public.orders where id = p_order;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if not public.is_admin() and not public.has_permission('payments.confirm', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar cobros en esta sucursal.');
  end if;
  v_amount := public.sri_order_invoice_amount(p_order);
  return jsonb_build_object('ok', true, 'order_id', p_order,
    'invoicing_on', public.is_module_enabled('module_facturacion'),
    'final_consumer_cap', public.sri_final_consumer_cap(v_branch),
    'invoice_amount', v_amount,
    'buyer_required', public.sri_buyer_required(v_branch, v_amount));
end $$;
revoke all on function public.get_charge_rule(uuid) from public, anon;
grant execute on function public.get_charge_rule(uuid) to authenticated;
comment on function public.get_charge_rule(uuid) is
  'Revisión de P2 (3.3): para el cuadro «Cobrar» de un pedido guardado, {invoicing_on, final_consumer_cap (el de la sucursal del pedido), invoice_amount (lo que sumaría su factura, con el recargo de servicio: sri_order_invoice_amount), buyer_required}. El dueño o payments.confirm en esa sucursal.';

-- ---------------------------------------------------------------------
-- 9) create_order: el cuerpo de 20261015050000 (1.7) con la sección 3b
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
  v_move         jsonb;
  v_mod_err      text;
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
  -- 1.7 · formas de pago que el dueño enciende para la web
  v_pay_opts     jsonb;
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

  -- H28: los cambios de ingredientes de cada línea (quitar, agregar, extra)
  -- solo con el módulo encendido y validados contra los componentes del plato.
  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where (case when jsonb_typeof(it->'modifiers') = 'array' then jsonb_array_length(it->'modifiers') else 0 end) > 0
  ) then
    if not public.is_module_enabled('module_personalizacion') then
      return jsonb_build_object('ok', false, 'error', 'invalid_modifier',
        'message', 'La personalización de platos no está disponible por ahora.');
    end if;
    select string_agg(x.e, ' ') into v_mod_err
      from (select public.order_item_modifiers_error((it->>'menu_item_id')::uuid, it->'modifiers') as e
              from jsonb_array_elements(p_items) it
             where (case when jsonb_typeof(it->'modifiers') = 'array' then jsonb_array_length(it->'modifiers') else 0 end) > 0) x
     where x.e is not null;
    if v_mod_err is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_modifier', 'message', v_mod_err);
    end if;
  end if;

  -- ================= 1b-quater) Formas de pago del público (1.7) ========
  -- La web ofrece solo lo que el local puede cobrar: la tarjeta con el
  -- datáfono del local (en la mesa o al retirar), el efectivo en la mesa y,
  -- si el dueño los enciende, el efectivo al retirar o contra entrega; el
  -- domicilio y la reserva se pagan por transferencia. El dueño y el
  -- personal registran cualquier forma (pedidos por teléfono, cobro en
  -- caja). Va después de validar el carrito y antes de reservar stock o
  -- escribir nada. Sin casts: se compara el texto que arma
  -- get_payment_options().
  if not v_is_admin then
    v_pay_opts := public.get_payment_options();
    if not (
      (v_order_type = 'restaurante'
        and (v_payment in ('efectivo', 'transferencia')
             or (v_payment = 'tarjeta' and v_pay_opts->>'card_on_site' = 'true')))
      or (v_order_type = 'para_llevar'
        and (v_payment = 'transferencia'
             or (v_payment = 'tarjeta' and v_pay_opts->>'card_on_site' = 'true')
             or (v_payment = 'efectivo' and v_pay_opts->>'cash_on_pickup' = 'true')))
      or (v_order_type = 'domicilio'
        and (v_payment = 'transferencia'
             or (v_payment = 'efectivo' and v_pay_opts->>'cash_on_delivery' = 'true')))
      -- La reserva paga el total por transferencia hasta que llegue el
      -- anticipo del 50 % (fila 4.3 del plan de la fase 2).
      or (v_order_type = 'reserva' and v_payment = 'transferencia')
    ) then
      return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
        'message', case
          when v_payment = 'pendiente' then 'Elige cómo vas a pagar tu pedido.'
          when v_order_type = 'reserva' then 'Las reservas se pagan por transferencia.'
          else 'Esa forma de pago no está disponible para este tipo de pedido. Elige otra.'
        end);
    end if;
    -- La transferencia lleva su comprobante: sin él, el local no tiene qué
    -- revisar. La base exige una URL con la forma del bucket (ya validada
    -- arriba con is_receipt_url), no comprueba que el archivo exista: el
    -- pago queda «pendiente» hasta que el personal lo verifica (docs/03).
    if v_payment = 'transferencia' and nullif(p_order->>'payment_receipt_url', '') is null then
      return jsonb_build_object('ok', false, 'error', 'receipt_required',
        'message', 'Sube el comprobante de tu transferencia para confirmar el pedido.');
    end if;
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
      nullif(trim(coalesce(it->>'notes', '')), '')            as notes,
      case when jsonb_typeof(it->'modifiers') = 'array' then it->'modifiers' else '[]'::jsonb end as modifiers
    from jsonb_array_elements(p_items) it
  ),
  resolved as (
    select
      jsonb_build_object(
        'id',            gen_random_uuid(),
        'menu_item_id',  r.menu_item_id,
        'name',          m.name || case when r.combo then ' (Combo)' else '' end,
        'variant_label', v.label,
        'quantity',      r.quantity,
        'unit_price',    u.unit_price,
        'subtotal',      round(u.unit_price * r.quantity, 2),
        'combo',         r.combo,
        'notes',         r.notes,
        'modifiers',     mo.list,
        'modifiers_label', mo.label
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
    -- H28: los cambios de ingredientes ya validados, con su precio y su insumo.
    cross join lateral (
      select coalesce(jsonb_agg(jsonb_build_object(
               'component_id', c.id, 'name', c.name, 'action', md->>'action',
               'price_delta', case when md->>'action' in ('add', 'extra') then c.extra_price else 0 end,
               'inventory_item_id', c.inventory_item_id,
               'quantity_delta', case when c.inventory_item_id is null then 0
                                      when md->>'action' = 'remove' then -c.quantity_needed
                                      else c.quantity_needed end)
               order by c.sort_order, md->>'action'), '[]'::jsonb) as list,
             coalesce(sum(case when md->>'action' in ('add', 'extra') then c.extra_price else 0 end), 0) as extra,
             left(string_agg(case md->>'action'
                               when 'remove' then 'sin ' || c.name
                               when 'extra' then 'extra ' || c.name
                               else '+ ' || c.name end, ' · ' order by c.sort_order, md->>'action'), 300) as label
        from jsonb_array_elements(r.modifiers) md
        join public.menu_item_components c
          on c.id = public.try_uuid(md->>'component_id') and c.menu_item_id = r.menu_item_id
    ) mo
    cross join lateral (
      select round(
        coalesce(v.price, m.price, 0)
        + case when r.combo then coalesce(m.combo_extra_price, 0) else 0 end
        + mo.extra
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

  -- ================= 3b) Comprobante por encima del tope (3.3) ==========
  -- A consumidor final se factura hasta el tope de la configuración vigente
  -- (sri_final_consumer_cap, 50 USD por defecto; docs/22 §2.4). El público
  -- elige el comprobante al pedir y, con Facturación encendida, por encima
  -- del tope da su cédula o RUC: con PayPhone (3b) nadie confirma el cobro a
  -- mano. El panel, solo cuando el pedido llega cobrado (cobra en caja); si
  -- no, lo pide confirm_payment al cobrar. Se mide el importe que sumaría la
  -- factura (sri_invoice_amount sobre las líneas ya calculadas y la tarifa de
  -- envío: el IVA por línea y el recargo de servicio), el mismo de
  -- confirm_payment y prepare_invoice (revisión de P2, P2-06). Solo queda
  -- fuera la semilla del DUEÑO, que la crea ya cobrada y orders_auto_invoice
  -- no la factura. La marca la manda el navegador: la del público o la del
  -- personal no exime (P2-10). La semilla web, que entra como invitado, trae
  -- los datos de factura de prueba cuando la base se los pide
  -- (lib/demo/run.ts). Antes de reservar stock o escribir nada.
  if v_billing_type = 'consumidor_final'
     and (not v_is_admin or v_pay_status = 'pagada')
     and not (v_is_owner and public.is_demo_order(v_client_ref))
     and public.is_module_enabled('module_facturacion') then
    if public.sri_buyer_required(v_branch, public.sri_invoice_amount(v_branch, v_lines, v_fee)) then
      return public.billing_required_response(v_branch, not v_is_admin);
    end if;
  end if;

  -- ================= 4) Reserva de stock (solo platos con receta) ======
  with raw as (
    select (it->>'menu_item_id')::uuid as menu_item_id,
           coalesce(public.try_int(it->>'quantity'), 1) as quantity,
           case when jsonb_typeof(it->'modifiers') = 'array' then it->'modifiers' else '[]'::jsonb end as modifiers
    from jsonb_array_elements(p_items) it
  ),
  needs as (
    select rc.inventory_item_id as iid, rc.quantity_needed * r.quantity as needed
      from raw r
      join public.recipes rc on rc.menu_item_id = r.menu_item_id
    union all
    -- H28: lo que agrega o quita cada cambio de ingrediente, por componente.
    select c.inventory_item_id,
           case when md->>'action' = 'remove' then -c.quantity_needed else c.quantity_needed end * r.quantity
      from raw r
      cross join jsonb_array_elements(r.modifiers) md
      join public.menu_item_components c
        on c.id = public.try_uuid(md->>'component_id') and c.menu_item_id = r.menu_item_id
     where c.inventory_item_id is not null and c.quantity_needed > 0
  )
  select array_agg(iid order by iid), array_agg(needed order by iid)
    into v_ids, v_needs
  from (
    select iid, round(sum(needed), 3) as needed
      from needs
     group by iid
    having sum(needed) > 0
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

    -- H34: cada descuento es un movimiento de venta al costo promedio vigente.
    for i in 1 .. array_length(v_ids, 1) loop
      v_move := public.inventory_apply(v_ids[i], 'venta', -v_needs[i], null, v_order_id, null, null, now());
      if coalesce(v_move->>'ok', 'false') <> 'true' then
        return v_move;
      end if;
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
    id, order_id, menu_item_id, name, variant_label, quantity, unit_price, subtotal, combo, notes, modifiers_label
  )
  select
    (l->>'id')::uuid,
    v_order_id,
    (l->>'menu_item_id')::uuid,
    l->>'name',
    l->>'variant_label',
    (l->>'quantity')::int,
    (l->>'unit_price')::numeric,
    (l->>'subtotal')::numeric,
    (l->>'combo')::boolean,
    l->>'notes',
    l->>'modifiers_label'
  from jsonb_array_elements(v_lines) l;

  -- H28: los cambios de cada línea, con el nombre y el precio congelados.
  insert into public.order_item_modifiers (order_item_id, component_id, name, action, price_delta, inventory_item_id, quantity_delta)
  select (l->>'id')::uuid, public.try_uuid(md->>'component_id'), md->>'name', md->>'action',
         (md->>'price_delta')::numeric, public.try_uuid(md->>'inventory_item_id'), (md->>'quantity_delta')::numeric
    from jsonb_array_elements(v_lines) l
    cross join jsonb_array_elements(coalesce(l->'modifiers', '[]'::jsonb)) md;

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
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento vigente, guarda alergias solo con autorización, valida cédula/RUC, teléfono y dirección, limita intentos por IP, teléfono y en total, es idempotente por client_ref, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo. Desde H11a, un pedido creado por el admin queda sin customer_id y con created_by = admin. Desde H15a acepta una ubicación de entrega opcional (module_mapa). Desde H16 el admin puede vincular un cliente frecuente con consentimiento vigente (module_clientes). Desde DR22 suma al total la tarifa de envío por distancia (o la que fija el admin) y la guarda en delivery_fee con su origen. Desde G02 pone la sucursal y el canal del pedido. Desde G03 el personal con orders.create registra pedidos en su alcance, y cobrar pide payments.confirm. Desde G05, con module_caja, cobrar en efectivo pide el turno abierto. Desde H34 cada descuento de stock es un movimiento de inventario con su costo. Desde H28 acepta por línea modifiers = [{component_id, action}] (quitar, agregar, extra) con module_personalizacion: el precio y el stock se recalculan por componente y lo que mande el cliente se ignora. Desde 1.7 el público solo paga con lo que la web ofrece para su tipo de pedido (payment_not_allowed): efectivo en la mesa, tarjeta en el local para la mesa y para llevar (card_on_site), efectivo al retirar o contra entrega solo si el dueño lo enciende (cash_on_pickup, cash_on_delivery), la reserva solo por transferencia y toda transferencia con su comprobante (receipt_required); el dueño y el personal registran cualquier forma. Desde 3.3, a consumidor final no pasa del tope de la configuración vigente (sri_final_consumer_cap, 50 USD por defecto) cuando Facturación está encendida: el público siempre y el panel cuando el pedido llega cobrado reciben billing_required. Desde la revisión de P2 se mide el importe que sumaría la factura (sri_invoice_amount: el IVA por línea y el recargo de servicio, como prepare_invoice) y solo queda fuera la semilla de demostración del dueño.';

-- ---------------------------------------------------------------------
-- 10) Nadie inserta pedidos por la API, tampoco el dueño (revisión de P2)
-- ---------------------------------------------------------------------
-- La policy de INSERT del dueño (20261007100300) le dejaba crear por REST un
-- pedido ya cobrado sin pasar por create_order: sin confirm_payment, sin el
-- tope de 3b y, con la marca de la semilla, sin factura (P2-02). Nada del
-- repositorio la usa: el panel, la web y la semilla crean con create_order,
-- que es SECURITY DEFINER, y los scripts SQL insertan como postgres. Sin la
-- policy y sin el privilegio, un INSERT por la API responde 403 (42501).
drop policy if exists "orders_insert_admin" on public.orders;
drop policy if exists "order_items_insert_admin" on public.order_items;
revoke insert on public.orders, public.order_items from anon, authenticated;
