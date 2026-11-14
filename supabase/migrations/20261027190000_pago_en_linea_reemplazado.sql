-- =====================================================================
-- El pago con tarjeta en línea de un intento reemplazado (B9.3 del plan de
-- cierre, auditoría final parte 2: dinero; F-131).
--
-- PayPhone (3b) está listo y apagado. Si el cliente abría el pago dos veces
-- (el del pedido y «Pagar con tarjeta» del seguimiento), el primer intento
-- quedaba «reemplazado»; si igual lo pagaba, online_payment_confirm lo
-- ignoraba (repeated) sin pedir la anulación: la tarjeta quedaba cobrada y
-- el pedido sin cobrar. v2: si el pedido sigue sin cobrar, vale ese intento;
-- si no, needs_reverse (la Edge Function lo anula). Y bloquea el pedido
-- antes que el pago, como online_payment_prepare.
--
-- CREATE OR REPLACE conserva los permisos (se repiten tal cual).
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.online_payment_confirm(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_approved constant int := 3;
  c_ref_max  constant int := 120;
  v_tx     text := left(btrim(coalesce(p->>'client_tx_id', '')), 50);
  v_pay    public.online_payments%rowtype;
  v_status int := public.try_int(p->>'status_code');
  v_amount int := public.try_int(p->>'amount');
  v_ptx    bigint := case when p->>'transaction_id' ~ '^[0-9]{1,18}$' then (p->>'transaction_id')::bigint end;
  v_auth   text := left(nullif(btrim(coalesce(p->>'authorization_code', '')), ''), 40);
  v_brand  text := left(nullif(btrim(coalesce(p->>'card_brand', '')), ''), 40);
  v_type   text := left(nullif(btrim(coalesce(p->>'card_type', '')), ''), 40);
  v_last   text := case when p->>'last_digits' ~ '^[0-9]{2,4}$' then p->>'last_digits' end;
begin
  -- F-131 (B9.3): primero el pedido y después el pago, como
  -- online_payment_prepare (antes, al revés: podían esperarse uno al otro).
  perform 1 from public.orders
   where id = (select order_id from public.online_payments where client_tx_id = v_tx)
     for update;
  select * into v_pay from public.online_payments where client_tx_id = v_tx for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'No encontramos ese pago.');
  end if;
  -- F-131: un intento «reemplazado» (el cliente abrió el pago otra vez) que
  -- PayPhone aprobó igual ya cobró la tarjeta. Si el pedido sigue sin cobrar,
  -- vale este intento y los otros abiertos quedan reemplazados; si no, se
  -- anula en PayPhone (needs_reverse). Lo demás ya se resolvió: idempotente.
  if v_pay.status = 'reemplazado' and v_status = c_approved then
    if exists (select 1 from public.orders where id = v_pay.order_id
                and payment_status = 'pendiente' and status <> 'cancelada') then
      update public.online_payments
         set status = 'reemplazado', message = 'Se aprobó otro intento de pago.'
       where order_id = v_pay.order_id and id <> v_pay.id and status = 'preparado';
    else
      update public.online_payments
         set status = 'error', provider_tx_id = v_ptx, confirmed_at = now(),
             message = 'Este intento se había reemplazado y el pedido ya no se cobraba: se anula el pago.'
       where id = v_pay.id;
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'needs_reverse', true,
        'order_id', v_pay.order_id, 'message', 'Este pago ya no hacía falta: lo anulamos.');
    end if;
  elsif v_pay.status <> 'preparado' then
    return jsonb_build_object('ok', v_pay.status = 'aprobado', 'status', v_pay.status,
      'order_id', v_pay.order_id, 'repeated', true);
  end if;
  if v_status is distinct from c_approved then
    update public.online_payments
       set status = 'cancelado', provider_tx_id = v_ptx, confirmed_at = now(),
           message = left(coalesce(nullif(btrim(coalesce(p->>'message', '')), ''), 'El pago no se completó.'), 300)
     where id = v_pay.id;
    return jsonb_build_object('ok', false, 'error', 'payment_cancelled', 'status', 'cancelado',
      'order_id', v_pay.order_id, 'message', 'El pago no se completó. Puedes intentarlo otra vez.');
  end if;
  if v_amount is distinct from v_pay.amount_cents or upper(coalesce(p->>'currency', 'USD')) <> 'USD' then
    update public.online_payments
       set status = 'error', provider_tx_id = v_ptx, confirmed_at = now(),
           message = 'El monto aprobado no coincide con el del pedido: se anula el pago.'
     where id = v_pay.id;
    return jsonb_build_object('ok', false, 'error', 'amount_mismatch', 'needs_reverse', true,
      'order_id', v_pay.order_id, 'message', 'El monto del pago no coincide con el del pedido: lo anulamos.');
  end if;
  update public.online_payments
     set status = 'aprobado', provider_tx_id = v_ptx, authorization_code = v_auth,
         card_brand = v_brand, card_type = v_type, last_digits = v_last, confirmed_at = now(), message = null
   where id = v_pay.id;
  if not public.order_mark_paid(v_pay.order_id, 'tarjeta',
       left(concat_ws(' · ', 'PayPhone ' || v_ptx, 'aut. ' || v_auth, v_brand, '••' || v_last), c_ref_max)) then
    update public.online_payments
       set status = 'error', message = 'El pedido ya no se podía cobrar (se canceló): se anula el pago.'
     where id = v_pay.id;
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'needs_reverse', true,
      'order_id', v_pay.order_id, 'message', 'Tu pedido se canceló mientras pagabas: anulamos el pago.');
  end if;
  return jsonb_build_object('ok', true, 'status', 'aprobado', 'order_id', v_pay.order_id);
end $$;
revoke all on function public.online_payment_confirm(jsonb) from public, anon, authenticated;
grant execute on function public.online_payment_confirm(jsonb) to service_role;
comment on function public.online_payment_confirm(jsonb) is
  '3b: registra la confirmación de PayPhone de un intento (aprobado con el monto exacto → el pedido queda cobrado con order_mark_paid; cancelado; o needs_reverse si el monto no cuadra o el pedido ya no se cobra). Idempotente. Desde B9.3 (F-131), un intento reemplazado que llega aprobado vale si el pedido sigue sin cobrar (los otros abiertos quedan reemplazados) y, si no, responde needs_reverse; bloquea el pedido antes que el pago, como online_payment_prepare. Solo service_role.';
