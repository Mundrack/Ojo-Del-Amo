-- =====================================================================
-- Corregir la forma de pago de un cobro con factura, como dice la ley
-- (D100; F-256). Respuesta del dueño del 30-oct, 08:50, a la pregunta 3:
-- «como diga la ley», fácil de usar para el personal, explicado con sus
-- casos en el manual y «la seguridad, sobre todo la seguridad».
--
-- Con Facturación encendida todo cobro sale con su factura en el acto, y
-- desde entonces una forma de pago mal anotada no tenía arreglo: el PATCH lo
-- rechaza `orders_action_guard` (D51, F-130), y `request_revert` y
-- `decide_refund` (tipo `revert`) responden `has_invoice` (F-256; en la base
-- del dueño 1 262 de 1 263 facturas 01 son de pedidos cobrados).
--
-- Lo que dice la norma (textos leídos en sri.gob.ec el 3-nov-2026):
-- - Res. NAC-DGERCGC18-00000233, art. 9, y la ficha técnica de comprobantes
--   electrónicos (offline, v2.34), 5.10: un comprobante devuelto, rechazado
--   o no autorizado se rectifica y se transmite de nuevo en 24 horas con la
--   misma clave de acceso y el mismo secuencial, y se avisa al receptor.
-- - Reglamento de Comprobantes de Venta, art. 15: las notas de crédito se
--   emiten para anular operaciones (y aceptar devoluciones o dar
--   descuentos), con la serie y el número del comprobante que modifican.
-- - Res. NAC-DGERCGC25-00000014, arts. 1 a 3 (reformada por la
--   NAC-DGERCGC25-00000017): un comprobante emitido con errores se anula en
--   línea (en el portal del SRI, hasta el día 7 del mes siguiente) o con una
--   nota de crédito; una factura a «consumidor final» no se anula una vez
--   transmitida y no admite nota de crédito (desde el 1-ene-2026).
-- - Ningún documento del SRI «cambia» la forma de pago de una factura ya
--   autorizada: se anula y se emite otra.
--
-- Qué hace esta migración (las firmas y los permisos de lo que ya existía,
-- igual):
-- 1) `refund_requests`: el tipo `payment_fix` y la columna `new_method` (la
--    forma de pago correcta; solo en ese tipo y distinta de `method`).
--    `credit_note_requests`: la causa `payment_fix`.
-- 2) `sri_payment_code` y `sri_invoice_payments` (internas): el código de la
--    forma de pago (Tabla 24 de la ficha) y el reparto con el anticipo de una
--    reserva, tal como los calculaba `prepare_invoice` v10. Así la factura
--    del cobro y la corrección usan la misma regla (C2).
-- 3) `order_payment_fix_case` (interna): en qué caso está la factura de
--    venta del pedido: sin factura, por enviar, devuelta o no autorizada, en
--    camino al SRI, autorizada con datos o autorizada a consumidor final.
-- 4) `order_payment_fix_apply` (interna): hace la corrección según el caso.
--    Sin factura, la forma de pago y la caja. Por enviar, devuelta o no
--    autorizada: la misma factura se rectifica (forma de pago y reparto),
--    vuelve a la cola con el mismo número y la misma clave y queda su
--    intento «corrección». Autorizada con datos: la factura vieja queda
--    autorizada y sin pedido (`replaced_order_id`), sale una factura nueva
--    con la forma correcta (`prepare_invoice`) y queda la solicitud de la
--    nota de crédito por el total (causa `payment_fix`). Autorizada a
--    consumidor final: solo la caja, y una solicitud bloqueada con la regla
--    del SRI para el contador. En camino al SRI: no toca nada.
-- 5) `request_payment_fix(p jsonb)` (nueva, API): la caja lo pide con su
--    sesión (como `request_revert`), con la forma correcta y qué pasó. Quien
--    pide es la sesión; la base fija qué turno de caja se afecta.
-- 6) `decide_refund` v8 = v7 (20261029230000) con la rama `payment_fix`:
--    lo autoriza otra persona con «Revertir cobros y devolver dinero», o el
--    dueño, con su contraseña de hace menos de 5 minutos; si la factura está
--    en camino o la factura nueva no sale, no cambia nada y la solicitud
--    sigue pendiente. El turno de caja de la corrección se bloquea como en
--    las devoluciones (F-16c) y su aviso dice cuál cerró.
-- 7) `log_order_event` v4 = v3 (20261016020000): el evento `metodo` guarda
--    el motivo y la nota de quien lo pidió, después de «X → Y».
-- 8) `order_refund_request` v4 = v3 (20261016060000): la tarjeta sabe a qué
--    forma de pago se pidió corregir (`new_method`).
-- 9) `cash_voids` v6 = v5 (20261016060000): pasar un cobro de efectivo a
--    otra forma cuenta en las alertas de caja de quien lo pidió (entregó el
--    efectivo), como el cobro revertido; antes quedaba a nombre de quien
--    autorizó.
-- 10) `prepare_invoice` v11 = v10 (20261027450000): usa los dos ayudantes
--    de 2) y la «factura ya emitida» es la de venta (01): la nota de crédito
--    de una factura reemplazada conserva el pedido.
-- 11) `issue_credit_note` v5 = v4 (20261027430000): la nota de una factura
--    reemplazada al corregir la forma de pago conserva el pedido
--    (`replaced_order_id`).
--
-- Lo que no cambia: con factura el cobro no se revierte (`request_revert`
-- sigue respondiendo `has_invoice`), el PATCH de la forma de pago sigue
-- rechazado (también al dueño) y el comprador de una factura no se corrige
-- desde aquí.
--
-- Idempotente (drop/add constraint, add column if not exists, create or
-- replace, comment on) y no destructiva: no cambia ni borra datos.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) El tipo de solicitud y la causa de la nota de crédito
-- ---------------------------------------------------------------------
alter table public.refund_requests drop constraint if exists refund_requests_kind_check;
alter table public.refund_requests add constraint refund_requests_kind_check
  check (kind in ('cancel', 'void', 'revert', 'removal', 'payment_fix'));
alter table public.refund_requests add column if not exists new_method text;
alter table public.refund_requests drop constraint if exists refund_requests_new_method_check;
alter table public.refund_requests add constraint refund_requests_new_method_check
  check (new_method is null or new_method in ('efectivo', 'tarjeta', 'transferencia'));
-- La forma correcta va solo en una corrección y siempre distinta de la que tenía.
alter table public.refund_requests drop constraint if exists refund_requests_payment_fix_check;
alter table public.refund_requests add constraint refund_requests_payment_fix_check
  check ((kind = 'payment_fix') = (new_method is not null)
         and (new_method is null or new_method <> method));
comment on column public.refund_requests.new_method is
  'D100 (F-256): en una corrección de la forma de pago (kind payment_fix), la forma correcta; distinta de method (la que tenía el cobro al pedirla).';

alter table public.credit_note_requests drop constraint if exists credit_note_requests_cause_check;
alter table public.credit_note_requests add constraint credit_note_requests_cause_check
  check (cause in ('cancelada', 'reembolsada', 'item_removed', 'payment_fix'));

-- ---------------------------------------------------------------------
-- 2) La forma de pago de la factura: una sola regla
-- ---------------------------------------------------------------------
-- El código de la Tabla 24 de la ficha técnica para una forma de pago del
-- pedido: efectivo 01, transferencia 20 y tarjeta, el tipo que aprobó
-- PayPhone (débito 16, crédito 19) o el de Configuración → Facturación.
create or replace function public.sri_payment_code(p_order uuid, p_method text, p_card_code text)
returns text
language sql stable security definer
set search_path = public
as $$
  select case p_method
    when 'efectivo' then '01' when 'transferencia' then '20'
    -- 3b.3: con tarjeta en línea, el tipo de la tarjeta que aprobó PayPhone.
    when 'tarjeta' then coalesce(
      (select case when op.card_type ilike 'deb%' then '16' when op.card_type ilike 'cred%' then '19' end
         from public.online_payments op
        where op.order_id = p_order and op.status = 'aprobado'
        order by op.confirmed_at desc limit 1),
      p_card_code) end;
$$;
revoke all on function public.sri_payment_code(uuid, text, text) from public, anon, authenticated;
comment on function public.sri_payment_code(uuid, text, text) is
  'D100: el código de la forma de pago de la factura (Tabla 24 de la ficha técnica) para una forma del pedido: efectivo 01, transferencia 20, tarjeta el tipo que aprobó PayPhone o el de la configuración. La usan prepare_invoice y la corrección de la forma de pago. Interna.';

-- Las formas de pago de la factura de un pedido (6.1 B): lo pagado por el
-- anticipo de su reserva, con la forma de sus pagos verificados (en
-- proporción), y el resto con la forma de ahora; el centavo del reparto va a
-- la forma de ahora (si no quedó nada por cobrar, a la última). Con una
-- sola forma, `payments` es nulo y `payment_code` es esa forma.
create or replace function public.sri_invoice_payments(p_order uuid, p_payment text, p_total numeric,
                                                       p_card_code text)
returns table (payment_code text, payments jsonb)
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_adv     numeric := public.order_advance_applied(p_order);
  v_account uuid := (select o.reservation_account_id from public.orders o where o.id = p_order);
  v_pays    jsonb;
  v_fix     text;
begin
  payment_code := p_payment;
  payments := null;
  if v_adv > 0 then
    select coalesce(jsonb_agg(jsonb_build_object('code', x.code, 'total', x.total) order by x.code), '[]'::jsonb)
      into v_pays
      from (select y.code, sum(y.total)::numeric(12,2) as total
              from (select case rp.method when 'efectivo' then '01' when 'transferencia' then '20'
                                          else p_card_code end as code,
                           round(v_adv * rp.amount / sum(rp.amount) over (), 2) as total
                      from public.reservation_payments rp
                      join public.reservation_accounts a on a.reservation_id = rp.reservation_id
                     where a.id = v_account and rp.status = 'verificado'
                    union all
                    select p_payment, p_total - v_adv) y
             where y.total > 0
             group by y.code) x;
    if jsonb_array_length(v_pays) < 2 then
      -- Una sola forma (el anticipo cubrió todo, o todo fue de la misma):
      -- la factura va por ella, no por la que se eligió al cobrar.
      payment_code := coalesce(v_pays->0->>'code', p_payment);
    else
      v_fix := coalesce((select e->>'code' from jsonb_array_elements(v_pays) e where e->>'code' = p_payment),
                        v_pays->(jsonb_array_length(v_pays) - 1)->>'code');
      payments := (select jsonb_agg(case when e.v->>'code' = v_fix
                                         then jsonb_set(e.v, '{total}', to_jsonb(round((e.v->>'total')::numeric
                                           + p_total
                                           - (select sum((z->>'total')::numeric) from jsonb_array_elements(v_pays) z), 2)))
                                         else e.v end order by e.ord)
                     from jsonb_array_elements(v_pays) with ordinality e(v, ord));
    end if;
  end if;
  return next;
end $$;
revoke all on function public.sri_invoice_payments(uuid, text, numeric, text) from public, anon, authenticated;
comment on function public.sri_invoice_payments(uuid, text, numeric, text) is
  'D100 (6.1 B): las formas de pago de la factura de un pedido: con anticipo de su reserva, lo pagado por el anticipo con la forma de sus pagos verificados y el resto con la forma de ahora (2 a 6 formas, el centavo a la de ahora); con una sola forma, payments nulo y payment_code esa forma. La usan prepare_invoice y la corrección de la forma de pago. Interna.';

-- ---------------------------------------------------------------------
-- 3) En qué caso está la factura de venta de un pedido
-- ---------------------------------------------------------------------
create or replace function public.order_payment_fix_case(o public.orders)
returns text
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_inv public.electronic_invoices%rowtype;
begin
  -- Una factura reemplazada ya no tiene pedido; una anulada no vale.
  select * into v_inv from public.electronic_invoices where order_id = o.id and doc_type = '01';
  if not found or v_inv.status = 'anulada' then
    return 'no_invoice';
  end if;
  -- Reservada por el firmador o por una persona: está saliendo al SRI.
  if v_inv.claimed_until is not null and v_inv.claimed_until > now() then
    return 'invoice_in_flight';
  end if;
  return case
    when v_inv.status = 'pendiente' then 'invoice_pending'
    when v_inv.status in ('devuelta', 'no_autorizada') then 'invoice_rejected'
    when v_inv.status = 'autorizada' and v_inv.buyer_id_type = '07' then 'invoice_final_consumer'
    when v_inv.status = 'autorizada' then 'invoice_authorized'
    -- firmada o recibida: el SRI tiene el XML firmado y falta su respuesta.
    else 'invoice_in_flight' end;
end $$;
revoke all on function public.order_payment_fix_case(public.orders) from public, anon, authenticated;
comment on function public.order_payment_fix_case(public.orders) is
  'D100 (F-256): el caso de la factura de venta de un pedido para corregir su forma de pago: no_invoice, invoice_pending, invoice_rejected (devuelta o no autorizada), invoice_in_flight (firmada, recibida o reservada por el firmador), invoice_authorized (con datos) o invoice_final_consumer. Interna.';

-- ---------------------------------------------------------------------
-- 4) La corrección, según el caso
-- ---------------------------------------------------------------------
create or replace function public.order_payment_fix_apply(o public.orders, r public.refund_requests)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_outcome_max constant int := 200;
  c_note_max    constant int := 300;
  v_inv      public.electronic_invoices%rowtype;
  v_case     text;
  v_env      int;
  v_card     text;
  v_code     text;
  v_pays     jsonb;
  v_number   text;
  v_new      jsonb := '{}'::jsonb;
  v_btype    text;
  v_bid      text;
  v_cnr      uuid;
begin
  -- La factura de venta, bloqueada: mientras se corrige, el firmador no la
  -- toma (sri_claim_invoices salta las bloqueadas) y su respuesta espera
  -- (record_invoice_result la bloquea). El caso se mira con ella bloqueada.
  select * into v_inv from public.electronic_invoices
   where order_id = o.id and doc_type = '01'
     for update;
  v_case := public.order_payment_fix_case(o);
  if v_case = 'invoice_in_flight' then
    raise exception 'La factura ya salió al SRI y espera su respuesta: inténtalo en unos minutos.'
      using errcode = 'P0001';
  end if;

  if v_case <> 'no_invoice' then
    v_number := v_inv.establishment_code || '-' || v_inv.emission_point_code || '-' || lpad(v_inv.sequential::text, 9, '0');
    select s.card_payment_code, s.environment into v_card, v_env
      from public.sri_issuer_settings s where s.legal_entity_id = v_inv.legal_entity_id;
    -- Lo que la factura diría con la forma correcta: la regla de prepare_invoice.
    v_code := public.sri_payment_code(o.id, r.new_method, v_card);
    if v_code is null then
      raise exception 'La forma de pago correcta no tiene su código del SRI: revisa la tarjeta en Configuración → Facturación.'
        using errcode = 'P0001';
    end if;
    select x.payment_code, x.payments into v_code, v_pays
      from public.sri_invoice_payments(o.id, v_code, v_inv.total, v_card) x;
    -- La factura ya lo dice (el anticipo de la reserva pagó todo con otra
    -- forma): no hay nada que corregir en ella.
    if v_code = v_inv.payment_code and v_pays is not distinct from v_inv.payments then
      v_case := 'invoice_unchanged';
    end if;
  end if;

  -- El pedido: la forma de pago y su turno de caja. En efectivo, el turno
  -- que se fijó al pedir; en otra forma, ninguno (orders_cash_session solo
  -- corre al cambiar el estado del cobro). El motivo y la nota llegan al
  -- evento `metodo` (log_order_event v4).
  perform set_config('ojo.order_reason', r.reason_code, true);
  perform set_config('ojo.order_reason_note', coalesce(r.note, ''), true);
  update public.orders
     set payment_method = r.new_method::public.payment_method,
         cash_session_id = case when r.new_method = 'efectivo' then r.cash_session_id end
   where id = o.id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);

  if v_case in ('invoice_pending', 'invoice_rejected') then
    -- Antes de autorizarse, la misma factura se rectifica: el mismo número y
    -- la misma clave de acceso (Res. NAC-DGERCGC18-00000233, art. 9; ficha
    -- técnica, 5.10). Vuelve a la cola y el firmador la arma de nuevo desde
    -- la fila; el correo del XML y del RIDE avisa al cliente al autorizarse.
    update public.electronic_invoices
       set payment_code = v_code, payments = v_pays, status = 'pendiente',
           next_attempt_at = now(), claimed_until = null
     where id = v_inv.id;
    insert into public.electronic_invoice_attempts (invoice_id, service, outcome, messages, origin, actor)
    values (v_inv.id, 'correccion',
            left(format('forma de pago rectificada: %s → %s (estaba %s)', v_inv.payment_code, v_code, v_inv.status),
                 c_outcome_max),
            '[]'::jsonb, 'manual', auth.uid());
    begin
      perform public.sri_dispatch_now(v_inv.id);
    exception when others then
      raise warning 'envío inmediato de la factura % falló: % / %', v_inv.id, sqlstate, sqlerrm;
    end;
  elsif v_case = 'invoice_authorized' then
    -- Autorizada con los datos del cliente: una factura autorizada no cambia;
    -- se anula con una nota de crédito por el total (Reglamento de
    -- Comprobantes, art. 15; Res. NAC-DGERCGC25-00000014, arts. 1 a 3) y sale
    -- una factura nueva con la forma correcta. La vieja queda autorizada y
    -- sin pedido, como una reemplazada (reissue_invoice).
    if v_env is distinct from v_inv.environment then
      raise exception 'La factura % es de otro ambiente del SRI que el de hoy: esta corrección va con el contador.', v_number
        using errcode = 'P0001';
    end if;
    if exists (select 1 from public.credit_note_requests c
                where c.invoice_id = v_inv.id and c.status in ('pendiente', 'bloqueada') and c.lines is null) then
      raise exception 'La factura % ya tiene una nota de crédito por revisar: emítela o descártala en Gerencia → Facturación antes de corregir el cobro.', v_number
        using errcode = 'P0001';
    end if;
    update public.electronic_invoices set order_id = null, replaced_order_id = o.id where id = v_inv.id;
    perform set_config('ojo.invoice_auto', '1', true);
    v_new := public.prepare_invoice(o.id);
    perform set_config('ojo.invoice_auto', '', true);
    if coalesce((v_new->>'ok')::boolean, false) is not true then
      raise exception using errcode = 'P0001',
        message = coalesce(v_new->>'message', 'No se pudo preparar la factura nueva.');
    end if;
    -- La nueva sale al mismo comprador; si el pedido ya no tiene sus datos
    -- (el cliente borró su cuenta), no se emite a otro.
    select i.buyer_id_type, i.buyer_id into v_btype, v_bid
      from public.electronic_invoices i where i.id = public.try_uuid(v_new->>'invoice_id');
    if v_btype is distinct from v_inv.buyer_id_type::text or v_bid is distinct from v_inv.buyer_id then
      raise exception 'El pedido ya no tiene los datos del comprador de la factura %: la factura nueva no saldría al mismo cliente. Esta corrección va con el contador.', v_number
        using errcode = 'P0001';
    end if;
    insert into public.credit_note_requests (tenant_id, invoice_id, order_id, cause, status, note)
    values (v_inv.tenant_id, v_inv.id, o.id, 'payment_fix', 'pendiente',
            left(format('Forma de pago corregida (%s → %s): anula la factura %s con una nota de crédito por el total; la reemplaza la factura %s.',
                        o.payment_method, r.new_method, v_number, v_new->>'number'), c_note_max))
    returning id into v_cnr;
    insert into public.electronic_invoice_attempts (invoice_id, service, outcome, messages, origin, actor)
    values (v_inv.id, 'correccion',
            left(format('reemplazada por la factura %s: forma de pago %s → %s', v_new->>'number', v_inv.payment_code, v_code),
                 c_outcome_max),
            '[]'::jsonb, 'manual', auth.uid());
    begin
      perform public.sri_dispatch_now(public.try_uuid(v_new->>'invoice_id'));
    exception when others then
      raise warning 'envío inmediato de la factura % falló: % / %', v_new->>'invoice_id', sqlstate, sqlerrm;
    end;
  elsif v_case = 'invoice_final_consumer' then
    -- A consumidor final la ley no deja anularla ni emitirle nota de crédito
    -- (Res. NAC-DGERCGC25-00000014, art. 3, desde el 1-ene-2026): se corrige
    -- solo lo de adentro (la caja y los libros) y queda anotado para el
    -- contador, como las devoluciones a consumidor final (F-24).
    select c.id into v_cnr from public.credit_note_requests c
     where c.invoice_id = v_inv.id and c.status in ('pendiente', 'bloqueada') and c.lines is null;
    if v_cnr is null then
      insert into public.credit_note_requests (tenant_id, invoice_id, order_id, cause, status, note)
      values (v_inv.tenant_id, v_inv.id, o.id, 'payment_fix', 'bloqueada',
              'La factura fue a consumidor final: desde 2026 el SRI no permite anularla ni emitirle nota de crédito (Res. NAC-DGERCGC25-00000014, art. 3). Se corrigió la forma de pago en la caja; la factura queda como salió.')
      returning id into v_cnr;
    end if;
  end if;

  return jsonb_build_object('case', v_case, 'from', o.payment_method, 'to', r.new_method,
    'invoice_id', v_inv.id, 'number', coalesce(v_new->>'number', v_number),
    'new_invoice_id', v_new->>'invoice_id',
    'replaced_number', case when v_case = 'invoice_authorized' then v_number end,
    'credit_note_request_id', v_cnr);
end $$;
revoke all on function public.order_payment_fix_apply(public.orders, public.refund_requests) from public, anon, authenticated;
comment on function public.order_payment_fix_apply(public.orders, public.refund_requests) is
  'D100 (F-256): corrige la forma de pago de un pedido cobrado según el caso de su factura (order_payment_fix_case): sin factura, solo el pedido y su turno; por enviar, devuelta o no autorizada, la misma factura rectificada y de vuelta en la cola con el mismo número y clave (Res. NAC-DGERCGC18-00000233, art. 9); autorizada con datos, factura nueva y solicitud de nota de crédito por el total de la vieja, que queda sin pedido (replaced_order_id); autorizada a consumidor final, solo el pedido y una solicitud bloqueada (Res. NAC-DGERCGC25-00000014, art. 3); en camino al SRI, nada (P0001). Interna: la llama decide_refund.';

-- ---------------------------------------------------------------------
-- 5) request_payment_fix: la caja pide corregir la forma de pago
-- ---------------------------------------------------------------------
create or replace function public.request_payment_fix(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_min constant int := 3;
  c_note_max constant int := 300;
  -- El motivo de la lista de revertir: «Me equivoqué de forma de pago».
  c_reason   constant text := 'wrong_method';
  v_order    public.orders%rowtype;
  v_id       uuid;
  v_new      text;
  v_note     text;
  v_case     text;
  v_state    text;
  v_session  uuid;
  v_req      uuid;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local corrige cobros.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_new := nullif(btrim(coalesce(p->>'new_method', '')), '');
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null or not public.order_in_my_tenant(v_id) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  -- La reserva de la cuenta se bloquea antes que el pedido (F-69), como en
  -- el cobro y en decide_refund.
  perform 1 from public.reservations rs
    join public.reservation_accounts a on a.reservation_id = rs.id
    join public.orders x on x.reservation_account_id = a.id
   where x.id = v_id
     for update of rs;
  select * into v_order from public.orders where id = v_id for update;
  if not public.is_admin()
     and not public.has_permission('payments.confirm', v_order.branch_id)
     and not public.has_permission('payments.refund', v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Pide corregir un cobro quien cobra en esta sucursal, o el dueño.');
  end if;
  if v_new is null or v_new not in ('efectivo', 'tarjeta', 'transferencia')
     or v_new = v_order.payment_method::text then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige la forma de pago correcta: efectivo, tarjeta o transferencia, distinta de la que tiene.');
  end if;
  if v_note is null or char_length(v_note) not between c_note_min and c_note_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe qué pasó (de 3 a 300 caracteres).');
  end if;
  if v_order.status = 'cancelada' or v_order.payment_status <> 'pagada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido no está cobrado: no hay forma de pago que corregir.');
  end if;
  if v_order.total <= 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido no cobró dinero: no hay forma de pago que corregir.');
  end if;
  if v_order.online_payment then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido se pagó con tarjeta en línea: el cobro lo confirmó PayPhone y no se corrige desde aquí.');
  end if;
  if exists (select 1 from public.refund_requests q where q.order_id = v_id and q.status = 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ya hay una solicitud pendiente para este pedido: la autoriza o la rechaza un gerente.');
  end if;
  v_case := public.order_payment_fix_case(v_order);
  if v_case = 'invoice_in_flight' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La factura ya salió al SRI y espera su respuesta: inténtalo en unos minutos.');
  end if;
  -- La caja (D100): si el cobro está en un turno (se cobró en efectivo), ese
  -- turno tiene que seguir abierto: un turno cerrado ya se contó y su
  -- conteo no se reescribe. Si la forma correcta es efectivo y el cobro no
  -- está en un turno, el efectivo entra al turno abierto de quien pide, como
  -- al cobrar (el dueño sin turno, sin turno).
  if v_order.cash_session_id is not null then
    select s.status into v_state from public.cash_sessions s where s.id = v_order.cash_session_id;
    if v_state is distinct from 'open' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'El turno de caja del cobro ya cerró y su efectivo ya se contó: esta corrección va con el contador, como un ajuste en Contabilidad, no desde la orden.');
    end if;
    v_session := v_order.cash_session_id;
  elsif v_new = 'efectivo' and public.is_module_enabled('module_caja') then
    select s.id into v_session from public.cash_sessions s
     where s.status = 'open' and s.branch_id = v_order.branch_id and s.opened_by = auth.uid()
     order by s.opened_at desc
     limit 1;
    if v_session is null and not public.is_admin() then
      return jsonb_build_object('ok', false, 'error', 'cash_session_required',
        'message', 'Abre tu turno de caja en esta sucursal antes de pasar un cobro a efectivo.');
    end if;
  end if;

  insert into public.refund_requests (tenant_id, branch_id, order_id, kind, amount, method, new_method,
                                      reason_code, note, cash_session_id, requested_by)
  values (coalesce((select b.tenant_id from public.branches b where b.id = v_order.branch_id),
                   public.current_tenant_id()),
          v_order.branch_id, v_id, 'payment_fix', v_order.total, v_order.payment_method::text, v_new,
          c_reason, left(v_note, c_note_max), v_session, auth.uid())
  returning id into v_req;
  -- Un toque sin cambios para que las otras pantallas (Realtime) lo vean.
  update public.orders set status = status where id = v_id;
  perform public.log_audit('orders.payment_fix_requested', 'order', v_id::text,
    jsonb_build_object('request_id', v_req, 'from', v_order.payment_method, 'to', v_new, 'reason', v_note,
                       'case', v_case, 'total', v_order.total, 'cash_session_id', v_session));
  return jsonb_build_object('ok', true, 'request_id', v_req, 'kind', 'payment_fix', 'case', v_case,
    'from', v_order.payment_method, 'to', v_new);
end $$;
revoke all on function public.request_payment_fix(jsonb) from public, anon, authenticated;
grant execute on function public.request_payment_fix(jsonb) to authenticated;
comment on function public.request_payment_fix(jsonb) is
  'D100 (F-256): la caja pide con su sesión corregir la forma de pago de un pedido cobrado (con o sin factura; no en línea), con la forma correcta y qué pasó (3 a 300). payments.confirm o payments.refund en la sucursal, o el dueño. Fija el turno de caja que se afecta: el del cobro, que tiene que seguir abierto, o, si pasa a efectivo, el turno abierto de quien pide (cash_session_required). Con la factura en camino al SRI no se pide (invalid_state). Lo autoriza otra persona con decide_refund (tipo payment_fix).';

-- ---------------------------------------------------------------------
-- 6) decide_refund v8: la rama de la corrección
-- ---------------------------------------------------------------------
create or replace function public.decide_refund(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_min constant int := 3;
  c_note_max constant int := 300;
  v_req      public.refund_requests%rowtype;
  v_order    public.orders%rowtype;
  v_id       uuid;
  v_approve  boolean;
  v_note     text;
  v_self     boolean;
  v_session  text;
  v_problem  text;
  v_refund   jsonb;
  v_waste    boolean := false;
  v_removed  jsonb;
  -- D100: lo que hizo la corrección de la forma de pago (el caso de su factura).
  v_fix      jsonb;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local autoriza devoluciones.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' or jsonb_typeof(p->'approve') is distinct from 'boolean' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta la decisión.');
  end if;
  v_id := public.try_uuid(p->>'request_id');
  v_approve := (p->>'approve')::boolean;
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta la devolución.');
  end if;
  if v_note is not null and char_length(v_note) > c_note_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La nota pasa de 300 caracteres.');
  end if;
  select * into v_req from public.refund_requests where id = v_id for update;
  if not found or v_req.tenant_id is distinct from public.current_tenant_id() then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa devolución no existe.');
  end if;
  if v_req.status <> 'pendiente' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa devolución ya se resolvió.');
  end if;
  -- F-69 (B9.1): la reserva de la cuenta se bloquea antes que el pedido, como
  -- en el cobro y en agregar platos. Cancelar la última cuenta sin cobrar
  -- cierra la reserva (trg_orders_close_reservation): tomarla después del
  -- pedido cruzaba los bloqueos con quien ya la tenía.
  perform 1 from public.reservations r
    join public.reservation_accounts a on a.reservation_id = r.id
    join public.orders o on o.reservation_account_id = a.id
   where o.id = v_req.order_id
     for update of r;
  select * into v_order from public.orders where id = v_req.order_id for update;
  v_self := v_req.requested_by = auth.uid();
  if not public.is_admin() then
    -- D61: con la cocina empezada, «Error al registrar el pedido» devuelve lo
    -- descontado sin merma (nadie lo cocinó), y eso solo lo afirma el dueño:
    -- aprobarla es solo suyo. Retirarla o rechazarla sigue como siempre.
    if v_approve and v_req.reason_code = 'entry_error' and public.order_kitchen_started(v_order) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'Una devolución por «Error al registrar el pedido» con la cocina empezada la autoriza solo el dueño.');
    end if;
    if v_self then
      -- Quien pidió puede retirar su solicitud, nunca autorizarla.
      if v_approve then
        return jsonb_build_object('ok', false, 'error', 'forbidden',
          'message', 'Quien lo pidió no lo autoriza: lo autoriza otra persona con «Revertir cobros y devolver dinero», o el dueño.');
      end if;
    elsif not public.has_permission('payments.refund', v_order.branch_id)
          or (v_req.kind in ('void', 'removal') and not public.has_permission('orders.adjust', v_order.branch_id)) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'Lo autoriza el dueño o quien tiene «Revertir cobros y devolver dinero» (y, si la cocina empezó o se quita un plato, «Anular, corregir y dar cortesías»).');
    end if;
  end if;
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;

  if not v_approve then
    if v_note is null or char_length(v_note) < c_note_min then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Escribe por qué se rechaza (de 3 a 300 caracteres).');
    end if;
    update public.refund_requests
       set status = 'rechazada', decided_by = auth.uid(), decided_at = now(), decision_note = v_note
     where id = v_id;
    update public.orders set status = status where id = v_order.id;
    perform public.log_audit(case when v_self then 'orders.refund_withdrawn' else 'orders.refund_rejected' end,
      'order', v_order.id::text,
      jsonb_build_object('request_id', v_id, 'kind', v_req.kind, 'requested_by', v_req.requested_by,
                         'reason', v_note));
    return jsonb_build_object('ok', true, 'approved', false, 'order_id', v_order.id);
  end if;

  -- ¿Sigue valiendo lo que se pidió?
  v_problem := case
    when v_order.status = 'cancelada' then 'El pedido ya está cancelado.'
    when v_order.payment_status <> 'pagada' then 'El pedido ya no está cobrado.'
    when v_req.kind in ('cancel', 'void') and v_order.total <> v_req.amount then
      'El total del pedido cambió desde que se pidió la devolución: pídela de nuevo.'
    when v_order.payment_method::text is distinct from v_req.method then
      'La forma de pago cambió desde que se pidió: pídelo de nuevo.'
    when v_req.kind = 'revert' and public.order_has_invoice(v_order.id) then
      'El pedido ya tiene factura: el cobro ya no se revierte. Para devolver el dinero, cancela el pedido.'
    when v_req.kind = 'cancel' and public.order_kitchen_started(v_order) then
      'La cocina empezó mientras se pedía la devolución: ya no se devuelve. Si la falla es del restaurante, pídela de nuevo con ese motivo.'
    when v_req.kind in ('cancel', 'void') and public.order_was_delivered(v_order) then
      'El pedido ya se entregó: no se devuelve desde aquí.'
    -- P6a: el plato sigue igual (cantidad y precio) y nada lo impide.
    when v_req.kind = 'removal' and not exists (
           select 1 from public.order_items oi
            where oi.id = v_req.order_item_id and oi.order_id = v_order.id and oi.line_kind = 'normal'
              and oi.quantity >= v_req.quantity
              -- F-136: el plato más su parte del servicio, como en request_item_removal.
              and oi.subtotal - round(oi.unit_price * (oi.quantity - v_req.quantity), 2)
                  + public.order_service_share(v_order.id, oi.menu_item_id, v_req.quantity,
                      oi.subtotal - round(oi.unit_price * (oi.quantity - v_req.quantity), 2)) = v_req.amount) then
      'El plato cambió desde que se pidió quitarlo: pídelo de nuevo.'
    when v_req.kind = 'removal' and v_req.reason_code = 'customer_request'
         and public.order_kitchen_started(v_order) then
      'La cocina empezó mientras se pedía: ya no se devuelve por cambiar de idea. Si la falla es del restaurante, pídelo de nuevo con ese motivo.'
    when v_req.kind = 'removal' then public.order_removal_blocker(v_order)
  end;
  if v_problem is null and v_req.cash_session_id is not null then
    -- F-16c: el turno se bloquea, así un cierre de caja a la vez espera (y
    -- cash_close v2 lo bloquea antes de calcular lo esperado).
    select s.status into v_session from public.cash_sessions s where s.id = v_req.cash_session_id for update;
    if v_session is distinct from 'open' then
      v_problem := case
        when v_req.kind <> 'payment_fix' then
          'El turno de caja del que iba a salir el efectivo ya cerró: pide la devolución de nuevo desde un turno abierto.'
        -- D100: el turno del cobro en efectivo ya se contó: va con el contador.
        when v_req.cash_session_id is not distinct from v_order.cash_session_id then
          'El turno de caja del cobro ya cerró y su efectivo ya se contó: esta corrección va con el contador, como un ajuste en Contabilidad.'
        else 'El turno de caja de quien pidió la corrección ya cerró: pídela de nuevo desde un turno abierto.' end;
    end if;
  end if;
  if v_problem is not null then
    update public.refund_requests
       set status = 'vencida', decided_by = auth.uid(), decided_at = now(), decision_note = left(v_problem, c_note_max)
     where id = v_id;
    update public.orders set status = status where id = v_order.id;
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_problem);
  end if;

  -- D100 · corregir la forma de pago de un cobro (F-256): la base mira la
  -- factura en este momento y hace lo que dice la ley
  -- (order_payment_fix_apply). Si la factura está en camino al SRI o la
  -- factura nueva no sale, no cambia nada y la solicitud sigue pendiente.
  if v_req.kind = 'payment_fix' then
    begin
      v_fix := public.order_payment_fix_apply(v_order, v_req);
    exception when sqlstate 'P0001' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', sqlerrm);
    end;
    update public.refund_requests
       set status = 'autorizada', decided_by = auth.uid(), decided_at = now(), decision_note = v_note
     where id = v_id;
    -- G05b: sacar un cobro del efectivo cuenta en las alertas de quien lo pidió.
    if v_req.method = 'efectivo' then
      perform public.cash_alert_check(v_req.requested_by, 'voids');
    end if;
    perform public.log_audit('orders.payment_fixed', 'order', v_order.id::text,
      jsonb_build_object('request_id', v_id, 'requested_by', v_req.requested_by, 'reason', v_req.note,
                         'total', v_order.total, 'cash_session_id', v_req.cash_session_id) || v_fix);
    return jsonb_build_object('ok', true, 'approved', true, 'order_id', v_order.id, 'fixed', true) || v_fix;
  end if;

  -- F-30 · revertir un cobro: el pedido vuelve a «sin cobrar» y sigue.
  if v_req.kind = 'revert' then
    perform set_config('ojo.order_reason', v_req.reason_code, true);
    perform set_config('ojo.order_reason_note', coalesce(v_req.note, ''), true);
    update public.orders set payment_status = 'pendiente' where id = v_order.id and payment_status = 'pagada';
    perform set_config('ojo.order_reason', '', true);
    perform set_config('ojo.order_reason_note', '', true);
    update public.refund_requests
       set status = 'autorizada', decided_by = auth.uid(), decided_at = now(), decision_note = v_note
     where id = v_id;
    if v_order.payment_method = 'efectivo' then
      perform public.cash_alert_check(v_req.requested_by, 'voids');
    end if;
    perform public.log_audit('orders.payment_reverted', 'order', v_order.id::text,
      jsonb_build_object('reason_code', v_req.reason_code, 'reason', v_req.note, 'request_id', v_id,
                         'requested_by', v_req.requested_by, 'total', v_order.total,
                         'payment_method', v_order.payment_method));
    return jsonb_build_object('ok', true, 'approved', true, 'order_id', v_order.id, 'reverted', true);
  end if;

  -- P6a · quitar un plato: el pedido sigue, baja su total y se devuelve lo
  -- del plato (en efectivo, del turno que se fijó al pedirlo).
  if v_req.kind = 'removal' then
    v_removed := public.order_remove_item(v_order, v_req);
    v_refund := public.order_refund_execute(v_order, v_req);
    update public.refund_requests
       set status = 'autorizada', decided_by = auth.uid(), decided_at = now(), decision_note = v_note,
           refund_id = (v_refund->>'refund_id')::uuid
     where id = v_id;
    if v_order.payment_method = 'efectivo' then
      perform public.cash_alert_check(v_req.requested_by, 'voids');
    end if;
    perform public.log_audit('orders.item_removed', 'order', v_order.id::text,
      jsonb_build_object('reason_code', v_req.reason_code, 'reason', v_req.note, 'request_id', v_id,
                         'requested_by', v_req.requested_by, 'item_id', v_req.order_item_id,
                         'quantity', v_req.quantity, 'amount', v_req.amount,
                         'waste', coalesce((v_removed->>'waste')::boolean, false),
                         'payment_method', v_order.payment_method));
    return jsonb_build_object('ok', true, 'approved', true, 'order_id', v_order.id, 'removed', true,
      'amount', v_req.amount, 'waste', coalesce((v_removed->>'waste')::boolean, false),
      'cash_movement', coalesce((v_refund->>'cash_movement')::boolean, false));
  end if;

  v_refund := public.order_refund_execute(v_order, v_req);
  if v_req.kind = 'void' then
    v_waste := public.order_void_waste(v_order, v_req.reason_code);
  end if;
  -- El motivo llega a los eventos por log_order_event v4 (solo las RPC lo ponen).
  perform set_config('ojo.order_reason', v_req.reason_code, true);
  perform set_config('ojo.order_reason_note', coalesce(v_req.note, ''), true);
  update public.orders
     set status = 'cancelada', cancel_kind = v_req.kind, cancel_reason_code = v_req.reason_code,
         cancelled_by = auth.uid(), payment_status = 'reembolsada',
         stock_restored_at = case when v_req.kind = 'void' and stock_consumed is not null
                                  then coalesce(stock_restored_at, now()) else stock_restored_at end
   where id = v_order.id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  update public.refund_requests
     set status = 'autorizada', decided_by = auth.uid(), decided_at = now(), decision_note = v_note,
         refund_id = (v_refund->>'refund_id')::uuid
   where id = v_id;
  -- M3: la alerta de anulaciones es de quien pidió (entregó el dinero).
  perform public.cash_alert_check(v_req.requested_by, 'voids');
  perform public.log_audit(case v_req.kind when 'cancel' then 'orders.cancelled' else 'orders.voided' end,
    'order', v_order.id::text,
    jsonb_build_object('reason_code', v_req.reason_code, 'reason', v_req.note, 'request_id', v_id,
                       'requested_by', v_req.requested_by, 'refund', true, 'waste', v_waste,
                       'from_status', v_order.status, 'total', v_order.total,
                       'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'approved', true, 'order_id', v_order.id, 'refunded', true,
    'waste', v_waste, 'cash_movement', coalesce((v_refund->>'cash_movement')::boolean, false));
end $$;
revoke all on function public.decide_refund(jsonb) from public, anon, authenticated;
grant execute on function public.decide_refund(jsonb) to authenticated;
comment on function public.decide_refund(jsonb) is
  'P4b/P4c (R3, F-30): un gerente autoriza (con su contraseña y payments.refund; si la cocina empezó, también orders.adjust) o rechaza con motivo lo pedido: una devolución (cancel o void), revertir un cobro (revert) o, desde D100 (F-256), corregir la forma de pago (payment_fix, con order_payment_fix_apply: lo que dice la ley según la factura; si la factura está en camino al SRI o la nueva no sale, no cambia nada y la solicitud sigue pendiente). Quien pidió puede retirarlo, nunca autorizarlo (salvo el dueño). Si ya no vale, queda vencido. Desde D61, una devolución o un plato quitado por «Error al registrar el pedido» (entry_error) con la cocina empezada lo autoriza solo el dueño, y lo descontado vuelve sin merma.';

-- ---------------------------------------------------------------------
-- 7) log_order_event v4: el motivo en el evento de la forma de pago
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
      -- D100: corregir la forma de pago guarda el motivo y la nota de quien
      -- lo pidió, después de «X → Y» (cash_voids busca «efectivo →» al inicio).
      insert into public.order_events (order_id, actor, event, payment_method, total, cash_session_id,
        reason_code, note)
      values (new.id, auth.uid(), 'metodo', new.payment_method::text, new.total,
        coalesce(new.cash_session_id, old.cash_session_id), v_reason,
        left(coalesce(old.payment_method::text, '-') || ' → ' || coalesce(new.payment_method::text, '-')
             || case when v_reason is not null and v_note is not null then ' · ' || v_note else '' end, 300));
    end if;
  end if;
  return null;
end $$;
revoke all on function public.log_order_event() from public, anon, authenticated;
comment on function public.log_order_event() is
  'Trigger de orders: deja en order_events la creación y cada cambio de estado, de cobro y de forma de pago, con el turno de caja y, si una RPC lo puso (ojo.order_reason), el motivo y su nota; desde D100 también en el de la forma de pago, después de «X → Y».';

-- ---------------------------------------------------------------------
-- 8) order_refund_request v4: la forma pedida, para la tarjeta
-- ---------------------------------------------------------------------
create or replace function public.order_refund_request(o public.orders)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object('id', r.id, 'kind', r.kind, 'reason_code', r.reason_code,
           'note', case when public.is_admin() or public.has_permission('payments.refund', x.branch_id)
                        then r.note end,
           'requested_by', nullif(btrim(pr.full_name), ''),
           'requested_at', r.requested_at, 'mine', r.requested_by = auth.uid(),
           -- P6a: qué plato y cuántos (sin montos, como lo demás).
           'item', case when r.kind = 'removal'
                        then jsonb_build_object('name', oi.name, 'quantity', r.quantity) end,
           -- D100: la forma de pago a la que se pidió corregir el cobro.
           'new_method', case when r.kind = 'payment_fix' then r.new_method end)
    from public.refund_requests r
    join public.orders x on x.id = r.order_id
    left join public.profiles pr on pr.id = r.requested_by
    left join public.order_items oi on oi.id = r.order_item_id
   where r.order_id = o.id and r.status = 'pendiente'
     and public.order_in_my_tenant(x.id)
     and (public.is_admin() or public.has_permission('orders.view', x.branch_id))
   limit 1;
$$;
revoke all on function public.order_refund_request(public.orders) from public, anon, authenticated;
grant execute on function public.order_refund_request(public.orders) to authenticated;
comment on function public.order_refund_request(public.orders) is
  'P4b: la devolución pedida y pendiente de un pedido (sin montos), para la tarjeta; solo al personal. Desde D100, en una corrección de la forma de pago, también la forma pedida (new_method).';

-- ---------------------------------------------------------------------
-- 9) cash_voids v6: la forma de pago corregida, a nombre de quien la pidió
-- ---------------------------------------------------------------------
create or replace function public.cash_voids(p_since timestamptz)
returns table (at timestamptz, kind text, order_id uuid, person uuid, total numeric,
               branch_id uuid, cash_session_id uuid, note text)
language sql stable security definer
set search_path = public
as $$
  select e.at,
         case when e.event = 'estado' then 'cancelado'
              when e.event = 'pago' and e.to_payment = 'reembolsada' then 'reembolsado'
              when e.event = 'pago' then 'cobro_revertido'
              when e.event = 'eliminado' then 'eliminado'
              else 'cambio_de_pago' end,
         e.order_id,
         case when e.event = 'pago' and e.to_payment = 'reembolsada'
              then coalesce((select r.requested_by from public.order_refunds r
                              where r.order_id = e.order_id
                              order by r.created_at desc limit 1), e.actor)
              when e.event = 'pago'
              then coalesce((select q.requested_by from public.refund_requests q
                              where q.order_id = e.order_id and q.kind = 'revert' and q.status = 'autorizada'
                              order by q.decided_at desc limit 1), e.actor)
              -- D100: la forma de pago corregida en dos pasos es de quien la
              -- pidió (entregó el efectivo), como el cobro revertido.
              when e.event = 'metodo'
              then coalesce((select q.requested_by from public.refund_requests q
                              where q.order_id = e.order_id and q.kind = 'payment_fix' and q.status = 'autorizada'
                                and q.decided_at = e.at
                              limit 1), e.actor)
              else e.actor end,
         coalesce(e.total, o.total),
         o.branch_id, coalesce(e.cash_session_id, o.cash_session_id), e.note
    from public.order_events e
    left join public.orders o on o.id = e.order_id
   where e.at >= p_since and e.actor is not null
     and ((e.event = 'estado' and e.to_status = 'cancelada'
           and coalesce(e.payment_method, o.payment_method::text) = 'efectivo'
           and not exists (select 1 from public.order_events r
                            where r.order_id = e.order_id and r.event = 'pago'
                              and r.to_payment = 'reembolsada' and r.at = e.at))
       or (e.event = 'pago' and e.to_payment = 'reembolsada'
           and coalesce(e.payment_method, o.payment_method::text) = 'efectivo')
       or (e.event = 'pago' and e.from_payment = 'pagada' and e.to_payment = 'pendiente'
           and coalesce(e.payment_method, o.payment_method::text) = 'efectivo')
       or (e.event = 'eliminado' and e.payment_method = 'efectivo')
       or (e.event = 'metodo' and e.note like 'efectivo →%'))
  union all
  select m.created_at, 'devolucion_caja', null, m.created_by, m.amount, s.branch_id, m.session_id, m.reason
    from public.cash_movements m join public.cash_sessions s on s.id = m.session_id
   where m.created_at >= p_since and m.kind = 'refund' and m.rejected_at is null
     and not exists (select 1 from public.order_refunds r where r.cash_movement_id = m.id)
  union all
  -- P6a: lo devuelto en efectivo al quitar un plato, a nombre de quien lo
  -- pidió (lo entregó), en el turno del que salió.
  select r.created_at, 'plato_quitado', r.order_id, r.requested_by, r.amount, o.branch_id,
         coalesce(m.session_id, r.cash_session_id), r.note
    from public.order_refunds r
    join public.orders o on o.id = r.order_id
    left join public.cash_movements m on m.id = r.cash_movement_id
   where r.created_at >= p_since and r.kind = 'partial' and r.method = 'efectivo';
$$;
revoke all on function public.cash_voids(timestamptz) from public, anon, authenticated;
comment on function public.cash_voids(timestamptz) is
  'G05b: lo que sacó efectivo de la caja desde una fecha (cancelado o reembolsado en efectivo, cobro revertido, cambio de forma de pago desde efectivo, pedido eliminado, devoluciones de caja y platos quitados), a nombre de quien lo pidió. Desde D100 la forma de pago corregida en dos pasos es de quien la pidió. Interna.';

-- ---------------------------------------------------------------------
-- 10) prepare_invoice v11: las formas de pago con los ayudantes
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
  -- 6.1 B: las formas de pago de la factura (D100: las arma sri_invoice_payments).
  v_pays     jsonb;
  v_single   text;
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
  -- D100: la factura de venta (01); la nota de crédito de una factura
  -- reemplazada al corregir la forma de pago conserva el pedido.
  if exists (select 1 from public.electronic_invoices where order_id = p_order and doc_type = '01') then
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
  -- D100: la regla vive en sri_payment_code (la usa también corregir el cobro).
  v_payment := public.sri_payment_code(v_order.id, v_order.payment_method::text, v_cfg.card_payment_code);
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
  -- F-136: la propina de la factura es el servicio que lleva el pedido.
  v_tip := v_order.service_charge;

  -- Consumidor final: tope del importe total (docs/22 §2.4).
  if v_type = '07' and v_subtotal + v_taxsum + v_tip > v_cfg.final_consumer_cap then
    raise exception 'A consumidor final se factura hasta % dólares: pide los datos del comprador.',
      v_cfg.final_consumer_cap using errcode = 'P0001';
  end if;

  -- 6.1 B: lo pagado por el anticipo de la reserva, con la forma de sus
  -- pagos verificados (en proporción), y el resto con la del cobro.
  -- D100: lo arma sri_invoice_payments (la usa también corregir el cobro).
  select x.payment_code, x.payments into v_single, v_pays
    from public.sri_invoice_payments(p_order, v_payment, v_subtotal + v_taxsum + v_tip,
                                     v_cfg.card_payment_code) x;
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
revoke all on function public.prepare_invoice(uuid) from public, anon, authenticated;
grant execute on function public.prepare_invoice(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 11) issue_credit_note v5: la nota de una factura reemplazada
-- ---------------------------------------------------------------------
create or replace function public.issue_credit_note(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_request  uuid := public.try_uuid(p->>'request_id');
  v_invoice  uuid := public.try_uuid(p->>'invoice_id');
  -- El motivo va en una sola línea (el XSD no admite saltos).
  v_reason   text := nullif(btrim(regexp_replace(coalesce(p->>'reason', ''), '\s+', ' ', 'g')), '');
  v_req      public.credit_note_requests%rowtype;
  v_inv      public.electronic_invoices%rowtype;
  v_point    public.sri_emission_points%rowtype;
  v_today    date := (now() at time zone 'America/Guayaquil')::date;
  v_issuer   jsonb;
  v_key48    text;
  v_key      text;
  v_id       uuid;
  v_number   text;
  v_l        record;
  v_want     numeric;
  v_base     numeric;
  v_tax      numeric;
  v_n        int := 0;
  v_lines    jsonb := '[]'::jsonb;
  v_subtotal numeric := 0;
  v_taxsum   numeric := 0;
  v_rates    jsonb := '{}'::jsonb;
begin
  -- 3.2: también quien puede enviar al SRI (invoices.send y no cobra en caja).
  if not public.invoice_send_allowed() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño o quien envía facturas al SRI emite notas de crédito.');
  end if;
  if not public.is_module_enabled('module_facturacion') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'La facturación electrónica está apagada (Configuración → Módulos).');
  end if;
  if v_reason is null or char_length(v_reason) not between 3 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe el motivo de la nota de crédito (de 3 a 300 caracteres).');
  end if;
  -- P6b: por solicitud (lo normal: un plato quitado o el pedido cancelado);
  -- sin ella, por factura y por todo lo que quede, y solo el dueño (F-168,
  -- D-g: el personal emite las que piden los pedidos).
  if v_request is null and not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Sin una solicitud (un plato quitado o un pedido cancelado), la nota de crédito la emite el dueño.');
  end if;
  if v_request is not null then
    select * into v_req from public.credit_note_requests
     where id = v_request and tenant_id = public.current_tenant_id()
     for update;
    if not found or v_req.status <> 'pendiente' then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa solicitud ya no está abierta.');
    end if;
    v_invoice := v_req.invoice_id;
  end if;
  select * into v_inv from public.electronic_invoices
   where id = v_invoice and doc_type = '01' and tenant_id = public.current_tenant_id()
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa factura no existe.');
  end if;
  if v_inv.buyer_id_type = '07' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Una factura a consumidor final no admite nota de crédito desde 2026 (SRI).');
  end if;
  if v_inv.status <> 'autorizada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La nota de crédito modifica una factura autorizada: primero envía la factura al SRI.');
  end if;

  -- Qué se acredita, línea por línea de la factura: lo que pide la solicitud
  -- o todo lo que queda sin acreditar (las notas no anuladas ni rechazadas).
  for v_l in
    with credited as (
      select l.modifies_line_no as line_no, sum(l.quantity) as qty,
             sum(l.tax_base) as base, sum(l.tax_value) as tax
        from public.electronic_invoice_lines l
        join public.electronic_invoices n on n.id = l.invoice_id
       where n.modifies_invoice_id = v_inv.id and n.doc_type = '04'
         and n.status not in ('no_autorizada', 'anulada')
       group by l.modifies_line_no)
    select il.line_no, il.main_code, il.description, il.quantity, il.unit_price, il.tax_code,
           il.rate_code, il.rate, il.tax_base, il.tax_value, il.order_item_id,
           coalesce(c.qty, 0) as c_qty, coalesce(c.base, 0) as c_base, coalesce(c.tax, 0) as c_tax
      from public.electronic_invoice_lines il
      left join credited c on c.line_no = il.line_no
     where il.invoice_id = v_inv.id
     order by il.line_no
  loop
    if v_req.lines is not null then
      select sum(public.try_numeric(x->>'quantity')) into v_want
        from jsonb_array_elements(v_req.lines) x
       where v_l.order_item_id is not null and public.try_uuid(x->>'order_item_id') = v_l.order_item_id;
      continue when coalesce(v_want, 0) <= 0;
      if v_want > v_l.quantity - v_l.c_qty then
        return jsonb_build_object('ok', false, 'error', 'invalid_state',
          'message', 'Ese plato ya tiene su nota de crédito: no queda qué acreditar en esa línea.');
      end if;
    else
      v_want := v_l.quantity - v_l.c_qty;
      continue when v_want <= 0;
    end if;
    -- Lo último que queda de una línea va exacto (sin sumar redondeos).
    if v_want = v_l.quantity - v_l.c_qty then
      v_base := v_l.tax_base - v_l.c_base;
      v_tax := v_l.tax_value - v_l.c_tax;
    else
      v_base := round(v_want * v_l.unit_price, 2);
      v_tax := round(v_base * v_l.rate / 100, 2);
    end if;
    v_n := v_n + 1;
    v_lines := v_lines || jsonb_build_object('n', v_n, 'line_no', v_l.line_no, 'order_item_id', v_l.order_item_id,
      'main_code', v_l.main_code, 'description', v_l.description, 'quantity', v_want,
      'unit_price', v_l.unit_price, 'tax_code', v_l.tax_code, 'rate_code', v_l.rate_code, 'rate', v_l.rate,
      'base', v_base, 'tax', v_tax);
    v_subtotal := v_subtotal + v_base;
    v_taxsum := v_taxsum + v_tax;
    v_rates := jsonb_set(v_rates, array[v_l.rate_code], jsonb_build_object(
      'code', v_l.rate_code, 'rate', v_l.rate,
      'base', coalesce((v_rates->v_l.rate_code->>'base')::numeric, 0) + v_base,
      'value', coalesce((v_rates->v_l.rate_code->>'value')::numeric, 0) + v_tax));
  end loop;
  if v_req.lines is not null and v_n = 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La factura no tiene la línea de ese plato: emite la nota por factura desde la lista.');
  end if;
  if v_n = 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa factura ya está acreditada por completo: no queda qué devolver.');
  end if;

  -- La numeración 04 de la misma caja y del mismo ambiente, sin huecos.
  select np.* into v_point
    from public.sri_emission_points fp
    join public.sri_emission_points np
      on np.cash_register_id = fp.cash_register_id and np.environment = fp.environment and np.doc_type = '04'
   where fp.id = v_inv.emission_point_id
     for update of np;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'La caja de esa factura no tiene numeración de notas de crédito (Configuración → Facturación).');
  end if;
  v_issuer := public.sri_issuer_snapshot(v_inv.legal_entity_id, v_point.establishment_id);
  if v_issuer is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Completa los datos del emisor en Configuración → Facturación.');
  end if;

  v_key48 := to_char(v_today, 'DDMMYYYY') || '04' || (v_issuer->>'ruc') || v_inv.environment::text
          || v_inv.establishment_code || v_point.code || lpad(v_point.next_sequential::text, 9, '0')
          || lpad(floor(random() * 100000000)::bigint::text, 8, '0') || '1';
  v_key := v_key48 || public.sri_access_key_check_digit(v_key48)::text;
  update public.sri_emission_points set next_sequential = next_sequential + 1 where id = v_point.id;
  v_number := v_inv.establishment_code || '-' || v_point.code || '-' || lpad(v_point.next_sequential::text, 9, '0');

  insert into public.electronic_invoices (
    order_id, customer_id, legal_entity_id, emission_point_id, environment, doc_type,
    establishment_code, emission_point_code, sequential, access_key, issue_date, issuer,
    buyer_id_type, buyer_id, buyer_name, buyer_address, buyer_email,
    subtotal, total_discount, tax_total, tip, total, payment_code, totals_by_rate,
    keep_until, created_by, modifies_invoice_id, modified_number, modified_issue_date, reason)
  values (
    -- D100: la nota de una factura reemplazada al corregir la forma de pago
    -- (ya sin pedido) conserva el pedido.
    coalesce(v_inv.order_id, v_inv.replaced_order_id), v_inv.customer_id, v_inv.legal_entity_id, v_point.id,
    v_inv.environment, '04',
    v_inv.establishment_code, v_point.code, v_point.next_sequential, v_key, v_today, v_issuer,
    v_inv.buyer_id_type, v_inv.buyer_id, v_inv.buyer_name, v_inv.buyer_address, v_inv.buyer_email,
    v_subtotal, 0, v_taxsum, 0, v_subtotal + v_taxsum, v_inv.payment_code,
    (select coalesce(jsonb_agg(value order by key), '[]'::jsonb) from jsonb_each(v_rates)),
    case when v_inv.environment = 2 then v_today + interval '7 years' end, auth.uid(),
    v_inv.id,
    v_inv.establishment_code || '-' || v_inv.emission_point_code || '-' || lpad(v_inv.sequential::text, 9, '0'),
    v_inv.issue_date, v_reason)
  returning id into v_id;
  insert into public.electronic_invoice_lines (invoice_id, line_no, main_code, description, quantity,
    unit_price, discount, subtotal, tax_code, rate_code, rate, tax_base, tax_value, order_item_id, modifies_line_no)
  select v_id, (x->>'n')::int, x->>'main_code', x->>'description', (x->>'quantity')::numeric,
         (x->>'unit_price')::numeric, 0, (x->>'base')::numeric, x->>'tax_code', x->>'rate_code',
         (x->>'rate')::numeric, (x->>'base')::numeric, (x->>'tax')::numeric,
         public.try_uuid(x->>'order_item_id'), (x->>'line_no')::int
    from jsonb_array_elements(v_lines) x;

  -- La solicitud queda emitida; una nota por todo lo que quedaba cierra
  -- también las demás solicitudes abiertas de la factura.
  update public.credit_note_requests
     set status = 'emitida', credit_note_id = v_id, decided_at = now(), decided_by = auth.uid()
   where status = 'pendiente'
     and (id = v_req.id or (v_req.lines is null and invoice_id = v_inv.id));
  perform public.log_audit('sri.credit_note_prepared', 'electronic_invoice', v_id::text,
    jsonb_build_object('number', v_number, 'modifies', v_inv.id, 'environment', v_inv.environment,
                       'total', v_subtotal + v_taxsum, 'partial', v_req.lines is not null));
  -- 3.2: sale al SRI en el acto, como la factura del cobro; si pg_net o Vault
  -- fallan, el reloj de respaldo la manda en menos de un minuto.
  begin
    perform public.sri_dispatch_now(v_id);
  exception when others then
    raise warning 'envío inmediato de la nota de crédito % falló: % / %', v_id, sqlstate, sqlerrm;
  end;
  return jsonb_build_object('ok', true, 'invoice_id', v_id, 'access_key', v_key, 'number', v_number,
    'total', v_subtotal + v_taxsum);
end $$;
revoke all on function public.issue_credit_note(jsonb) from public, anon, authenticated;
grant execute on function public.issue_credit_note(jsonb) to authenticated;
comment on function public.issue_credit_note(jsonb) is
  'H27/3.2/P6b: emite una nota de crédito de una factura autorizada con datos: por solicitud (request_id; un plato quitado acredita solo sus líneas) o, solo el dueño (F-168, D-g), por factura (invoice_id; todo lo que queda). Varias por factura, sin pasar su total (trg_credit_note_sum_guard). Sale al SRI en el acto. Desde D100, la nota de una factura reemplazada al corregir la forma de pago conserva el pedido (replaced_order_id).';
