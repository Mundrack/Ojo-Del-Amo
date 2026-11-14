-- =====================================================================
-- F-166 y F-167 (B9.3, auditoría final parte 3, SRI): el texto del
-- comprador no rompe el XML, una factura rechazada en producción se emite
-- de nuevo, y una reserva sin servir no se factura a mano.
--
-- F-166: confirm_payment, create_order y add_billing_to_order aceptan un
-- salto de línea en el nombre o la dirección del comprador (la web usa
-- <input>, pero la API no lo impide); prepare_invoice lo congelaba en la
-- factura y el XML no cumple el esquema del SRI (razonSocialComprador y
-- direccionComprador son [^\n]*; tampoco U+FFFE): la factura quedaba
-- devuelta o no autorizada con el secuencial gastado. En producción no
-- había salida: electronic_invoices_keep no deja borrarla y nada la
-- cambiaba.
-- - xml_safe_text (interna): una sola línea, sin tabuladores ni lo que el
--   XML no admite. prepare_invoice la usa en el nombre, la dirección y el
--   correo del comprador y en la descripción de cada línea.
-- - reissue_invoice(uuid, text): una factura de producción devuelta o no
--   autorizada queda «reemplazada» (estado nuevo; sin pedido, que pasa a
--   replaced_order_id) y se prepara otra para el pedido, con el siguiente
--   secuencial; pide el motivo y queda en la bitácora. La reemplazada no
--   vuelve a cambiar (record_invoice_result), ni se reenvía
--   (sri_send_authorize), ni entra en la cola.
--
-- F-167: prepare_invoice no factura a mano una reserva todavía no servida
-- (R4: se factura al entregarla, como en orders_auto_invoice).
--
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.xml_safe_text(p text)
returns text
language sql immutable
set search_path = ''
as $$
  select nullif(btrim(regexp_replace(
           regexp_replace(coalesce(p, ''), '[\r\n\t]+', ' ', 'g'),
           '[\x01-\x08\x0B\x0C\x0E-\x1F￾￿]', '', 'g')), '');
$$;

revoke all on function public.xml_safe_text(text) from public, anon, authenticated;

alter table public.electronic_invoices
  add column if not exists replaced_order_id uuid references public.orders(id) on delete set null;

alter table public.electronic_invoices drop constraint if exists electronic_invoices_status_check;
alter table public.electronic_invoices add constraint electronic_invoices_status_check
  check (status = any (array['pendiente', 'firmada', 'recibida', 'devuelta', 'autorizada', 'no_autorizada',
                             'anulada', 'reemplazada']));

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
  -- 6.1 B: el anticipo de la reserva y las formas de pago de la factura.
  v_adv      numeric;
  v_pays     jsonb;
  v_single   text;
  v_fix      text;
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
  -- F-37 (B9.1): un pedido de otro negocio no existe para quien llama.
  if not found or not public.order_in_my_tenant(p_order) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if v_order.payment_status <> 'pagada' or v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se factura un pedido cobrado: una factura a consumidor final ya no se anula.');
  end if;
  -- F-167: una reserva se factura al servirla (R4), como en orders_auto_invoice.
  if v_order.order_type = 'reserva' and v_order.status <> 'entregado' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Una reserva se factura al entregarla.');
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
  -- F-166: en una sola línea y sin lo que el XML del SRI no admite.
  v_bname := case when v_type = '07' then 'CONSUMIDOR FINAL'
                  else left(coalesce(public.xml_safe_text(coalesce(v_order.billing_name, v_order.customer_name)),
                                     btrim(coalesce(v_order.billing_name, v_order.customer_name))), 300) end;
  v_payment := case v_order.payment_method
    when 'efectivo' then '01' when 'transferencia' then '20'
    -- 3b.3: con tarjeta en línea, el tipo de la tarjeta que aprobó PayPhone.
    when 'tarjeta' then coalesce(
      (select case when op.card_type ilike 'deb%' then '16' when op.card_type ilike 'cred%' then '19' end
         from public.online_payments op
        where op.order_id = v_order.id and op.status = 'aprobado'
        order by op.confirmed_at desc limit 1),
      v_cfg.card_payment_code) end;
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
    case when v_type <> '07' then left(public.xml_safe_text(v_order.billing_address), 300) end,
    case when v_type <> '07' then left(public.xml_safe_text(v_order.billing_email), 254) end,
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
      unit_price, subtotal, rate_code, rate, tax_base, tax_value, order_item_id)
    values (v_id, v_l.line_no, v_l.main_code, coalesce(public.xml_safe_text(v_l.description), v_l.description),
            v_l.quantity, v_l.unit_price, v_l.base,
            v_l.rate_code, v_l.rate, v_l.base, v_l.tax, v_l.order_item_id);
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

  -- 6.1 B: lo pagado por el anticipo de la reserva, con la forma de sus
  -- pagos verificados (en proporción), y el resto con la del cobro.
  v_adv := public.order_advance_applied(p_order);
  if v_adv > 0 then
    select coalesce(jsonb_agg(jsonb_build_object('code', x.code, 'total', x.total) order by x.code), '[]'::jsonb)
      into v_pays
      from (select y.code, sum(y.total)::numeric(12,2) as total
              from (select case p.method when 'efectivo' then '01' when 'transferencia' then '20'
                                         else v_cfg.card_payment_code end as code,
                           round(v_adv * p.amount / sum(p.amount) over (), 2) as total
                      from public.reservation_payments p
                      join public.reservation_accounts a on a.reservation_id = p.reservation_id
                     where a.id = v_order.reservation_account_id and p.status = 'verificado'
                    union all
                    select v_payment, v_subtotal + v_taxsum + v_tip - v_adv) y
             where y.total > 0
             group by y.code) x;
    if jsonb_array_length(v_pays) < 2 then
      -- Una sola forma (el anticipo cubrió todo, o todo fue de la misma):
      -- la factura va por ella, no por la que se eligió al cobrar.
      v_single := v_pays->0->>'code';
      v_pays := null;
    else
      -- El centavo del reparto va a la forma de ahora (si no quedó nada por
      -- cobrar, a la última): así la suma cuadra con el total.
      v_fix := coalesce((select e->>'code' from jsonb_array_elements(v_pays) e where e->>'code' = v_payment),
                        v_pays->(jsonb_array_length(v_pays) - 1)->>'code');
      v_pays := (select jsonb_agg(case when e.v->>'code' = v_fix
                                       then jsonb_set(e.v, '{total}', to_jsonb(round((e.v->>'total')::numeric
                                         + (v_subtotal + v_taxsum + v_tip)
                                         - (select sum((z->>'total')::numeric) from jsonb_array_elements(v_pays) z), 2)))
                                       else e.v end order by e.ord)
                   from jsonb_array_elements(v_pays) with ordinality e(v, ord));
    end if;
  end if;
  update public.electronic_invoices
     set subtotal = v_subtotal, tax_total = v_taxsum, tip = v_tip,
         payments = v_pays,
         payment_code = coalesce(v_single, payment_code),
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
  -- F-166: una reemplazada tampoco vuelve atrás.
  v_locked := v_inv.status in ('autorizada', 'anulada', 'reemplazada');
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
  -- F-166: la reemplazada ya tiene otra en su lugar.
  if v_inv.status = 'reemplazada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'actor', auth.uid(),
      'message', 'Esa factura ya se reemplazó con otra.');
  end if;
  -- F-163: una nota rechazada que ya se reemplazó acreditaría dos veces.
  if v_inv.doc_type = '04' and v_inv.status in ('devuelta', 'no_autorizada')
     and not public.credit_note_fits(v_inv.id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'actor', auth.uid(),
      'message', 'Esa nota de crédito ya se reemplazó con otra: reenviarla acreditaría la factura dos veces.');
  end if;
  return jsonb_build_object('ok', true, 'invoice_id', v_inv.id, 'actor', auth.uid());
end $$;

revoke all on function public.sri_send_authorize(uuid) from public, anon;
grant execute on function public.sri_send_authorize(uuid) to authenticated;

create or replace function public.reissue_invoice(p_invoice uuid, p_reason text)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_inv    public.electronic_invoices%rowtype;
  v_reason text := btrim(coalesce(p_reason, ''));
  v_order  uuid;
  v_r      jsonb;
  v_number text;
begin
  if not public.invoice_send_allowed() then
    return public.invoice_send_denied();
  end if;
  if not public.is_module_enabled('module_facturacion') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'La facturación electrónica está apagada (Configuración → Módulos).');
  end if;
  if char_length(v_reason) not between c_reason_min and c_reason_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe el motivo (de 3 a 300 caracteres).');
  end if;
  select * into v_inv from public.electronic_invoices
   where id = p_invoice and tenant_id = public.current_tenant_id() for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa factura no existe.');
  end if;
  if v_inv.doc_type <> '01' or v_inv.environment <> 2 or v_inv.order_id is null
     or v_inv.status not in ('devuelta', 'no_autorizada') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se emite de nuevo una factura de producción devuelta o no autorizada.');
  end if;
  v_order := v_inv.order_id;
  v_number := v_inv.establishment_code || '-' || v_inv.emission_point_code || '-' || lpad(v_inv.sequential::text, 9, '0');
  update public.electronic_invoices
     set status = 'reemplazada', order_id = null, replaced_order_id = v_order,
         claimed_until = null, next_attempt_at = null
   where id = v_inv.id;
  perform public.log_audit('sri.invoice_reissued', 'electronic_invoice', v_inv.id::text,
    jsonb_build_object('order', v_order, 'status_was', v_inv.status, 'number', v_number, 'reason', v_reason));
  v_r := public.prepare_invoice(v_order);
  if coalesce((v_r->>'ok')::boolean, false) is not true then
    -- Se deshace el reemplazo: la rechazada sigue como estaba.
    raise exception using errcode = 'P0001',
      message = coalesce(v_r->>'message', 'No se pudo preparar la factura nueva.');
  end if;
  begin
    perform public.sri_dispatch_now(public.try_uuid(v_r->>'invoice_id'));
  exception when others then
    raise warning 'envío inmediato de la factura % falló: % / %', v_r->>'invoice_id', sqlstate, sqlerrm;
  end;
  return v_r || jsonb_build_object('replaced_invoice_id', v_inv.id,
    'message', format('Se emitió la factura %s en reemplazo de la %s.', v_r->>'number', v_number));
exception when sqlstate 'P0001' then
  return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', sqlerrm);
end $$;

revoke all on function public.reissue_invoice(uuid, text) from public, anon;
grant execute on function public.reissue_invoice(uuid, text) to authenticated;
