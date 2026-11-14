-- =====================================================================
-- 6.4 · El comprobante de la transferencia, después (B6.1 del plan de
-- cierre, 2026-10-24; Q-B6.1 y Q-B6.9 «sí tal cual»; cierra F-40).
--
-- Hasta hoy, la transferencia del público exigía la captura antes de crear
-- el pedido (receipt_required). Ahora:
--
-- 1. create_order v21 y create_reservation v2 crean el pedido (o la
--    reserva) por transferencia sin captura y le ponen un plazo
--    (receipt_deadline_at): 2 horas un pedido, 24 una reserva, de
--    Configuración → Datos (receipt_deadline_hours_order y _reservation).
-- 2. attach_order_receipt(p jsonb) liga la captura después, desde el
--    seguimiento: la llave es el id del pedido (como track_orders_v2), el
--    archivo debe existir en el bucket, ser de la última hora y no estar en
--    otro pedido; no pisa una captura ya subida ni un pago verificado y
--    cuenta los intentos (5 por hora por pedido). En la cuenta de una
--    reserva, la captura es la del anticipo (un pago por verificar).
-- 3. order_status_guard v4: sin captura, la cocina no empieza una
--    transferencia de la web ni la cuenta de una reserva de la web sin
--    anticipo (receipt_missing). Los pedidos del personal no la piden.
-- 4. cancel_expired_unpaid v6 anula al vencer el plazo (el stock vuelve
--    con el trigger de siempre) y conserva su lógica de reservas.
-- 5. cancel_order v5 (F-40): un pedido con captura sin verificar se cancela
--    sin cobrar solo con el motivo «No llegó el pago».
-- 6. track_orders_v2 v5 dice si el pedido ya tiene captura (sin la URL) y su
--    plazo.
--
-- La policy del bucket no cambia: la subida ya era anónima con nombre al
-- azar y el archivo solo vale cuando una RPC lo liga (docs/03).
-- Idempotente: columnas con if not exists y funciones con create or replace.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Los plazos
-- ---------------------------------------------------------------------
alter table public.orders add column if not exists receipt_deadline_at timestamptz;
comment on column public.orders.receipt_deadline_at is
  '6.4: hasta cuándo el público puede subir la captura de su transferencia (create_order). Al vencer sin captura, cancel_expired_unpaid anula el pedido.';
alter table public.reservations add column if not exists receipt_deadline_at timestamptz;
comment on column public.reservations.receipt_deadline_at is
  '6.4 (Q-B6.9): hasta cuándo el público puede subir la captura del anticipo (create_reservation). Al vencer sin pago, cancel_expired_unpaid anula la reserva.';

-- Horas del plazo, de Configuración → Datos (2 y 24 si no se cambió).
create or replace function public.receipt_deadline_hours(p_kind text)
returns int
language sql stable security definer
set search_path = public
as $$
  select coalesce(
    (select public.try_int(value #>> '{}') from public.app_settings
      where key = case when p_kind = 'reservation' then 'receipt_deadline_hours_reservation'
                       else 'receipt_deadline_hours_order' end),
    case when p_kind = 'reservation' then 24 else 2 end)
$$;
revoke all on function public.receipt_deadline_hours(text) from public, anon, authenticated;
comment on function public.receipt_deadline_hours(text) is
  '6.4: horas para subir la captura de la transferencia: ''order'' (2 por defecto) o ''reservation'' (24). Interna.';

-- El plazo efectivo de la captura de un pedido: el de su creación y, si se
-- reactivó después de anularse (F-83, «Deshacer»), otro plazo completo desde
-- ese cambio. Null si el pedido no tiene plazo (con captura o del personal).
create or replace function public.order_receipt_deadline(o public.orders)
returns timestamptz
language sql stable security definer
set search_path = public
as $$
  select case
           when o.receipt_deadline_at is null then null
           else greatest(o.receipt_deadline_at,
                         o.state_changed_at + make_interval(hours => public.receipt_deadline_hours(
                           case when o.order_type = 'reserva' then 'reservation' else 'order' end)))
         end
$$;
revoke all on function public.order_receipt_deadline(public.orders) from public, anon, authenticated;
comment on function public.order_receipt_deadline(public.orders) is
  '6.4 (F-83): hasta cuándo se puede subir la captura de un pedido: su plazo y, si se reactivó, otro plazo completo desde ese cambio (state_changed_at). La usan cancel_expired_unpaid y track_orders_v2. Interna.';

-- El plazo de la captura del anticipo de una reserva: el de su creación y,
-- si el personal rechazó una captura, otro plazo completo desde el rechazo
-- (revisión adversaria de B6.1, F-82: rechazar después del plazo anulaba la
-- reserva al instante con «no llegó a tiempo»). Null si nunca tuvo plazo ni
-- rechazo: entonces vale la regla de antes (24 horas antes de la fecha).
create or replace function public.reservation_receipt_deadline(p_reservation uuid)
returns timestamptz
language sql stable security definer
set search_path = public
as $$
  select greatest(
           r.receipt_deadline_at,
           (select max(p.verified_at) from public.reservation_payments p
             where p.reservation_id = r.id and p.status = 'rechazado')
             + make_interval(hours => public.receipt_deadline_hours('reservation')))
    from public.reservations r
   where r.id = p_reservation
$$;
revoke all on function public.reservation_receipt_deadline(uuid) from public, anon, authenticated;
comment on function public.reservation_receipt_deadline(uuid) is
  '6.4 (F-82): hasta cuándo se puede subir la captura del anticipo de una reserva: su plazo y, tras un rechazo, otro plazo completo desde el rechazo; null si no tuvo ninguno. La usan cancel_expired_unpaid y track_orders_v2. Interna.';

-- El anticipo que se espera de una reserva de la web: todo o la mitad de lo
-- que tienen sus cuentas sin cancelar (como create_reservation; F-84: el
-- seguimiento lo muestra antes de subir la captura).
create or replace function public.reservation_advance_expected(p_reservation uuid)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select case r.advance_plan
           when 'total' then t.total
           when 'mitad' then round(t.total / 2, 2)
           else 0
         end
    from public.reservations r
    cross join lateral (
      select coalesce(sum(o.total), 0)::numeric(12,2) as total
        from public.reservation_accounts a
        join public.orders o on o.reservation_account_id = a.id
       where a.reservation_id = r.id and o.status <> 'cancelada') t
   where r.id = p_reservation
$$;
revoke all on function public.reservation_advance_expected(uuid) from public, anon, authenticated;
comment on function public.reservation_advance_expected(uuid) is
  '6.4 (F-84): el anticipo de una reserva según su plan (todo o la mitad de lo que tienen sus cuentas sin cancelar). La usan attach_order_receipt y track_orders_v2. Interna.';

-- validate_app_setting v18: las dos claves del plazo.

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
  elsif p_key = 'receipt_deadline_hours_order' then
    -- 6.4 (B6.1): horas para subir la captura de una transferencia.
    if jsonb_typeof(p_value) = 'number' and public.try_int(v) between 1 and 12 then return null; end if;
    return 'El plazo para subir el comprobante de un pedido va de 1 a 12 horas.';
  elsif p_key = 'receipt_deadline_hours_reservation' then
    if jsonb_typeof(p_value) = 'number' and public.try_int(v) between 2 and 72 then return null; end if;
    return 'El plazo para subir el comprobante de una reserva va de 2 a 72 horas.';
  elsif p_key = 'reservation_specials_min_people' then
    -- 6.1: desde cuántas personas una reserva ve los especiales para reservas.
    if public.try_int(v) between 2 and 50 then return null; end if;
    return 'La reserva grande va de 2 a 50 personas.';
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
  elsif p_key = 'mkt_frequent_min_orders' then
    if public.try_int(v) between 2 and 50 then return null; end if;
    return 'El umbral de cliente frecuente (pedidos en el rango) va de 2 a 50.';
  elsif p_key = 'ai_weekly_budget_usd' then
    -- De 0 al máximo que fijó el dueño (ai_weekly_cap_max, docs/16 §11).
    if jsonb_typeof(p_value) = 'number'
       and public.try_numeric(v) between 0 and public.ai_weekly_cap_max() then
      return null;
    end if;
    return 'El tope semanal de la IA va de 0 a 1,50 dólares.';
  elsif p_key = 'ai_monthly_budget_usd' then
    -- Fila 1.8: de 0 al máximo que fijó el dueño (ai_monthly_cap_max, docs/16 §11).
    if jsonb_typeof(p_value) = 'number'
       and public.try_numeric(v) between 0 and public.ai_monthly_cap_max() then
      return null;
    end if;
    return 'El tope mensual de la IA va de 0 a 6 dólares.';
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
  elsif p_key = 'ai_notify_email' then
    -- Vacío = sin aviso. Un solo correo del equipo (D37: nada de listas).
    if p_value is null or jsonb_typeof(p_value) = 'null'
       or (jsonb_typeof(p_value) = 'string' and (v = '' or (char_length(v) <= 254 and v ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'))) then
      return null;
    end if;
    return 'El correo de avisos de la IA debe ser una dirección válida, o vacío para no avisar.';
  elsif p_key = 'order_sounds' then
    -- 6.8: {tones: {<evento>: <tono>}, voice: true|false}. Los eventos son los
    -- del seguimiento (SOUND_EVENTS de lib/order-sounds-pure.ts, que una
    -- prueba compara con esta lista); el tono es un id corto de la lista de
    -- fábrica, y uno que la web no conoce suena con el de fábrica.
    if jsonb_typeof(p_value) = 'object'
       and (p_value - array['tones', 'voice']) = '{}'::jsonb
       and (not p_value ? 'voice' or jsonb_typeof(p_value->'voice') = 'boolean')
       and (not p_value ? 'tones' or (
             jsonb_typeof(p_value->'tones') = 'object'
             and not exists (
               select 1 from jsonb_each(p_value->'tones') e
                where e.key not in ('preparing', 'on_the_way', 'ready_for_pickup', 'delivered', 'cancelled', 'paid')
                   or jsonb_typeof(e.value) <> 'string'
                   or (e.value #>> '{}') !~ '^[a-z_]{2,20}$'))) then
      return null;
    end if;
    return 'Los avisos del pedido llevan un tono de la lista por estado y la voz encendida o apagada.';
  elsif p_key = 'push_notifications' then
    -- 6.9: {enabled: true|false}. Se prende solo con las claves VAPID y el
    -- correo de privacidad del negocio (el contacto que VAPID da a los
    -- servicios de push). Solo la llama set_app_setting (security definer).
    if jsonb_typeof(p_value) = 'object' and (p_value - 'enabled') = '{}'::jsonb
       and jsonb_typeof(p_value->'enabled') = 'boolean' then
      if (p_value->>'enabled')::boolean
         and not (public.push_ready_for(public.current_tenant_id())->>'keys')::boolean then
        return 'Primero prepara los avisos (sus claves) en Configuración → Avisos.';
      end if;
      if (p_value->>'enabled')::boolean
         and not (public.push_ready_for(public.current_tenant_id())->>'contact')::boolean then
        return 'Falta el correo de privacidad del negocio (Configuración → Negocio): es el contacto que los avisos dan a Google, Apple y Mozilla.';
      end if;
      return null;
    end if;
    return 'Los avisos con el teléfono bloqueado llevan {enabled: true o false}.';
  end if;
  return 'Clave de configuración desconocida.';
end $$;

revoke all on function public.validate_app_setting(text, jsonb) from public, anon, authenticated;


-- ---------------------------------------------------------------------
-- 2) Sin captura no hay cocina
-- ---------------------------------------------------------------------
-- Una transferencia de la web sin su captura, o la cuenta de una reserva de
-- la web (todo o la mitad) sin un pago del anticipo por verificar ni
-- verificado (la cuenta nace con la forma de pago «pendiente»: se elige al
-- cobrarla). Lo cobrado y lo del personal no la piden. Corre con los permisos
-- de quien la llama (F-87): el panel solo ve las reservas que su RLS le deja
-- ver, y desde order_status_guard (security definer) las ve todas.
create or replace function public.order_receipt_missing(o public.orders)
returns boolean
language sql stable security invoker
set search_path = public
as $$
  select o.channel = 'web' and o.payment_status = 'pendiente'
     and case
           when o.reservation_account_id is null then
             o.payment_method = 'transferencia' and o.payment_receipt_url is null
           else exists (
             select 1 from public.reservation_accounts a
               join public.reservations r on r.id = a.reservation_id
              where a.id = o.reservation_account_id
                and r.channel = 'web' and r.advance_plan in ('total', 'mitad')
                and not exists (select 1 from public.reservation_payments p
                                 where p.reservation_id = r.id and p.status in ('por_verificar', 'verificado')))
         end
$$;
-- Campo calculado de orders (como order_can_undo): el panel lo pide para la
-- tarjeta («Esperando la captura») con la misma regla que la cocina. La fila
-- ya la filtra la RLS de orders; el público no la ve.
revoke all on function public.order_receipt_missing(public.orders) from public, anon;
grant execute on function public.order_receipt_missing(public.orders) to authenticated;
comment on function public.order_receipt_missing(public.orders) is
  '6.4: true si el pedido es una transferencia de la web sin cobrar y sin su captura (o la cuenta de una reserva de la web sin anticipo por verificar ni verificado). La usan order_status_guard (receipt_missing) y la tarjeta del panel (campo calculado receipt_missing).';

-- order_status_guard v4: el bloqueo, antes de mover el stock.

create or replace function public.order_status_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_ids   uuid[];
  v_needs numeric[];
  v_qty   numeric;
  v_name  text;
  v_r     jsonb;
  k       text;
  v       numeric;
  i       int;
  v_take  numeric;
  v_got   jsonb;
  v_short text;
begin
  if new.status = old.status then
    return new;
  end if;

  if old.status = 'cancelada' and new.status not in ('nueva', 'preparando') then
    raise exception 'Un pedido cancelado solo puede reactivarse como nuevo o en preparación.'
      using errcode = 'P0001';
  end if;

  -- 6.4 (B6.1): sin su captura, la cocina no empieza una transferencia de la
  -- web (ni la cuenta de una reserva de la web sin anticipo). Si el dinero
  -- llegó por otra vía, el personal lo cobra primero y entonces sí pasa.
  if new.status in ('preparando', 'motorizado', 'retirada', 'entregado')
     and old.status in ('nueva', 'cancelada')
     and public.order_receipt_missing(new) then
    if old.status = 'cancelada' then
      -- F-83: un cancelado no se cobra; se reactiva como «Nueva» con plazo nuevo.
      raise exception 'Este pedido se anuló sin la captura de la transferencia: reactívalo como «Nueva» para que el cliente la suba o para cobrarlo, y después pásalo a cocina.'
        using errcode = 'P0001', detail = 'receipt_missing';
    end if;
    raise exception 'Este pedido por transferencia todavía no tiene su comprobante: espera a que el cliente lo suba desde su seguimiento o, si el dinero ya llegó, cóbralo antes de pasarlo a cocina.'
      using errcode = 'P0001', detail = 'receipt_missing';
  end if;

  -- Cancelación: devolver lo descontado (si no se devolvió ya). Un insumo
  -- que ya no existe no tiene a dónde volver y se omite.
  if new.status = 'cancelada' then
    if new.stock_consumed is not null and new.stock_restored_at is null then
      for k, v in select key, (value #>> '{}')::numeric from jsonb_each(new.stock_consumed) loop
        if v > 0 then
          v_r := public.inventory_apply(k::uuid, 'devolucion', v, null, new.id, null, 'Pedido cancelado', now());
        end if;
      end loop;
      new.stock_restored_at := now();
    end if;
    return new;
  end if;

  -- Reactivación: volver a reservar lo que se había devuelto
  if old.status = 'cancelada'
     and new.stock_consumed is not null
     and new.stock_restored_at is not null then

    select array_agg(key::uuid order by key), array_agg((value #>> '{}')::numeric order by key)
      into v_ids, v_needs
    from jsonb_each(new.stock_consumed);

    perform 1 from public.inventory_items where id = any(v_ids) order by id for update;

    for i in 1 .. coalesce(array_length(v_ids, 1), 0) loop
      select quantity, name into v_qty, v_name from public.inventory_items where id = v_ids[i];
      if v_qty is not null and v_qty < v_needs[i] then
        raise exception 'No se puede reactivar el pedido: no alcanza el stock de % (hay %, se necesitan %).',
          v_name, v_qty, v_needs[i] using errcode = 'P0001';
      end if;
    end loop;

    for i in 1 .. coalesce(array_length(v_ids, 1), 0) loop
      if v_needs[i] > 0 then
        v_r := public.inventory_apply(v_ids[i], 'venta', -v_needs[i], null, new.id, null, 'Pedido reactivado', now());
        if coalesce(v_r->>'ok', 'false') <> 'true' and v_r->>'error' <> 'not_found' then
          raise exception '%', v_r->>'message' using errcode = 'P0001';
        end if;
      end if;
    end loop;
    new.stock_restored_at := null;
  end if;

  -- 4.4: una reserva descuenta sus ingredientes cuando la cocina la empieza
  -- (el día de la reserva), con los platos de ese momento. Si algo no
  -- alcanza, se descuenta lo que hay y queda anotado en el pedido: la
  -- cocina no se detiene (el inventario se corrige con un ajuste).
  if new.stock_deferred and new.stock_consumed is null
     and new.status in ('preparando', 'motorizado', 'retirada', 'entregado') then
    select array_agg(x.iid order by x.iid), array_agg(x.needed order by x.iid)
      into v_ids, v_needs
      from (select n.inventory_item_id as iid, round(sum(n.needed), 3) as needed
              from public.order_items oi
              cross join lateral public.order_line_stock_needs(oi.id, oi.quantity) n
             where oi.order_id = new.id and oi.line_kind = 'normal'
             group by n.inventory_item_id) x
     where x.needed > 0;
    v_got := '{}'::jsonb;
    if v_ids is not null then
      perform 1 from public.inventory_items where id = any(v_ids) order by id for update;
      for i in 1 .. array_length(v_ids, 1) loop
        select quantity, name into v_qty, v_name from public.inventory_items where id = v_ids[i];
        continue when v_qty is null;
        v_take := least(v_needs[i], greatest(v_qty, 0));
        if v_take < v_needs[i] then
          v_short := concat_ws(', ', v_short, v_name);
        end if;
        if v_take > 0 then
          v_r := public.inventory_apply(v_ids[i], 'venta', -v_take, null, new.id, null,
                                        'Reserva: el día de la reserva', now());
          if coalesce(v_r->>'ok', 'false') = 'true' then
            v_got := v_got || jsonb_build_object(v_ids[i]::text, v_take);
          end if;
        end if;
      end loop;
    end if;
    new.stock_consumed := nullif(v_got, '{}'::jsonb);
    new.stock_deferred := false;
    if v_short is not null then
      insert into public.order_events (order_id, event, actor, note)
      values (new.id, 'ajuste', auth.uid(),
              left('La reserva empezó sin stock suficiente de: ' || v_short
                   || '. Se descontó lo que había; corrige el inventario con un ajuste.', 300));
    end if;
  end if;

  return new;
end $$;

revoke all on function public.order_status_guard() from public, anon, authenticated;


-- ---------------------------------------------------------------------
-- 3) create_order v21 y create_reservation v2: sin captura, con plazo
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
  v_defer        boolean := false;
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
  -- 6.1 (22-oct) · a domicilio, el local más cercano (delivery_origin)
  v_origin       jsonb;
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
  -- 3b · tarjeta en línea (PayPhone): solo la web, domicilio y para llevar
  v_online       boolean := false;
  -- 6.1 · pedido guiado: porciones unidas al plato, alergias por línea,
  -- especiales para reservas y mesas por sucursal
  v_items          jsonb := '[]'::jsonb;
  v_line_allergens boolean := false;
  v_tables         int;
  v_specials_min   int;
  -- 6.1 B · la cuenta de una reserva (el pedido nace en ella) y agregar
  -- platos a la cuenta que ya tiene pedido.
  v_res_account    uuid := public.try_uuid(nullif(current_setting('ojo.reservation_account', true), ''));
  v_preorder       boolean := coalesce(current_setting('ojo.reservation_preorder', true), '') = 'on';
  v_append_id      uuid := public.try_uuid(nullif(current_setting('ojo.append_order', true), ''));
  v_append         public.orders%rowtype;
  -- 6.4 (B6.1) · la transferencia del público sin captura: hasta cuándo
  -- puede subirla antes de que el pedido se anule solo.
  v_receipt_deadline timestamptz;
begin
  v_is_owner := public.is_admin();
  -- Desde G03, el personal con orders.create registra pedidos como el panel
  -- (sin límites de intentos ni consentimiento); su sucursal se valida abajo.
  v_is_admin := v_is_owner or public.has_permission('orders.create');

  -- ================= -2) Reserva por cuentas (6.1 B) ===================
  if v_append_id is not null then
    select * into v_append from public.orders where id = v_append_id for update;
    if not found or v_append.reservation_account_id is null
       or v_append.status = 'cancelada' or v_append.payment_status <> 'pendiente' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'A esta cuenta ya no se le pueden agregar platos: está cobrada o cancelada.');
    end if;
    v_res_account := v_append.reservation_account_id;
    -- Revisión de B (#11): desde aquí el pedido es el de la cuenta, también
    -- para los movimientos de inventario de lo que se agrega.
    v_order_id := v_append_id;
  end if;
  if v_res_account is not null and not exists (
       select 1 from public.reservation_accounts a
         join public.reservations r on r.id = a.reservation_id
        where a.id = v_res_account and r.status = 'abierta') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa reserva ya no está abierta.');
  end if;

  -- ================= -1) Idempotencia (DR42) ===========================
  -- Si el navegador reintenta con la misma clave, se devuelve el pedido
  -- que ya existe sin volver a descontar stock.
  v_client_ref := public.try_uuid(p_order->>'client_ref');
  if v_client_ref is not null then
    select id, total, receipt_deadline_at into v_existing from public.orders where client_ref = v_client_ref;
    if found then
      return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
        'items', (select count(*) from public.order_items where order_id = v_existing.id),
        'duplicate', true)
        || case when v_existing.receipt_deadline_at is not null
                then jsonb_build_object('receipt_deadline_at', v_existing.receipt_deadline_at) else '{}'::jsonb end;
    end if;
  end if;

  -- ================= 0) Límite de intentos (antes de cualquier trabajo) ==
  v_phone_raw := nullif(trim(coalesce(p_order->>'customer_phone', '')), '');
  v_phone := nullif(regexp_replace(coalesce(v_phone_raw, ''), '[^0-9]', '', 'g'), '');
  if not v_is_admin and v_res_account is null then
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
  -- 3b: la tarjeta en línea (PayPhone) se marca aparte, y solo con «tarjeta».
  v_online := coalesce(p_order->>'online_payment', 'false') = 'true';
  if v_online and v_payment <> 'tarjeta' then
    return jsonb_build_object('ok', false, 'error', 'invalid_payment_method',
      'message', 'El pago en línea es con tarjeta.');
  end if;
  -- 6.1 B: la cuenta de una reserva se paga en el local; la forma se elige
  -- al cobrarla (el anticipo va aparte, en «Pagos de la reserva»).
  if v_res_account is not null then
    v_payment := 'pendiente';
    v_online := false;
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
  -- 6.5: las alergias marcadas en cada plato también son dato de salud.
  v_line_allergens := jsonb_typeof(p_items) = 'array' and exists (
    select 1 from jsonb_array_elements(p_items) it
     where jsonb_typeof(it) = 'object' and jsonb_typeof(it->'allergens') = 'array'
       and jsonb_array_length(it->'allergens') > 0);
  if v_line_allergens and not v_health then
    return jsonb_build_object('ok', false, 'error', 'missing_consent',
      'message', 'Para guardar las alergias de tus platos necesitamos tu autorización expresa: es un dato de salud.');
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
  -- 6.1: el público también elige el local, entre las sucursales abiertas que
  -- reciben pedidos de la web (`web_orders`); el personal, cualquiera abierta.
  if coalesce(p_order->>'branch_id', '') <> '' then
    select id into v_branch from public.branches
     where id = public.try_uuid(p_order->>'branch_id')
       and tenant_id = public.current_tenant_id() and status = 'active'
       and (v_is_admin or web_orders);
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
    -- 6.1 (22-oct): el público recibe su domicilio del local abierto con
    -- pedidos de la web más cercano a su punto (lo elige la base; el local
    -- que mande se ignora); el personal, del suyo. La tarifa y la distancia
    -- se miden desde ese local.
    v_origin := public.delivery_origin(v_loc_lat, v_loc_lng, case when v_is_admin then v_branch end);
    if not v_is_admin and v_origin->>'branch_id' is not null then
      v_branch := (v_origin->>'branch_id')::uuid;
    end if;
  end if;

  -- ================= 1b-bis-2) Tarifa de envío (DR22) ==================
  -- Con ubicación, la tarifa sale de los tramos de Configuración → Envíos
  -- según la distancia en línea recta al local que entrega (6.1: el más
  -- cercano, delivery_origin). Fuera del último
  -- tramo manda `delivery_fee_beyond`: se acuerda por WhatsApp (sin tarifa)
  -- o se rechaza. Sin ubicación, sin pin del local o sin tramos no hay
  -- tarifa y se acuerda por WhatsApp, como antes.
  if v_loc_info is not null then
    v_fee_quote := public.delivery_fee_quote((v_origin->>'distance_km')::numeric);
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
    if v_append_id is null and (v_res_account is null or v_preorder)
       and (v_reservation is null or not isfinite(v_reservation)
       or v_reservation < now() - interval '5 minutes'
       or v_reservation > now() + interval '90 days') then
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

  -- 6.1: cada sucursal tiene su número de mesas (antes, del 1 al 9 en todas).
  select table_count into v_tables from public.branches where id = v_branch;
  v_tables := coalesce(v_tables, 9);
  if v_order_type = 'restaurante'
     and nullif(p_order->>'table_number', '') is not null
     and (public.try_int(p_order->>'table_number') is null
          or public.try_int(p_order->>'table_number') not between 1 and v_tables) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('La mesa debe ser un número del 1 al %s.', v_tables));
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

  -- ================= 1b-quinquies) Pedido guiado (6.1 y 6.5) ===========
  -- Las alergias de cada plato: solo claves de las 12, mirando el texto antes
  -- de castear (regla de docs/00).
  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where (jsonb_typeof(it->'allergens') is not null
           and jsonb_typeof(it->'allergens') not in ('array', 'null'))
       or (jsonb_typeof(it->'allergens') = 'array' and (
             jsonb_array_length(it->'allergens') > 12
          or exists (select 1 from jsonb_array_elements(it->'allergens') a
                      where jsonb_typeof(a) <> 'string'
                         or not exists (
                              select 1 from pg_enum e
                                join pg_type t on t.oid = e.enumtypid
                               where t.typname = 'allergen'
                                 and t.typnamespace = 'public'::regnamespace
                                 and e.enumlabel = a #>> '{}'))))
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Alguna alergia marcada no es válida.');
  end if;

  -- «Agrégale»: de 1 a 10 productos por plato, cada uno de 1 a 10 por unidad.
  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where (jsonb_typeof(it->'addons') is not null
           and jsonb_typeof(it->'addons') not in ('array', 'null'))
       or (jsonb_typeof(it->'addons') = 'array' and (
             jsonb_array_length(it->'addons') > 10
          or exists (select 1 from jsonb_array_elements(it->'addons') a
                      where jsonb_typeof(a) <> 'object'
                         or public.try_uuid(a->>'menu_item_id') is null
                         or public.try_int(coalesce(a->>'quantity', '1')) is null
                         or public.try_int(coalesce(a->>'quantity', '1')) not between 1 and 10)))
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Algo que agregaste a un plato ya no está disponible. Actualiza la carta.');
  end if;
  -- Cada porción: activa, de una categoría de «Agrégale», con precio y sin variantes.
  if exists (
    select 1
      from jsonb_array_elements(p_items) it
      cross join jsonb_array_elements(
        case when jsonb_typeof(it->'addons') = 'array' then it->'addons' else '[]'::jsonb end) a
      left join public.menu_items m on m.id = (a->>'menu_item_id')::uuid
      left join public.menu_categories c on c.key = m.category
     where m.id is null or not m.is_active or not coalesce(c.is_addon, false)
        or coalesce(m.price, 0) <= 0 or jsonb_array_length(coalesce(m.variants, '[]'::jsonb)) > 0
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Algo que agregaste a un plato ya no está disponible. Actualiza la carta.');
  end if;

  -- Las líneas que se cobran: cada plato seguido de sus porciones. Cada porción
  -- lleva el índice de su plato (`parent_idx`) y su cantidad por la del plato.
  select coalesce(jsonb_agg(x.line order by x.idx), '[]'::jsonb) into v_items
  from (
    select i.idx * 1000 as idx, (i.it - 'addons') || jsonb_build_object('idx', i.idx * 1000) as line
      from jsonb_array_elements(p_items) with ordinality as i(it, idx)
    union all
    select i.idx * 1000 + a.sub as idx,
           jsonb_build_object(
             'menu_item_id', a.ad->>'menu_item_id',
             'quantity', coalesce(public.try_int(i.it->>'quantity'), 1)
                         * coalesce(public.try_int(a.ad->>'quantity'), 1),
             'combo', false, 'modifiers', '[]'::jsonb,
             'idx', i.idx * 1000 + a.sub, 'parent_idx', i.idx * 1000) as line
      from jsonb_array_elements(p_items) with ordinality as i(it, idx)
      cross join jsonb_array_elements(
        case when jsonb_typeof(i.it->'addons') = 'array' then i.it->'addons' else '[]'::jsonb end
      ) with ordinality as a(ad, sub)
  ) x;
  if jsonb_array_length(v_items) > 50 then
    return jsonb_build_object('ok', false, 'error', 'too_many_items',
      'message', 'Máximo 50 productos por pedido, contando lo que agregaste a cada plato.');
  end if;
  if exists (select 1 from jsonb_array_elements(v_items) it
              where (it->>'quantity')::int not between 1 and 99) then
    return jsonb_build_object('ok', false, 'error', 'invalid_quantity',
      'message', 'Lo que agregaste a un plato, por la cantidad de platos, no puede pasar de 99.');
  end if;

  -- Un especial para reservas solo se vende en una reserva grande (desde
  -- `reservation_specials_min_people`, 20 por defecto), salvo que el plato
  -- diga «también en la carta normal» (`also_regular`). Decisión del dueño, 21-oct.
  select public.try_int(value #>> '{}') into v_specials_min
    from public.app_settings where key = 'reservation_specials_min_people';
  v_specials_min := coalesce(v_specials_min, 20);
  select string_agg(distinct m.name, ', ') into v_bad
    from jsonb_array_elements(v_items) it
    join public.menu_items m on m.id = (it->>'menu_item_id')::uuid
    join public.menu_categories c on c.key = m.category
   where c.reservation_only and not m.also_regular
     and not (v_order_type = 'reserva'
              and coalesce(public.try_int(p_order->>'people_count'), 0) >= v_specials_min);
  if v_bad is not null then
    return jsonb_build_object('ok', false, 'error', 'item_not_available',
      'message', format('%s es solo para reservas de %s personas o más.', v_bad, v_specials_min));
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
  -- 3b: la tarjeta en línea la paga el cliente en PayPhone; el panel no la usa.
  if v_online and v_is_admin then
    return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
      'message', 'La tarjeta en línea es solo para los pedidos de la web.');
  end if;
  if not v_is_admin and v_res_account is null then
    v_pay_opts := public.get_payment_options();
    if not (
      (v_order_type = 'restaurante'
        and (v_payment in ('efectivo', 'transferencia')
             or (v_payment = 'tarjeta' and not v_online and v_pay_opts->>'card_on_site' = 'true')))
      or (v_order_type = 'para_llevar'
        and (v_payment = 'transferencia'
             or (v_payment = 'tarjeta' and not v_online and v_pay_opts->>'card_on_site' = 'true')
             or (v_payment = 'tarjeta' and v_online and v_pay_opts->>'card_online' = 'true')
             or (v_payment = 'efectivo' and v_pay_opts->>'cash_on_pickup' = 'true')))
      or (v_order_type = 'domicilio'
        and (v_payment = 'transferencia'
             or (v_payment = 'efectivo' and v_pay_opts->>'cash_on_delivery' = 'true')
             or (v_payment = 'tarjeta' and v_online and v_pay_opts->>'card_online' = 'true')))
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
    -- 6.4 (B6.1): la transferencia puede llegar sin su comprobante. El
    -- pedido se crea y el cliente sube la captura después (en el
    -- seguimiento, con attach_order_receipt): sin ella la cocina no lo
    -- empieza (order_status_guard) y, al vencer el plazo de Configuración
    -- (2 horas; 24 si es una reserva), cancel_expired_unpaid lo anula y
    -- devuelve el stock. Con comprobante, como antes: queda «pendiente»
    -- hasta que el personal lo verifica (docs/03).
    if v_payment = 'transferencia' and nullif(p_order->>'payment_receipt_url', '') is null then
      v_receipt_deadline := now() + make_interval(hours => public.receipt_deadline_hours(
        case when v_order_type = 'reserva' then 'reservation' else 'order' end));
    end if;
  end if;

  -- ================= 1c) Tope de pedidos sin pagar por teléfono =========
  if not v_is_admin and v_phone is not null and v_res_account is null then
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
  if v_is_admin and v_res_account is null then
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
      case when jsonb_typeof(it->'modifiers') = 'array' then it->'modifiers' else '[]'::jsonb end as modifiers,
      public.try_int(it->>'idx')                              as idx,
      public.try_int(it->>'parent_idx')                       as parent_idx,
      case when jsonb_typeof(it->'allergens') = 'array' then it->'allergens' else '[]'::jsonb end as allergens
    from jsonb_array_elements(v_items) it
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
        'modifiers_label', mo.label,
        'idx',           r.idx,
        'parent_idx',    r.parent_idx,
        'allergens',     r.allergens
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

  v_in_count  := jsonb_array_length(v_items);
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
  if v_billing_type = 'consumidor_final' and v_res_account is null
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
    from jsonb_array_elements(v_items) it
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

  -- 4.4: una reserva no aparta sus ingredientes al reservarse (puede ser
  -- para dentro de semanas): se descuentan cuando la cocina la empieza, el
  -- día de la reserva (order_status_guard v3).
  v_defer := v_order_type = 'reserva' and coalesce(array_length(v_ids, 1), 0) > 0
             and (v_append_id is null or (v_append.stock_deferred and v_append.stock_consumed is null));
  if not v_defer and v_ids is not null and array_length(v_ids, 1) > 0 then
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
        from jsonb_array_elements(v_items) it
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
  if v_append_id is not null then
    v_order_id := v_append_id;
    update public.orders
       set subtotal = subtotal + v_total,
           total = total + v_total,
           stock_consumed = case when v_consumed = '{}'::jsonb then stock_consumed
                                 else (select coalesce(jsonb_object_agg(k, round(
                                         coalesce((stock_consumed->>k)::numeric, 0)
                                         + coalesce((v_consumed->>k)::numeric, 0), 3)), '{}'::jsonb)
                                         from (select jsonb_object_keys(coalesce(stock_consumed, '{}'::jsonb)) as k
                                               union select jsonb_object_keys(v_consumed)) ks) end,
           status = case when status = 'entregado' then 'preparando'::public.order_status else status end
     where id = v_append_id;
    insert into public.order_events (order_id, event, actor, note, total)
    values (v_append_id, 'ajuste', v_uid,
            left(format('Agregado en el local: %s plato(s) por %s', v_out_count, v_total), 300), v_total);
  else
  insert into public.orders (
    id, client_ref, customer_name, customer_phone, customer_id, created_by,
    order_type, status, payment_status, payment_method, paid_at, paid_by,
    subtotal, total, delivery_fee, delivery_fee_source, branch_id, channel, notes,
    reservation_at, people_count, table_number,
    address, delivery_reference,
    billing_type, billing_name, billing_id, billing_email, billing_address,
    payment_receipt_url, stock_consumed, stock_deferred,
    consent_version, consent_at, allergy_notes, health_consent_at, loyalty_member_id,
    online_payment, reservation_account_id, receipt_deadline_at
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
    v_defer,
    v_consent,
    case when v_consent is not null then now() end,
    v_allergy,
    case when v_allergy is not null or v_line_allergens then now() end,
    v_loyalty,
    v_online,
    v_res_account,
    v_receipt_deadline
  );
  end if;

  insert into public.order_items (
    id, order_id, menu_item_id, name, variant_label, quantity, unit_price, subtotal, combo, notes, modifiers_label,
    parent_item_id, allergens, preordered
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
    l->>'modifiers_label',
    (select (p->>'id')::uuid from jsonb_array_elements(v_lines) p
      where l->>'parent_idx' is not null and p->>'idx' = l->>'parent_idx'),
    array(select jsonb_array_elements_text(coalesce(l->'allergens', '[]'::jsonb)))::public.allergen[],
    v_preorder and v_append_id is null
  from jsonb_array_elements(v_lines) l
  order by (l->>'idx')::int;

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
            (v_origin->>'distance_km')::numeric);
  end if;

  if v_append_id is not null then
    return jsonb_build_object('ok', true, 'order_id', v_order_id,
      'total', (select total from public.orders where id = v_order_id),
      'added', v_total, 'items', v_out_count, 'appended', true);
  end if;
  -- 6.4: con la transferencia sin captura, hasta cuándo puede subirla.
  return jsonb_build_object('ok', true, 'order_id', v_order_id, 'total', v_total + v_fee,
    'delivery_fee', v_fee, 'items', v_out_count)
    || case when v_receipt_deadline is not null
            then jsonb_build_object('receipt_deadline_at', v_receipt_deadline) else '{}'::jsonb end;

exception
  when unique_violation then
    -- Dos reintentos a la vez con la misma clave: el segundo devuelve el
    -- pedido que ganó la carrera (el stock ya se descontó una sola vez).
    if v_client_ref is not null then
      select id, total, receipt_deadline_at into v_existing from public.orders where client_ref = v_client_ref;
      if found then
        return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
          'items', (select count(*) from public.order_items where order_id = v_existing.id),
          'duplicate', true)
          || case when v_existing.receipt_deadline_at is not null
                  then jsonb_build_object('receipt_deadline_at', v_existing.receipt_deadline_at) else '{}'::jsonb end;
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
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento vigente, guarda alergias solo con autorización, valida cédula/RUC, teléfono y dirección, limita intentos por IP, teléfono y en total, es idempotente por client_ref, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo. Desde H11a, un pedido creado por el admin queda sin customer_id y con created_by = admin. Desde H15a acepta una ubicación de entrega opcional (module_mapa). Desde H16 el admin puede vincular un cliente frecuente con consentimiento vigente (module_clientes). Desde DR22 suma al total la tarifa de envío por distancia (o la que fija el admin) y la guarda en delivery_fee con su origen. Desde G02 pone la sucursal y el canal del pedido. Desde G03 el personal con orders.create registra pedidos en su alcance, y cobrar pide payments.confirm. Desde G05, con module_caja, cobrar en efectivo pide el turno abierto. Desde H34 cada descuento de stock es un movimiento de inventario con su costo. Desde H28 acepta por línea modifiers = [{component_id, action}] (quitar, agregar, extra) con module_personalizacion: el precio y el stock se recalculan por componente y lo que mande el cliente se ignora. Desde 1.7 el público solo paga con lo que la web ofrece para su tipo de pedido (payment_not_allowed): efectivo en la mesa, tarjeta en el local para la mesa y para llevar (card_on_site), efectivo al retirar o contra entrega solo si el dueño lo enciende (cash_on_pickup, cash_on_delivery), la reserva solo por transferencia y toda transferencia con su comprobante (receipt_required); el dueño y el personal registran cualquier forma. Desde 3.3, a consumidor final no pasa del tope de la configuración vigente (sri_final_consumer_cap, 50 USD por defecto) cuando Facturación está encendida: el público siempre y el panel cuando el pedido llega cobrado reciben billing_required. Desde la revisión de P2 se mide el importe que sumaría la factura (sri_invoice_amount: el IVA por línea y el recargo de servicio, como prepare_invoice) y solo queda fuera la semilla de demostración del dueño. Desde 3b, la tarjeta en línea (PayPhone): solo la web, en domicilio y para llevar, con card_online encendido (online_payment = true); el cobro lo confirma PayPhone. Desde 6.1 (pedido guiado): el público elige el local entre las sucursales abiertas con web_orders; la mesa no pasa del table_count de la sucursal; cada línea puede traer addons = [{menu_item_id, quantity}] de una categoría is_addon, que van como líneas hijas (parent_item_id, cantidad por la del plato, precio de la carta) y cuentan para el tope de 50; allergens = claves del enum allergen, con health_consent como allergy_notes; y un plato de una categoría reservation_only solo se vende en una reserva desde reservation_specials_min_people personas, salvo also_regular (item_not_available). Desde 6.1 B (reservas por cuentas): con el ajuste local ojo.reservation_account (solo lo ponen create_reservation y add_order_items) el pedido nace como la cuenta de una reserva: sin cobrar y en «nueva», sin contar intentos ni el tope de impagos por teléfono (se cuentan en la reserva), sin comprobante (va en los pagos de la reserva) y con el tope de consumidor final al cobrar; con ojo.reservation_preorder sus líneas quedan como pedidas al reservar. Con ojo.append_order agrega las líneas al pedido de una cuenta sin cobrar (los mismos precios, stock y reglas; sin la ventana de la reserva; si ya estaba servido vuelve a la cocina). Desde 6.1 (22-oct): a domicilio con ubicación, el público recibe del local abierto con web_orders más cercano a su punto (delivery_origin; el local que mande se ignora) y la tarifa y la distancia se miden desde ese local; el personal, desde el suyo. Desde 6.4 (B6.1): la transferencia del público puede llegar sin captura; el pedido nace con receipt_deadline_at (2 horas, 24 si es una reserva; Configuración → Datos) y lo devuelve, la captura llega con attach_order_receipt y sin ella la cocina no lo empieza (order_status_guard).';


create or replace function public.create_reservation(p_reservation jsonb, p_accounts jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_accounts constant int := 8;
  -- El tope de un pago de la reserva (reservation_payments_amount_range).
  c_max_payment  constant numeric := 100000;
  v_uid       uuid := auth.uid();
  v_is_owner  boolean := public.is_admin();
  v_is_admin  boolean;
  v_ref       uuid;
  v_found     uuid;
  v_branch    uuid;
  v_at        timestamptz;
  v_people    int;
  v_name      text;
  v_phone     text;
  v_plan      text;
  v_method    text;
  v_receipt   text;
  v_paid_now  boolean;
  v_session   uuid;
  v_res       uuid := gen_random_uuid();
  v_names     text[];
  v_count     int;
  v_dishes    int;
  v_acc       record;
  v_account   uuid;
  v_order     jsonb;
  v_r         jsonb;
  v_total     numeric(12,2) := 0;
  v_due       numeric(12,2) := 0;
  v_ip        text;
  v_billing   jsonb;
  v_first     boolean := true;
  -- 6.4 (B6.1, Q-B6.9): el anticipo del público sin captura, hasta cuándo.
  v_deadline  timestamptz;
begin
  v_is_admin := v_is_owner or public.has_permission('orders.create');
  if p_reservation is null or jsonb_typeof(p_reservation) <> 'object'
     or p_accounts is null or jsonb_typeof(p_accounts) <> 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos de la reserva.');
  end if;

  -- El mismo intento no crea dos reservas (DR42).
  v_ref := public.try_uuid(p_reservation->>'client_ref');
  if v_ref is not null then
    select id into v_found from public.reservations
     where tenant_id = public.current_tenant_id() and client_ref = v_ref;
    if found then
      return public.reservation_summary(v_found) || jsonb_build_object('duplicate', true);
    end if;
  end if;

  -- Los intentos del público se cuentan una vez por reserva.
  v_phone := nullif(btrim(coalesce(p_reservation->>'customer_phone', '')), '');
  if not v_is_admin then
    v_ip := public.client_ip();
    if public.rate_limit_hit('order_ip_min', v_ip, 10, 60)
       or public.rate_limit_hit('order_ip_hour', v_ip, 40, 3600)
       or (v_phone is not null and public.rate_limit_hit('order_phone_hour',
             regexp_replace(v_phone, '[^0-9]', '', 'g'), 10, 3600))
       or public.rate_limit_hit('order_global', 'all', 120, 600) then
      return jsonb_build_object('ok', false, 'error', 'rate_limited',
        'message', 'Has hecho demasiados intentos seguidos. Espera un minuto y vuelve a intentar.');
    end if;
  end if;

  -- Las cuentas: de 1 a 8, con nombre y sin repetir.
  v_count := jsonb_array_length(p_accounts);
  if v_count not between 1 and c_max_accounts then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Una reserva lleva de 1 a 8 cuentas.');
  end if;
  select array_agg(lower(btrim(coalesce(a->>'name', '')))),
         coalesce(sum(case when jsonb_typeof(a->'items') = 'array' then jsonb_array_length(a->'items') else 0 end), 0)
    into v_names, v_dishes
    from jsonb_array_elements(p_accounts) a;
  if exists (select 1 from unnest(v_names) n where char_length(n) not between 1 and 40)
     or exists (select 1 from jsonb_array_elements(p_accounts) a
                 where a->'items' is not null and jsonb_typeof(a->'items') <> 'array') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Cada cuenta lleva un nombre de 1 a 40 caracteres.');
  end if;
  if (select count(distinct n) from unnest(v_names) n) <> v_count then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Dos cuentas tienen el mismo nombre: cámbiale el nombre a una.');
  end if;
  -- El público reserva con los platos del grupo (para tenerlos listos).
  if not v_is_admin and v_dishes = 0 then
    return jsonb_build_object('ok', false, 'error', 'empty_cart',
      'message', 'Elige al menos un plato para tu reserva.');
  end if;

  -- La reserva: el día y la hora, las personas y el titular.
  v_at := public.try_timestamptz(p_reservation->>'reservation_at');
  v_people := public.try_int(p_reservation->>'people_count');
  v_name := btrim(coalesce(p_reservation->>'customer_name', ''));
  if v_at is null or not isfinite(v_at)
     or v_at < now() - interval '5 minutes' or v_at > now() + interval '90 days' then
    return jsonb_build_object('ok', false, 'error', 'invalid_reservation',
      'message', 'La reserva necesita una fecha y hora futuras, dentro de los próximos 90 días.');
  end if;
  if v_people is null or v_people not between 1 and 50 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Indica para cuántas personas es la reserva (1 a 50).');
  end if;
  if char_length(v_name) not between 1 and 120 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe a nombre de quién es la reserva.');
  end if;
  if (v_phone is not null and (char_length(v_phone) > 30
       or char_length(regexp_replace(v_phone, '[^0-9]', '', 'g')) not between 7 and 15))
     or (not v_is_admin and v_phone is null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Necesitamos un teléfono válido para la reserva.');
  end if;

  -- El local: el público, uno con pedidos de la web; el personal, uno de su alcance.
  v_branch := public.default_branch_id();
  if coalesce(p_reservation->>'branch_id', '') <> '' then
    select id into v_branch from public.branches
     where id = public.try_uuid(p_reservation->>'branch_id')
       and tenant_id = public.current_tenant_id() and status = 'active'
       and (v_is_admin or web_orders);
    if v_branch is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Esa sucursal no existe o no está abierta.');
    end if;
  end if;
  if v_is_admin and not v_is_owner and not public.has_permission('orders.create', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar reservas en esa sucursal.');
  end if;

  -- El anticipo. El público: todo o la mitad, por transferencia con su
  -- comprobante. El personal: también «todavía no paga», y si pagó ahora,
  -- cómo (el efectivo entra en su turno abierto, G05).
  v_plan := coalesce(nullif(p_reservation->>'advance_plan', ''), 'total');
  v_method := nullif(p_reservation->>'payment_method', '');
  v_receipt := nullif(p_reservation->>'payment_receipt_url', '');
  v_paid_now := v_is_admin and coalesce(p_reservation->>'paid_now', '') = 'true';
  if v_plan not in ('total', 'mitad', 'ninguno') or (not v_is_admin and v_plan = 'ninguno') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige cuánto se paga ahora: todo o la mitad.');
  end if;
  if v_receipt is not null and not public.is_receipt_url(v_receipt) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El comprobante no tiene una dirección válida.');
  end if;
  if not v_is_admin then
    if v_method is distinct from 'transferencia' then
      return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
        'message', 'Las reservas se pagan por transferencia.');
    end if;
    -- 6.4 (Q-B6.9): la captura del anticipo también puede llegar después
    -- (attach_order_receipt desde el seguimiento de cualquiera de sus
    -- cuentas). Sin ella, la cocina no empieza sus cuentas y, al vencer el
    -- plazo de reservas de Configuración (24 horas), cancel_expired_unpaid
    -- la anula.
    if v_receipt is null then
      -- Como el tope de pedidos sin pagar de create_order: un teléfono no
      -- deja más de 3 reservas esperando su captura.
      if (select count(*) from public.reservations r
           where r.tenant_id = public.current_tenant_id() and r.status = 'abierta' and r.channel = 'web'
             and regexp_replace(coalesce(r.holder_phone, ''), '[^0-9]', '', 'g')
                 = regexp_replace(v_phone, '[^0-9]', '', 'g')
             and r.created_at > now() - interval '24 hours'
             and not exists (select 1 from public.reservation_payments p
                              where p.reservation_id = r.id and p.status in ('por_verificar', 'verificado'))) >= 3 then
        return jsonb_build_object('ok', false, 'error', 'too_many_unpaid',
          'message', 'Ya tienes reservas esperando la captura del anticipo con este teléfono: súbela desde su seguimiento o escríbenos.');
      end if;
      v_deadline := now() + make_interval(hours => public.receipt_deadline_hours('reservation'));
    end if;
  elsif v_paid_now then
    if v_plan = 'ninguno' or v_method is null or v_method not in ('efectivo', 'tarjeta', 'transferencia') then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Elige cuánto pagó (todo o la mitad) y cómo.');
    end if;
    if not v_is_owner and not public.has_permission('payments.confirm', v_branch) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'No tienes permiso para registrar cobros en esta sucursal.');
    end if;
    if v_method = 'efectivo' and public.is_module_enabled('module_caja') then
      select id into v_session from public.cash_sessions
       where opened_by = v_uid and status = 'open' and branch_id = v_branch
       order by opened_at desc limit 1;
      if v_session is null and not v_is_owner then
        return jsonb_build_object('ok', false, 'error', 'cash_session_required',
          'message', 'Abre tu turno de caja en esta sucursal antes de cobrar en efectivo.');
      end if;
    end if;
  end if;

  -- La factura de una sola cuenta puede ir ya con sus datos (con varias,
  -- cada una los da al pagar en el local).
  v_billing := case when v_count = 1 then jsonb_strip_nulls(jsonb_build_object(
                 'billing_type', p_reservation->'billing_type', 'billing_id', p_reservation->'billing_id',
                 'billing_name', p_reservation->'billing_name', 'billing_email', p_reservation->'billing_email',
                 'billing_address', p_reservation->'billing_address'))
               else '{}'::jsonb end;

  begin
    insert into public.reservations (id, branch_id, reserved_at, people_count, holder_name, holder_phone,
                                     customer_id, advance_plan, channel, client_ref, notes, seen_at, seen_by,
                                     created_by, receipt_deadline_at)
    values (v_res, v_branch, v_at, v_people, v_name, v_phone,
            case when v_is_admin then null else v_uid end, v_plan,
            case when v_is_admin then 'panel' else 'web' end, v_ref,
            nullif(left(btrim(coalesce(p_reservation->>'notes', '')), 500), ''),
            case when v_is_admin then now() end, case when v_is_admin then v_uid end,
            v_uid, v_deadline);
    for v_acc in
      select a.value as a, a.ordinality::int as pos from jsonb_array_elements(p_accounts) with ordinality a
    loop
      insert into public.reservation_accounts (reservation_id, position, name)
      values (v_res, v_acc.pos, btrim(v_acc.a->>'name'))
      returning id into v_account;
      continue when coalesce(jsonb_array_length(v_acc.a->'items'), 0) = 0;
      v_order := jsonb_build_object(
        'client_ref', case when v_ref is not null then md5(v_ref::text || ':' || v_acc.pos)::uuid end,
        'customer_name', case when v_count = 1 then v_name else btrim(v_acc.a->>'name') end,
        'customer_phone', v_phone,
        'order_type', 'reserva',
        'payment_method', coalesce(v_method, 'transferencia'),
        'reservation_at', p_reservation->>'reservation_at',
        'people_count', v_people,
        'branch_id', v_branch,
        'billing_type', 'consumidor_final',
        'consent_version', p_reservation->>'consent_version',
        'health_consent', p_reservation->'health_consent',
        'allergy_notes', p_reservation->>'allergy_notes',
        'notes', case when v_first then p_reservation->>'notes' end) || v_billing;
      perform set_config('ojo.reservation_account', v_account::text, true);
      perform set_config('ojo.reservation_preorder', 'on', true);
      v_r := public.create_order(v_order, v_acc.a->'items');
      perform set_config('ojo.reservation_account', '', true);
      perform set_config('ojo.reservation_preorder', '', true);
      if coalesce(v_r->>'ok', 'false') <> 'true' then
        raise exception using errcode = 'P0003', message = (v_r || jsonb_build_object('account', btrim(v_acc.a->>'name')))::text;
      end if;
      v_total := v_total + (v_r->>'total')::numeric;
      v_first := false;
    end loop;

    v_due := case v_plan when 'total' then v_total when 'mitad' then round(v_total / 2, 2) else 0 end;
    if v_due > c_max_payment then
      raise exception using errcode = 'P0003', message = jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'El anticipo pasa del máximo que se registra en un pago: arma la reserva con el local.')::text;
    end if;
    -- 6.4: sin captura no hay pago por verificar; llega con attach_order_receipt.
    if ((not v_is_admin and v_receipt is not null)
        or (v_is_admin and not v_paid_now and v_receipt is not null and v_method = 'transferencia'))
       and v_due > 0 then
      insert into public.reservation_payments (reservation_id, amount, method, receipt_url, status, created_by)
      values (v_res, v_due, 'transferencia', v_receipt, 'por_verificar', v_uid);
    elsif v_paid_now and v_due > 0 then
      insert into public.reservation_payments (reservation_id, amount, method, receipt_url, status, cash_session_id,
                                               created_by, verified_by, verified_at)
      values (v_res, v_due, v_method::public.payment_method, v_receipt, 'verificado',
              case when v_method = 'efectivo' then v_session end, v_uid, v_uid, now());
      perform public.reservation_apply_advance(v_res);
    end if;
    perform public.log_audit('reservation.created', 'reservation', v_res::text,
      jsonb_build_object('accounts', v_count, 'people', v_people, 'total', v_total,
                         'plan', v_plan, 'advance', v_due, 'channel', case when v_is_admin then 'panel' else 'web' end));
  exception when sqlstate 'P0003' then
    perform set_config('ojo.reservation_account', '', true);
    perform set_config('ojo.reservation_preorder', '', true);
    return sqlerrm::jsonb;
  end;
  return public.reservation_summary(v_res)
    || case when v_deadline is not null
            then jsonb_build_object('receipt_deadline_at', v_deadline) else '{}'::jsonb end;
end $$;



revoke all on function public.create_reservation(jsonb, jsonb) from public;
grant execute on function public.create_reservation(jsonb, jsonb) to anon, authenticated;
comment on function public.create_reservation(jsonb, jsonb) is
  '6.1 B: crea una reserva con sus cuentas (1 a 8, con nombre) y el pedido de cada cuenta con platos, en una transacción, llamando a create_order con la cuenta en un ajuste local (ojo.reservation_account): los precios, el stock diferido, las alergias y los especiales siguen sus reglas. El público paga todo o la mitad por transferencia con su comprobante (queda por verificar); el personal registra lo pagado (todo, la mitad o nada) y cómo. Idempotente por client_ref. Devuelve {ok, reservation_id, orders, total, advance_due} o {ok:false, error, message}. Desde 6.4 (B6.1, Q-B6.9): el público puede reservar sin la captura del anticipo; la reserva nace con receipt_deadline_at (24 horas; Configuración → Datos), la captura llega con attach_order_receipt y un teléfono no deja más de 3 reservas esperando (too_many_unpaid).';


-- ---------------------------------------------------------------------
-- 4) attach_order_receipt: la captura, después
-- ---------------------------------------------------------------------
create or replace function public.attach_order_receipt(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- La captura se sube y se liga en el mismo momento: un archivo de hace
  -- más de una hora no se acepta (no se reusa uno viejo del bucket).
  c_fresh_minutes constant int := 60;
  -- El tope de un pago de la reserva (reservation_payments_amount_range).
  c_max_payment   constant numeric := 100000;
  v_id    uuid;
  v_url   text;
  v_order public.orders%rowtype;
  v_res   public.reservations%rowtype;
  v_pay   public.reservation_payments%rowtype;
  v_due   numeric(12,2);
begin
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  v_id := public.try_uuid(p->>'order_id');
  v_url := nullif(p->>'receipt_url', '');
  if v_id is null or v_url is null or not public.is_receipt_url(v_url) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Falta el pedido o la captura no tiene una dirección válida.');
  end if;
  -- Los intentos: por conexión y por pedido (la llave es el id del pedido).
  if not public.is_admin()
     and (public.rate_limit_hit('receipt_ip_min', public.client_ip(), 10, 60)
          or public.rate_limit_hit('receipt_order_hour', v_id::text, 5, 3600)) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited',
      'message', 'Hiciste muchos intentos seguidos. Espera un rato y vuelve a intentar.');
  end if;
  -- El archivo existe, es de la última hora y no es de otro pedido.
  if not exists (select 1 from storage.objects o
                  where o.bucket_id = 'payment-receipts' and o.name = public.receipt_path(v_url)
                    and o.created_at > now() - make_interval(mins => c_fresh_minutes)) then
    return jsonb_build_object('ok', false, 'error', 'receipt_not_found',
      'message', 'No encontramos la captura que subiste: vuelve a subirla.');
  end if;

  -- F-85: dos llamadas a la vez con el mismo archivo se turnan; así el
  -- «de nadie más» de abajo no se adelanta entre las dos.
  perform pg_advisory_xact_lock(hashtext('attach_order_receipt:' || public.receipt_path(v_url)));

  select * into v_order from public.orders where id = v_id;
  if not found or v_order.anonymized_at is not null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'No encontramos ese pedido.');
  end if;

  -- La cuenta de una reserva: la captura es la del anticipo de la reserva.
  -- F-88: se bloquea la reserva (como confirm_payment y la tarea de
  -- vencidos); el pedido de la cuenta no se toca.
  if v_order.reservation_account_id is not null then
    select r.* into v_res from public.reservations r
      join public.reservation_accounts a on a.reservation_id = r.id
     where a.id = v_order.reservation_account_id
       for update of r;
    if not found or v_res.status <> 'abierta' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Esta reserva ya no está abierta: si ya hiciste la transferencia, escríbenos.');
    end if;
    if v_res.channel <> 'web' or v_res.advance_plan not in ('total', 'mitad') then
      return jsonb_build_object('ok', false, 'error', 'no_advance',
        'message', 'Esta reserva no tiene un anticipo por transferencia: se paga en el local.');
    end if;
    select * into v_pay from public.reservation_payments
     where reservation_id = v_res.id and status in ('por_verificar', 'verificado')
     order by (status = 'verificado') desc, created_at desc limit 1;
    if found then
      if v_pay.status = 'por_verificar' and v_pay.receipt_url = v_url then
        return jsonb_build_object('ok', true, 'reservation_id', v_res.id, 'amount', v_pay.amount, 'duplicate', true);
      end if;
      return jsonb_build_object('ok', false,
        'error', case when v_pay.status = 'verificado' then 'already_paid' else 'receipt_exists' end,
        'message', case when v_pay.status = 'verificado'
          then 'El anticipo de esta reserva ya está verificado: no hace falta otra captura.'
          else 'Esta reserva ya tiene la captura de su anticipo y el local la está revisando. Si te equivocaste de archivo, escríbenos.' end);
    end if;
    if exists (select 1 from public.orders where payment_receipt_url = v_url)
       or exists (select 1 from public.reservation_payments where receipt_url = v_url) then
      return jsonb_build_object('ok', false, 'error', 'in_use',
        'message', 'Esa captura ya está en otro pedido: sube la de esta reserva.');
    end if;
    -- Lo que se paga ahora: todo o la mitad de las cuentas sin cancelar (como
    -- create_reservation), con lo que tengan en este momento.
    v_due := public.reservation_advance_expected(v_res.id);
    if v_due <= 0 or v_due > c_max_payment then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'No pudimos calcular el anticipo de esta reserva: escríbenos y te ayudamos.');
    end if;
    insert into public.reservation_payments (reservation_id, amount, method, receipt_url, status, created_by)
    values (v_res.id, v_due, 'transferencia', v_url, 'por_verificar', auth.uid());
    perform public.log_audit('reservation.receipt_attached', 'reservation', v_res.id::text,
      jsonb_build_object('amount', v_due, 'plan', v_res.advance_plan, 'order_id', v_id));
    return jsonb_build_object('ok', true, 'reservation_id', v_res.id, 'amount', v_due);
  end if;

  -- Un pedido: por transferencia, sin cobrar, sin cancelar y sin captura;
  -- ahora sí bloqueado (y leído otra vez) para ligarle la captura.
  select * into v_order from public.orders where id = v_id for update;
  if v_order.payment_receipt_url = v_url then
    return jsonb_build_object('ok', true, 'order_id', v_id, 'duplicate', true);
  end if;
  if v_order.payment_method is distinct from 'transferencia' then
    return jsonb_build_object('ok', false, 'error', 'not_transfer',
      'message', 'Este pedido no se paga por transferencia.');
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido está cancelado: si ya hiciste la transferencia, escríbenos.');
  end if;
  if v_order.payment_status <> 'pendiente' then
    return jsonb_build_object('ok', false, 'error', 'already_paid',
      'message', 'Este pedido ya está pagado: no hace falta otra captura.');
  end if;
  -- Una captura subida no se cambia desde la web: quien tiene el enlace no
  -- puede reemplazar la buena (si el cliente se equivocó, escribe al local).
  if v_order.payment_receipt_url is not null then
    return jsonb_build_object('ok', false, 'error', 'receipt_exists',
      'message', 'Este pedido ya tiene su captura y el local la está revisando. Si te equivocaste de archivo, escríbenos.');
  end if;
  if exists (select 1 from public.orders where payment_receipt_url = v_url)
     or exists (select 1 from public.reservation_payments where receipt_url = v_url) then
    return jsonb_build_object('ok', false, 'error', 'in_use',
      'message', 'Esa captura ya está en otro pedido: sube la de este pedido.');
  end if;
  update public.orders set payment_receipt_url = v_url where id = v_id;
  insert into public.order_events (order_id, actor, event, payment_method, total, note)
  values (v_id, auth.uid(), 'comprobante', 'transferencia', v_order.total,
          'El cliente subió la captura de la transferencia desde el seguimiento.');
  return jsonb_build_object('ok', true, 'order_id', v_id);
end $$;

revoke all on function public.attach_order_receipt(jsonb) from public;
grant execute on function public.attach_order_receipt(jsonb) to anon, authenticated;
comment on function public.attach_order_receipt(jsonb) is
  '6.4 (B6.1, Q-B6.9): liga la captura de una transferencia subida después. {order_id, receipt_url}: la llave es el id del pedido (como track_orders_v2); el archivo debe existir en payment-receipts, ser de la última hora y no estar en otro pedido ni pago. Un pedido: por transferencia, sin cobrar, sin cancelar y sin captura (no se reemplaza desde la web); deja el evento «comprobante». La cuenta de una reserva de la web: crea el pago del anticipo por verificar (todo o la mitad de lo que tienen sus cuentas). 10 intentos por minuto por conexión y 5 por hora por pedido. Devuelve {ok, order_id | reservation_id, amount} o {ok:false, error, message}.';


-- ---------------------------------------------------------------------
-- 5) El seguimiento: si ya tiene captura y su plazo
-- ---------------------------------------------------------------------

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
  ) t;
  return jsonb_build_object('ok', true, 'orders', v_out);
end $fn$;


revoke all on function public.track_orders_v2(uuid[]) from public;
grant execute on function public.track_orders_v2(uuid[]) to anon, authenticated;
comment on function public.track_orders_v2(uuid[]) is
  'Seguimiento público por enlace: {ok:true, orders:[…]} con solo campos seguros, o {ok:false, error:rate_limited}. Reemplaza a track_orders (H06b). Desde 6.4: has_receipt (si ya subió la captura, sin la URL) y receipt_deadline_at (el plazo efectivo); en la reserva, advance_online, advance_expected (cuánto transferir) y receipt_deadline_at.';


-- ---------------------------------------------------------------------
-- 6) cancel_expired_unpaid v6: anula al vencer el plazo
-- ---------------------------------------------------------------------

create or replace function public.cancel_expired_unpaid()
returns int
language plpgsql security definer
set search_path = public
as $$
declare
  -- Una tanda por corrida: lo que quede, en la siguiente (15 minutos). Corta
  -- (revisión de P4): cada cancelación bloquea sus insumos al devolverlos y la
  -- corrida es una sola transacción; así compite poco con create_order.
  c_batch constant int := 25;
  -- 3b: el formulario de PayPhone dura 10 minutos y la confirmación, 5.
  c_online_minutes constant int := 20;
  v_days  int := greatest(coalesce((select public.try_int(value #>> '{}') from public.app_settings
                                     where key = 'abandoned_new_days'), 3), 1);
  v_id    uuid;
  v_online boolean;
  v_count int := 0;
  v_res   uuid;
  v_deadline timestamptz;
  v_res_deadline timestamptz;
  v_res_rejected boolean;
begin
  for v_id, v_online, v_deadline in
    select id, online_payment,
           case when payment_method = 'transferencia' then public.order_receipt_deadline(o) end
      from public.orders o
     where status = 'nueva' and payment_status = 'pendiente' and anonymized_at is null
       -- Revisión de P4: una transferencia con comprobante ya pagó aunque nadie
       -- la haya verificado (eso es de 6.4); y un pedido reactivado cuenta
       -- desde su último cambio de estado.
       and payment_receipt_url is null
       -- 6.1 B: las cuentas de una reserva se resuelven con su reserva (abajo).
       and reservation_account_id is null
       and (greatest(created_at, coalesce(reservation_at, created_at), coalesce(state_changed_at, created_at))
              < now() - make_interval(days => v_days)
            -- 3b: con tarjeta en línea, a los 20 minutos sin pago.
            or (online_payment and created_at < now() - make_interval(mins => c_online_minutes))
            -- 6.4 (B6.1): la transferencia sin captura, al vencer su plazo
            -- (2 horas; 24 si es una reserva; otro plazo si se reactivó, F-83).
            -- La que tiene captura no entra, ni la que ya no es transferencia
            -- (F-86: el personal cambió la forma de pago).
            or (payment_method = 'transferencia' and public.order_receipt_deadline(o) < now()))
     order by created_at, id
     limit c_batch
       for update skip locked
  loop
    begin
      -- El motivo llega al evento por log_order_event (como en cancel_order).
      perform set_config('ojo.order_reason', 'payment_not_received', true);
      perform set_config('ojo.order_reason_note', case
        when v_online then format('Anulado solo: el pago con tarjeta en línea no llegó en %s minutos.', c_online_minutes)
        when v_deadline < now() then format('Anulado solo: el comprobante de la transferencia no llegó a tiempo (plazo: %s).',
                                            to_char(v_deadline at time zone 'America/Guayaquil', 'DD/MM/YYYY HH24:MI'))
        else format('Anulado solo: pasaron %s días sin pago (Configuración → Datos).', v_days) end, true);
      update public.orders
         set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = 'payment_not_received'
       where id = v_id and status = 'nueva' and payment_status = 'pendiente';
      v_count := v_count + 1;
    exception when others then
      raise warning 'cancel_expired_unpaid no pudo cancelar %: % / %', v_id, sqlstate, sqlerrm;
      -- F-16b: que llegue al panel (Configuración → Automatizaciones).
      insert into public.automation_notices (jobname, ref_id, message)
      values ('unpaid-expiry', v_id, left(format('No se pudo cancelar el pedido %s: %s', upper(left(v_id::text, 8)), sqlerrm), 300));
    end;
  end loop;
  -- 6.1 B: una reserva sin ningún pago verificado ni comprobante por
  -- verificar se cancela sola: la de la web que debía pagar el anticipo, 24
  -- horas antes (provisional, pregunta del dueño); cualquiera, si pasó su
  -- fecha y el plazo sin que nadie la empezara ni la cobrara. Lo que tiene
  -- dinero o comprobante no se toca (R7). 6.4 (B6.1, Q-B6.9): la de la web
  -- que nació sin la captura del anticipo vence a su plazo (24 horas desde
  -- que se hizo), no 24 horas antes de la fecha; tras un rechazo, otro plazo
  -- completo desde el rechazo (F-82, reservation_receipt_deadline).
  for v_res, v_res_deadline, v_res_rejected in
    select r.id, public.reservation_receipt_deadline(r.id),
           exists (select 1 from public.reservation_payments p
                    where p.reservation_id = r.id and p.status = 'rechazado')
      from public.reservations r
     where r.status = 'abierta'
       and not exists (select 1 from public.reservation_payments p
                        where p.reservation_id = r.id and p.status in ('por_verificar', 'verificado'))
       and not exists (select 1 from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
                        where a.reservation_id = r.id and o.status <> 'cancelada'
                          and (o.status <> 'nueva' or o.payment_status <> 'pendiente'))
       and ((r.channel = 'web' and r.advance_plan in ('total', 'mitad')
             and coalesce(public.reservation_receipt_deadline(r.id), r.reserved_at - interval '24 hours') < now())
            or r.reserved_at + make_interval(days => v_days) < now())
     order by r.reserved_at, r.id
     limit c_batch
       for update skip locked
  loop
    begin
      perform set_config('ojo.order_reason', 'payment_not_received', true);
      perform set_config('ojo.order_reason_note', case
        when v_res_rejected then 'Anulado solo: se rechazó la captura del anticipo de la reserva y no llegó otra a tiempo.'
        when v_res_deadline is not null then 'Anulado solo: el comprobante del anticipo de la reserva no llegó a tiempo.'
        else 'Anulado solo: la reserva no tiene el pago de su anticipo.' end, true);
      update public.orders o
         set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = 'payment_not_received'
        from public.reservation_accounts a
       where a.id = o.reservation_account_id and a.reservation_id = v_res
         and o.status = 'nueva' and o.payment_status = 'pendiente';
      update public.reservations
         set status = 'cancelada', cancelled_at = now(), cancel_reason_code = 'payment_not_received', updated_at = now()
       where id = v_res;
      v_count := v_count + 1;
    exception when others then
      raise warning 'cancel_expired_unpaid no pudo cancelar la reserva %: % / %', v_res, sqlstate, sqlerrm;
      insert into public.automation_notices (jobname, ref_id, message)
      values ('unpaid-expiry', v_res, left(format('No se pudo cancelar la reserva %s: %s', upper(left(v_res::text, 8)), sqlerrm), 300));
    end;
  end loop;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  return v_count;
end $$;


revoke all on function public.cancel_expired_unpaid() from public, anon, authenticated;
comment on function public.cancel_expired_unpaid() is
  '4.2: cancela los pedidos nuevos sin pagar que pasaron el plazo de Configuración → Datos (abandoned_new_days; las reservas cuentan desde su fecha), con el motivo payment_not_received; desde 3b, un pedido con tarjeta en línea sin pagar a los 20 minutos; desde 6.4, la transferencia sin captura al vencer su plazo efectivo (order_receipt_deadline: 2 horas, 24 si es una reserva, otro plazo si se reactivó). Una captura subida nunca se cancela sola. 6.1 B: las reservas sin anticipo (la de la web, a su plazo efectivo, reservation_receipt_deadline, que se renueva tras un rechazo, o 24 horas antes de la fecha si nunca tuvo plazo; cualquiera, pasada su fecha). La corren la tarea unpaid-expiry (cada 15 minutos) y la conservación mensual.';


-- ---------------------------------------------------------------------
-- 7) cancel_order v5: la captura sin verificar (F-40)
-- ---------------------------------------------------------------------

create or replace function public.cancel_order(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_note_max  constant int := 300;
  v_order     public.orders%rowtype;
  v_id        uuid;
  v_code      text;
  v_note      text;
  v_paid      boolean;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Inicia sesión.');
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el personal del local cancela pedidos.');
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
  if not public.order_reason_ok('cancel', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  select * into v_order from public.orders where id = v_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  -- 6.1 B: una cuenta con platos pedidos al reservar, de una reserva con un
  -- anticipo verificado o por verificar, se resuelve desde la reserva (su
  -- devolución en dos pasos llega en B-2): si no, el anticipo quedaría sin
  -- platos donde repartirse (revisión de B, #3).
  if public.order_reservation_locked(v_order.id) then
    return jsonb_build_object('ok', false, 'error', 'reservation_advance',
      'message', 'Esta cuenta tiene platos pagados (o por pagar) con el anticipo de su reserva: se resuelve desde la reserva.');
  end if;
  if v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese pedido ya está cancelado.');
  end if;
  if public.order_kitchen_started(v_order) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La cocina ya empezó: usa «Anular con autorización».');
  end if;
  v_paid := v_order.payment_status = 'pagada';
  -- R3: lo cobrado se devuelve en dos pasos (request_refund y decide_refund).
  if v_paid and v_order.total > 0 then
    return jsonb_build_object('ok', false, 'error', 'refund_request_required',
      'message', 'Este pedido está cobrado: la caja pide la devolución y la autoriza un gerente.');
  end if;
  -- F-40 (6.4, B6.1): una transferencia con su captura sin verificar puede
  -- ser dinero que ya llegó. Se cancela sin cobrar solo diciendo que no
  -- llegó (revisado el banco); si llegó, se cobra y se devuelve (R3).
  if not v_paid and v_order.payment_method = 'transferencia'
     and v_order.payment_receipt_url is not null
     and v_code is distinct from 'payment_not_received' then
    return jsonb_build_object('ok', false, 'error', 'receipt_unverified',
      'message', 'Este pedido tiene la captura de una transferencia sin verificar: revisa el banco. Si el dinero llegó, cóbralo y pide la devolución; si no llegó, cancela con el motivo «No llegó el pago».');
  end if;
  if not public.is_admin()
     and not public.has_permission(case when v_paid then 'payments.refund' else 'orders.update_status' end,
                                   v_order.branch_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Cancelar lo autoriza quien cambia el estado de los pedidos en esta sucursal, o el dueño.');
  end if;
  -- Todos dejan rastro con su contraseña, también el dueño (R35, respuesta 3).
  if not public.recent_password_auth() then
    return public.password_reauth_required();
  end if;

  perform set_config('ojo.order_reason', v_code, true);
  perform set_config('ojo.order_reason_note', coalesce(left(v_note, c_note_max), ''), true);
  update public.orders
     set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = v_code, cancelled_by = auth.uid()
   where id = v_id;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  perform public.log_audit('orders.cancelled', 'order', v_id::text,
    jsonb_build_object('reason_code', v_code, 'reason', v_note, 'refund', false,
                       'total', v_order.total, 'payment_method', v_order.payment_method));
  return jsonb_build_object('ok', true, 'order_id', v_id, 'refunded', false, 'cash_movement', false);
end $$;


revoke all on function public.cancel_order(jsonb) from public, anon;
grant execute on function public.cancel_order(jsonb) to authenticated;
comment on function public.cancel_order(jsonb) is
  '3.5 (P4, R35; P4b): cancela un pedido sin cobrar que la cocina no empezó, con un motivo de la lista y la contraseña de quien autoriza (todos, también el dueño). El stock vuelve. Un pedido cobrado responde refund_request_required: va por request_refund y decide_refund (R3). F-40 (6.4): un pedido por transferencia con su captura sin verificar se cancela sin cobrar solo con el motivo payment_not_received (si no, receipt_unverified).';
