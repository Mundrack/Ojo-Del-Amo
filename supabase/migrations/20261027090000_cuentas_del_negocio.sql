-- =====================================================================
-- La cuenta de una reserva de otro negocio no existe para quien llama
-- (B9.1 del plan de cierre, F-37, segunda tanda).
--
-- Después de la primera tanda (20261027080000, las RPC que reciben un
-- pedido), se revisaron las que reciben un plato, una cuenta o una reserva:
-- las de reservas ya filtran por reservations.tenant_id, salvo
-- add_order_items (agregar platos a una cuenta), que leía la cuenta y su
-- reserva por id. Ahora responde not_found antes de cualquier cambio. CREATE
-- OR REPLACE conserva sus permisos (se repiten tal cual).
--
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.add_order_items(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_account public.reservation_accounts%rowtype;
  v_res     public.reservations%rowtype;
  v_order   public.orders%rowtype;
  v_p       jsonb;
  v_r       jsonb;
  v_allergy text;
begin
  if not (public.is_admin() or public.has_permission('orders.create')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal agrega platos.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' or jsonb_typeof(p->'items') is distinct from 'array'
     or jsonb_array_length(p->'items') = 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige al menos un plato.');
  end if;
  select * into v_account from public.reservation_accounts where id = public.try_uuid(p->>'account_id');
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta no existe.');
  end if;
  select * into v_res from public.reservations where id = v_account.reservation_id for update;
  -- F-37 (B9.1): la cuenta de una reserva de otro negocio no existe para quien llama.
  if v_res.tenant_id is distinct from public.current_tenant_id() then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta no existe.');
  end if;
  if v_res.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa reserva está cancelada.');
  end if;
  if not public.is_admin() and not public.has_permission('orders.create', v_res.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar pedidos en esa sucursal.');
  end if;
  select * into v_order from public.orders where reservation_account_id = v_account.id;
  if found and (v_order.status = 'cancelada' or v_order.payment_status <> 'pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'A esta cuenta ya no se le pueden agregar platos: está cobrada o cancelada.');
  end if;
  -- Revisión de B (#4): una reserva que se cerró porque sus cuentas pagaron
  -- vuelve a abrirse si alguien de una cuenta sin cobrar pide algo más.
  if v_res.status = 'cerrada' then
    update public.reservations set status = 'abierta', closed_at = null, updated_at = now()
     where id = v_res.id;
  end if;
  if v_order.id is not null then
    v_p := jsonb_build_object('customer_name', v_order.customer_name, 'customer_phone', v_order.customer_phone,
      'order_type', 'reserva', 'payment_method', v_order.payment_method,
      'reservation_at', v_order.reservation_at, 'people_count', v_order.people_count,
      'branch_id', v_order.branch_id, 'billing_type', v_order.billing_type,
      'billing_id', v_order.billing_id, 'billing_name', v_order.billing_name,
      'billing_email', v_order.billing_email, 'billing_address', v_order.billing_address,
      'health_consent', p->'health_consent');
    perform set_config('ojo.append_order', v_order.id::text, true);
  else
    -- Revisión de B (#1): la cuenta nueva lleva las alergias del grupo, con el
    -- permiso de salud que se dio al reservar.
    select o.allergy_notes into v_allergy
      from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
     where a.reservation_id = v_res.id and o.allergy_notes is not null and o.health_consent_at is not null
     order by o.created_at limit 1;
    v_p := jsonb_build_object('customer_name', case
             when (select count(*) from public.reservation_accounts x where x.reservation_id = v_res.id) = 1
             then v_res.holder_name else v_account.name end,
      'customer_phone', v_res.holder_phone, 'order_type', 'reserva', 'payment_method', 'transferencia',
      'reservation_at', v_res.reserved_at, 'people_count', v_res.people_count, 'branch_id', v_res.branch_id,
      'billing_type', 'consumidor_final', 'allergy_notes', v_allergy,
      'health_consent', coalesce(p->>'health_consent', '') = 'true' or v_allergy is not null);
    perform set_config('ojo.reservation_account', v_account.id::text, true);
  end if;
  v_r := public.create_order(v_p, p->'items');
  perform set_config('ojo.append_order', '', true);
  perform set_config('ojo.reservation_account', '', true);
  if coalesce(v_r->>'ok', 'false') = 'true' then
    perform public.log_audit('reservation.items_added', 'reservation', v_res.id::text,
      jsonb_build_object('account', v_account.name, 'order_id', v_r->>'order_id', 'added', v_r->'added'));
  end if;
  return v_r;
end $$;
revoke all on function public.add_order_items(jsonb) from public, anon;
grant execute on function public.add_order_items(jsonb) to authenticated;
