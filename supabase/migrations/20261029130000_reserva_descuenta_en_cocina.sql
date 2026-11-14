-- =====================================================================
-- La reserva descuenta en la cocina aunque la receta llegue después (D53;
-- F-255; 29-oct).
--
-- `create_order` decide al reservar si una reserva aplaza su stock
-- (`stock_deferred`): solo si sus platos ya tienen receta
-- (`20261028021000`, `v_defer`). Una reserva hecha antes de que su plato
-- tuviera receta nace con `stock_deferred = false` y `stock_consumed`
-- nulo, y la rama 4.4 de `order_status_guard` solo descontaba lo aplazado:
-- esa reserva nunca descontaba nada. En la base del dueño, 5 cuentas de dos
-- reservas de prueba del 22-oct se sirvieron el 28-oct sin movimiento de
-- inventario (sonda `revision-2026-10-29/sondas/ordenes-dinero-stock-3.sql`).
-- `docs/03` 4.4 prometía «con los platos de ese momento».
--
-- Qué cambia: `order_status_guard` v6, idéntica a la v5
-- (`20261027110000`) salvo la condición de la rama 4.4. Además de lo
-- aplazado, descuenta la reserva (o la cuenta de una reserva) que llega a la
-- cocina sin haber descontado nada (`stock_consumed` nulo), con las recetas
-- de ese día, cuando la cocina la EMPIEZA (desde «nueva», o al reactivarla
-- desde «cancelada»). Si el plato sigue sin receta no hay nada que descontar
-- y queda como hoy.
--
-- Solo al empezar (no en cada cambio de estado, como decía el plan): una
-- reserva que al empezar no tuvo stock queda con `stock_consumed` nulo y
-- su aviso, y lo que faltó se corrige con un ajuste; repetir el descuento en
-- «Entregado» o en «Volver a la cocina» lo descontaría dos veces y anotaría
-- otro aviso. Así también las 5 cuentas ya servidas de la base del dueño
-- quedan como están hasta su respuesta (pregunta 13), aunque alguna vuelva a
-- la cocina.
--
-- No se cambia `create_order`: que toda reserva nazca aplazada cambiaría
-- la regla de las cuentas que descuentan al momento (`verificar-reservas.sql`
-- §14a y §14d). Los pedidos que no son reserva no cambian (descuentan al
-- crearse). Idempotente (create or replace) y no destructiva: no cambia
-- datos. Se revierte volviendo a crear la v5 en una migración nueva.
-- =====================================================================

-- order_status_guard v6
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
      -- F-16a (B9.1): los insumos en orden de id antes de devolverlos, como al
      -- crear y al reactivar el pedido.
      perform 1 from public.inventory_items
       where id in (select public.try_uuid(e.key) from jsonb_each(new.stock_consumed) e)
       order by id
         for update;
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
  -- D53 (F-255): también la reserva (o la cuenta de una reserva) que no
  -- aplazó nada al reservar porque su plato todavía no tenía receta
  -- (create_order decide stock_deferred con las recetas de ese momento): si
  -- la cocina la empieza (desde «nueva», o al reactivarla) sin haber
  -- descontado nada, descuenta con las recetas de hoy. Solo al empezar: lo
  -- que faltó entonces se corrige con un ajuste y no se vuelve a descontar.
  if new.stock_consumed is null
     and new.status in ('preparando', 'motorizado', 'retirada', 'entregado')
     and (new.stock_deferred
          or (new.order_type = 'reserva' and old.status in ('nueva', 'cancelada'))) then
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

comment on function public.order_status_guard() is
  '4.4 (D53, F-255): guarda los cambios de estado de un pedido: reactivar solo como nuevo o en preparación, la captura antes de la cocina, el stock que vuelve al cancelar y se vuelve a tomar al reactivar, y el de la reserva al empezarla en la cocina: lo aplazado y, desde D53, lo de una reserva que no descontó nada porque su plato no tenía receta al reservar.';
