-- =====================================================================
-- El orden global de los bloqueos del inventario (B9.1 del plan de cierre,
-- F-16a).
--
-- create_order, la reactivación de un pedido y el arranque de la cocina
-- bloquean los insumos en orden de id. La tarea de vencidos
-- (cancel_expired_unpaid, cada 15 minutos) cancelaba hasta 25 pedidos en
-- una transacción y devolvía el stock pedido por pedido: con un pedido que
-- tomó el insumo B y otro el A, la tarea tomaba B y después A, al revés que
-- un pedido nuevo con los dos, y Postgres cortaba a uno (deadlock; si era el
-- del cliente, su pedido fallaba). Desde PR #108 las tandas eran cortas
-- (mitigada); ahora:
--
-- * cancel_unpaid_batch (nueva, interna): cancela la tanda que elige la
--   tarea, con la nota de cada pedido; bloquea los pedidos, después los
--   insumos de todos en orden de id y recién entonces devuelve el stock.
-- * cancel_expired_unpaid v7: elige la tanda y sus notas como antes (los
--   mismos filtros y textos) y se la pasa a cancel_unpaid_batch.
-- * order_status_guard v5: al cancelar un pedido, bloquea sus insumos en
--   orden de id antes de devolverlos (antes dependía del orden de las llaves
--   de stock_consumed).
--
-- CREATE OR REPLACE conserva los permisos (se repiten tal cual).
-- Idempotente y no destructiva.
-- =====================================================================


-- cancel_unpaid_batch (nueva, interna)
create or replace function public.cancel_unpaid_batch(p_orders uuid[], p_notes text[])
returns int
language plpgsql security definer
set search_path = public
as $$
declare
  v_count int := 0;
begin
  if p_orders is null or p_notes is null or cardinality(p_orders) = 0
     or cardinality(p_orders) <> cardinality(p_notes) then
    return 0;
  end if;
  -- Los pedidos y después sus insumos, como al cancelar uno solo (la tanda de
  -- cancel_expired_unpaid ya los tiene bloqueados).
  perform 1 from public.orders where id = any (p_orders) order by id for update;
  -- F-16a (B9.1): los insumos de toda la tanda, en orden de id, antes de
  -- devolver nada (como create_order). Devolverlos pedido por pedido los
  -- tomaba en otro orden: un pedido nuevo con los mismos insumos podía
  -- cruzarse con la tarea, y Postgres cortaba a uno de los dos.
  perform 1 from public.inventory_items
   where id in (select public.try_uuid(e.key)
                  from public.orders o
                  cross join lateral jsonb_each(o.stock_consumed) e
                 where o.id = any (p_orders) and jsonb_typeof(o.stock_consumed) = 'object'
                   and o.stock_restored_at is null)
   order by id
     for update;
  for i in 1 .. cardinality(p_orders) loop
    begin
      -- El motivo llega al evento por log_order_event (como en cancel_order).
      perform set_config('ojo.order_reason', 'payment_not_received', true);
      perform set_config('ojo.order_reason_note', coalesce(p_notes[i], ''), true);
      update public.orders
         set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = 'payment_not_received'
       where id = p_orders[i] and status = 'nueva' and payment_status = 'pendiente';
      if found then
        v_count := v_count + 1;
      end if;
    exception when others then
      raise warning 'cancel_expired_unpaid no pudo cancelar %: % / %', p_orders[i], sqlstate, sqlerrm;
      -- F-16b: que llegue al panel (Configuración → Automatizaciones).
      insert into public.automation_notices (jobname, ref_id, message)
      values ('unpaid-expiry', p_orders[i],
              left(format('No se pudo cancelar el pedido %s: %s', upper(left(p_orders[i]::text, 8)), sqlerrm), 300));
    end;
  end loop;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  return v_count;
end $$;

revoke all on function public.cancel_unpaid_batch(uuid[], text[]) from public, anon, authenticated;
comment on function public.cancel_unpaid_batch(uuid[], text[]) is
  'B9.1 (F-16a): cancela la tanda de pedidos vencidos que eligió cancel_expired_unpaid, cada uno con su nota y el motivo payment_not_received: bloquea los pedidos, después los insumos de todos en orden de id (como create_order) y recién entonces devuelve el stock. Lo que no puede cancelar queda en automation_notices (F-16b). Interna.';

-- cancel_expired_unpaid v7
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
  v_ids   uuid[];
  v_notes text[];
  v_count int := 0;
  v_res   uuid;
  v_res_deadline timestamptz;
  v_res_rejected boolean;
begin
  -- F-16a (B9.1): primero la tanda (sus pedidos quedan bloqueados), con la
  -- nota de cada uno; después cancel_unpaid_batch la cancela entera, con los
  -- insumos de todos bloqueados en orden de id antes de devolver nada.
  select coalesce(array_agg(x.id order by x.created_at, x.id), '{}'),
         coalesce(array_agg(case
           when x.online_payment then format('Anulado solo: el pago con tarjeta en línea no llegó en %s minutos.', c_online_minutes)
           when x.deadline < now() then format('Anulado solo: el comprobante de la transferencia no llegó a tiempo (plazo: %s).',
                                               to_char(x.deadline at time zone 'America/Guayaquil', 'DD/MM/YYYY HH24:MI'))
           else format('Anulado solo: pasaron %s días sin pago (Configuración → Datos).', v_days) end
           order by x.created_at, x.id), '{}')
    into v_ids, v_notes
    from (select id, created_at, online_payment,
                 case when payment_method = 'transferencia' then public.order_receipt_deadline(o) end as deadline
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
             for update skip locked) x;
  v_count := public.cancel_unpaid_batch(v_ids, v_notes);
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
  '4.2: cancela los pedidos nuevos sin pagar que pasaron el plazo de Configuración → Datos (abandoned_new_days; las reservas cuentan desde su fecha), con el motivo payment_not_received; desde 3b, un pedido con tarjeta en línea sin pagar a los 20 minutos; desde 6.4, la transferencia sin captura al vencer su plazo efectivo (order_receipt_deadline: 2 horas, 24 si es una reserva, otro plazo si se reactivó). Una captura subida nunca se cancela sola. 6.1 B: las reservas sin anticipo (la de la web, a su plazo efectivo, reservation_receipt_deadline, que se renueva tras un rechazo, o 24 horas antes de la fecha si nunca tuvo plazo; cualquiera, pasada su fecha). Desde B9.1 (F-16a), la tanda de pedidos la cancela cancel_unpaid_batch, con los insumos en orden de id. La corren la tarea unpaid-expiry (cada 15 minutos) y la conservación mensual.';

-- order_status_guard v5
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
