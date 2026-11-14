-- =====================================================================
-- R5 y F-16b · pruebas como postgres (CI; migración 20261016049700). Todo
-- va en una transacción que se deshace.
--
-- 1) La función contable «Cortesías y pérdidas de servicio» existe, con su
--    cuenta 5.3.05 en el plan del negocio.
-- 2) Con inventario perpetuo, el asiento del día manda la merma de un pedido
--    (anulado) a service_losses y lo demás (la venta, la devolución, la
--    merma de cocina sin pedido) al costo de ventas; el inventario baja por
--    la suma.
-- 3) Un aviso en automation_notices llega a list_automations, con su tarea.
-- 4) Lo que la tarea de vencidos no puede cancelar queda como aviso, con su
--    pedido, y la tarea no se cae.
-- 5) F-16a (B9.1; migración 20261027110000): la tarea cancela su tanda con
--    cancel_unpaid_batch, con la nota de cada pedido y su stock de vuelta;
--    la tanda bloquea los insumos de todos en orden de id antes de devolver
--    nada, y cancelar un pedido también (el cruce con dos sesiones lo
--    prueba scripts/verificar-bloqueo-stock.mjs).
-- =====================================================================
\set ON_ERROR_STOP on

begin;
do $$
declare
  v_tenant uuid := public.current_tenant_id();
  v_item   uuid;
  v_order  uuid;
  v_target jsonb;
  v_lines  jsonb;
  v_cogs   numeric;
  v_loss   numeric;
  v_inv    numeric;
begin
  perform set_config('request.jwt.claims', '', true);
  -- 1) la función y su cuenta
  if not exists (select 1 from public.ledger_roles where key = 'service_losses' and expected_type = 'expense')
     or not exists (select 1 from public.ledger_role_accounts ra join public.ledger_accounts a on a.id = ra.account_id
                     where ra.tenant_id = v_tenant and ra.role = 'service_losses' and a.code = '5.3.05') then
    raise exception '1) falta service_losses o su cuenta 5.3.05';
  end if;
  raise notice '1) «Cortesías y pérdidas de servicio» con su cuenta 5.3.05 · ok';

  -- 2) el asiento del día con inventario perpetuo
  update public.accounting_settings set inventory_method = 'perpetual' where tenant_id = v_tenant;
  insert into public.inventory_items (name, unit, quantity, avg_cost)
  values ('PRUEBA insumo pérdidas', 'kg', 10, 2)
  returning id into v_item;
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total)
  values ('PRUEBA pérdidas', 'para_llevar', 'efectivo', 'cancelada', 9, 9)
  returning id into v_order;
  -- La venta (2 a 2,00), lo que vuelve al anular y sale como merma del pedido,
  -- y una merma de cocina sin pedido (1).
  perform public.inventory_apply(v_item, 'venta', -2, null, v_order, null, 'PRUEBA venta', now());
  perform public.inventory_apply(v_item, 'devolucion', 2, 2, v_order, null, 'PRUEBA anulado', now());
  perform public.inventory_apply(v_item, 'merma', -2, null, v_order, null, 'PRUEBA merma del pedido', now());
  perform public.inventory_apply(v_item, 'merma', -1, null, null, null, 'PRUEBA merma de cocina', now());
  v_target := public.acct_inventory_day_target((now() at time zone 'America/Guayaquil')::date::text);
  v_lines := v_target->'lines';
  select coalesce(sum((l->>'amt')::numeric) filter (where l->>'key' = 'cost_of_sales_food'), 0),
         coalesce(sum((l->>'amt')::numeric) filter (where l->>'key' = 'service_losses'), 0),
         coalesce(sum((l->>'amt')::numeric) filter (where l->>'key' = 'food_inventory'), 0)
    into v_cogs, v_loss, v_inv
    from jsonb_array_elements(v_lines) l;
  -- Lo del día puede traer otros movimientos de la base: se mira que la
  -- merma del pedido (4,00) esté en pérdidas y que el asiento cuadre.
  if v_loss < 4 or v_cogs + v_loss + v_inv <> 0 then
    raise exception '2) el asiento del día: costo % · pérdidas % · inventario % · %', v_cogs, v_loss, v_inv, v_target;
  end if;
  raise notice '2) la merma de un pedido va a pérdidas de servicio y el asiento cuadra · ok';
end $$;
rollback;

begin;
do $$
declare
  v_owner uuid := gen_random_uuid();
  v_r     jsonb;
  v_job   jsonb;
begin
  perform set_config('request.jwt.claims', '', true);
  -- 3) un aviso de la tarea y list_automations (como un dueño de prueba)
  insert into public.automation_notices (jobname, message) values ('unpaid-expiry', 'PRUEBA no se pudo cancelar');
  insert into auth.users (id, email) values (v_owner, 'perdidas-' || v_owner || '@ci.test');
  update public.profiles set role = 'admin' where id = v_owner;
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v_r := public.list_automations();
  select j into v_job from jsonb_array_elements(v_r->'data') j where j->>'jobname' = 'unpaid-expiry';
  if (v_job->>'notices_total')::int < 1
     or not exists (select 1 from jsonb_array_elements(v_job->'notices') n where n->>'message' = 'PRUEBA no se pudo cancelar') then
    raise exception '3) list_automations debía traer el aviso: %', v_job;
  end if;
  raise notice '3) el aviso de la tarea llega a Configuración → Automatizaciones · ok';
end $$;
rollback;

-- 4) La tarea de vencidos no puede cancelar un pedido (un disparador de
--    prueba lo impide): sigue con los demás y deja el aviso con el pedido.
begin;
create function public.ci_block_cancel() returns trigger language plpgsql as $$
begin
  if new.customer_name = 'PRUEBA vencido bloqueado' and new.status = 'cancelada' then
    raise exception 'PRUEBA bloqueo';
  end if;
  return new;
end $$;
create trigger ci_block_cancel before update on public.orders
  for each row execute function public.ci_block_cancel();
do $$
declare
  v_order uuid;
begin
  perform set_config('request.jwt.claims', '', true);
  insert into public.orders (customer_name, order_type, payment_method, status, payment_status,
                             subtotal, total, created_at, state_changed_at)
  values ('PRUEBA vencido bloqueado', 'para_llevar', 'efectivo', 'nueva', 'pendiente', 5, 5,
          now() - interval '30 days', now() - interval '30 days')
  returning id into v_order;
  perform public.cancel_expired_unpaid();
  if (select status from public.orders where id = v_order) <> 'nueva'
     or not exists (select 1 from public.automation_notices
                     where jobname = 'unpaid-expiry' and ref_id = v_order and message like '%PRUEBA bloqueo%') then
    raise exception '4) la tarea debía dejar el aviso del pedido que no pudo cancelar';
  end if;
  raise notice '4) lo que la tarea no puede cancelar queda como aviso, con su pedido · ok';
end $$;
rollback;

-- 5) F-16a: la tanda de vencidos, con sus notas, su stock y el orden de los
--    bloqueos.
begin;
do $$
declare
  v_low    uuid;
  v_high   uuid;
  v_first  uuid;
  v_second uuid;
  v_old    uuid;
  v_n      int;
  v_def    text;
begin
  perform set_config('request.jwt.claims', '', true);
  insert into public.inventory_items (name, unit, quantity) values ('PRUEBA F-16a uno', 'unidad', 10)
  returning id into v_low;
  insert into public.inventory_items (name, unit, quantity) values ('PRUEBA F-16a dos', 'unidad', 10)
  returning id into v_high;
  if v_low > v_high then
    select v_high, v_low into v_low, v_high;
  end if;
  -- 5a) la tanda: dos pedidos, cada uno con su insumo descontado (al revés del
  -- orden de id) y su nota.
  insert into public.orders (customer_name, order_type, payment_method, status, payment_status,
                             subtotal, total, stock_consumed)
  values ('PRUEBA F-16a primero', 'para_llevar', 'efectivo', 'nueva', 'pendiente', 5, 5,
          jsonb_build_object(v_high, 1))
  returning id into v_first;
  insert into public.orders (customer_name, order_type, payment_method, status, payment_status,
                             subtotal, total, stock_consumed)
  values ('PRUEBA F-16a segundo', 'para_llevar', 'efectivo', 'nueva', 'pendiente', 5, 5,
          jsonb_build_object(v_low, 1))
  returning id into v_second;
  v_n := public.cancel_unpaid_batch(array[v_first, v_second], array['PRUEBA nota uno', 'PRUEBA nota dos']);
  if v_n <> 2
     or exists (select 1 from public.orders where id in (v_first, v_second)
                 and (status <> 'cancelada' or cancel_reason_code <> 'payment_not_received'
                      or stock_restored_at is null))
     or exists (select 1 from public.inventory_items where id in (v_low, v_high) and quantity <> 11)
     or not exists (select 1 from public.order_events where order_id = v_first and note = 'PRUEBA nota uno')
     or not exists (select 1 from public.order_events where order_id = v_second and note = 'PRUEBA nota dos') then
    raise exception '5a) la tanda debía cancelar los dos con su nota y devolver su stock (%)', v_n;
  end if;
  -- Sin pedidos, o con las notas que no cuadran, no hace nada.
  if public.cancel_unpaid_batch('{}', '{}') <> 0
     or public.cancel_unpaid_batch(array[gen_random_uuid()], '{}') <> 0 then
    raise exception '5a) una tanda vacía o sin sus notas no cancela nada';
  end if;
  raise notice '5a) la tanda cancela cada pedido con su nota y devuelve su stock · ok';

  -- 5b) la tarea le pasa su tanda, con la nota de siempre.
  insert into public.orders (customer_name, order_type, payment_method, status, payment_status,
                             subtotal, total, created_at, state_changed_at)
  values ('PRUEBA F-16a vencido', 'para_llevar', 'efectivo', 'nueva', 'pendiente', 5, 5,
          '2000-01-01 00:00:00+00', '2000-01-01 00:00:00+00')
  returning id into v_old;
  perform public.cancel_expired_unpaid();
  if (select status from public.orders where id = v_old) <> 'cancelada'
     or not exists (select 1 from public.order_events
                     where order_id = v_old and note like 'Anulado solo: pasaron % días sin pago (Configuración → Datos).') then
    raise exception '5b) la tarea debía cancelar el vencido con su nota de siempre';
  end if;
  raise notice '5b) la tarea cancela su tanda con cancel_unpaid_batch y la nota de siempre · ok';

  -- 5c) el orden: la tanda bloquea los insumos (en orden de id) antes de
  -- cancelar, y cancelar un pedido los bloquea antes de devolverlos.
  v_def := pg_get_functiondef('public.cancel_unpaid_batch(uuid[], text[])'::regprocedure);
  if position('from public.inventory_items' in v_def) = 0
     or position('order by id' in substr(v_def, position('from public.inventory_items' in v_def))) = 0
     or position('from public.inventory_items' in v_def) > position('update public.orders' in v_def) then
    raise exception '5c) cancel_unpaid_batch debía bloquear los insumos en orden de id antes de cancelar';
  end if;
  if position('cancel_unpaid_batch' in pg_get_functiondef('public.cancel_expired_unpaid()'::regprocedure)) = 0 then
    raise exception '5c) cancel_expired_unpaid debía cancelar su tanda con cancel_unpaid_batch';
  end if;
  v_def := pg_get_functiondef('public.order_status_guard()'::regprocedure);
  if position('from public.inventory_items' in v_def) = 0
     or position('from public.inventory_items' in v_def) > position('''Pedido cancelado''' in v_def) then
    raise exception '5c) cancelar un pedido debía bloquear sus insumos antes de devolverlos';
  end if;
  raise notice '5c) la tanda y cancelar un pedido bloquean los insumos en orden de id antes de devolverlos · ok';
end $$;
rollback;
