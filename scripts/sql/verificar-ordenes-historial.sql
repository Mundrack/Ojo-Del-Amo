-- =====================================================================
-- Órdenes de hoy e historial (2.3) · pruebas como postgres (CI, docs/03
-- «Cambios de 2.3» y docs/02). Cada bloque va en una transacción que se
-- deshace. Completa verify:schema §8z con lo que por la API no se arma sin
-- dejar rastro en la base que dura: otra sucursal, la entrega de un
-- domicilio y el cambio de un plato (revisión de 2.3).
--
-- 1) orders_day_start: el día de Órdenes cambia a las 06:00 de Quito. A las
--    00:10 todavía empieza ayer a las 00:00, así el turno de la noche corrige
--    lo que cerró a las 23:59; a las 06:00 ya empieza hoy. La regla le pasa
--    now(): §2 y §8z prueban sus bordes a la hora en que corren.
-- 2) Lo que lee cada uno de cinco tablas (pedido, platos, cambios del plato,
--    eventos y entrega) y de la vista order_history (B6.6). Dos sucursales;
--    en cada una, un domicilio cerrado de hace dos días y uno de hoy, cada
--    uno con su entrega, un plato con un cambio y su evento; en la
--    principal, uno cerrado un segundo antes de que empiece el día de
--    Órdenes.
--    · orders.view sin orders.history (Empleado, en la principal): de las
--      tablas, lo de hoy de su sucursal con todo; del cerrado y del borde,
--      nada (ni la entrega, ni el cambio del plato, ni el evento); de la
--      vista, nada;
--    · orders.history sin orders.view (un rol propio): de las tablas, nada
--      (B6.6, Q-B6.7: el teléfono, la dirección y la factura de un pedido
--      viejo ya no se leen); de la vista, todo lo de SU sucursal, de
--      cualquier día, con sus platos; nada de la otra (en cada sucursal);
--    · Contabilidad (los dos) en la principal: de las tablas, lo de hoy; de
--      la vista, lo de la principal;
--    · el dueño: todo, en las tablas y en la vista.
--    Las policies de las hijas repiten la regla, pero quitársela a una sola
--    no abre nada: su subconsulta sobre orders pasa por la policy de orders
--    (comprobado con mutantes al escribir esta prueba). Lo que sí detecta es
--    que una hija deje de mirar el pedido, que el historial vuelva a abrir
--    las tablas, pida además orders.view o se salga de su sucursal, y que el
--    día cambie a otra hora.
-- 3) La vista no tiene columnas de contacto, factura ni comprobante; anon no
--    la lee y el personal solo la lee (es actualizable con los permisos de
--    su dueño: escribir en ella saltaría las policies de orders).
-- 4) F-275 (D76, migración 20261029305000): lo interno de un pedido (los
--    cambios de sus platos, la entrega y los ajustes) lo leen el dueño y el
--    personal con orders.view, no el cliente: de su pedido web de hoy, el
--    cliente lee el pedido y sus platos y nada más (sus coordenadas le
--    llegan por export_my_data, sin el costo del motorizado); el empleado y
--    el dueño, todo; quien solo tiene orders.history, nada.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;

-- Una cuenta del personal activa con un rol en una sucursal.
create or replace function pg_temp.mk_staff(p_role uuid, p_branch uuid)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'o23-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'CI 2.3', 'o23-' || v_id || '@ci.test', 'active', false);
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, p_role, p_branch);
  return v_id;
end $$;

-- Un domicilio entregado y cobrado, creado en p_at en la sucursal p_branch,
-- con su entrega y un plato con un cambio (el evento lo deja el disparador
-- trg_log_order_event): {order, item}.
create or replace function pg_temp.mk_order(p_branch uuid, p_at timestamptz, p_name text)
returns jsonb language plpgsql as $$
declare v_order uuid; v_item uuid;
begin
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method,
                             subtotal, total, address, paid_at, created_at, branch_id)
  values (p_name, 'domicilio', 'entregado', 'pagada', 'efectivo', 10, 10, 'CI 2.3', p_at, p_at, p_branch)
  returning id into v_order;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_order, 'CI 2.3 plato', 1, 10, 10) returning id into v_item;
  insert into public.order_item_modifiers (order_item_id, name, action)
  values (v_item, 'sin cebolla', 'remove');
  insert into public.order_delivery (order_id, lat, lng, source) values (v_order, -0.18, -78.48, 'pin');
  return jsonb_build_object('order', v_order, 'item', v_item);
end $$;

-- Qué ve la sesión de un pedido, tabla por tabla (1 = alguna fila, 0 =
-- ninguna): pedido, platos, cambios del plato, eventos y entrega. Los
-- cambios se buscan por el id del plato, así no dependen de leer el plato.
create or replace function pg_temp.seen(p jsonb) returns int[] language sql as $$
  select array[
    (select (count(*) > 0)::int from public.orders where id = (p->>'order')::uuid),
    (select (count(*) > 0)::int from public.order_items where order_id = (p->>'order')::uuid),
    (select (count(*) > 0)::int from public.order_item_modifiers where order_item_id = (p->>'item')::uuid),
    (select (count(*) > 0)::int from public.order_events where order_id = (p->>'order')::uuid),
    (select (count(*) > 0)::int from public.order_delivery where order_id = (p->>'order')::uuid)]
$$;

-- Si la sesión ve el pedido, con su plato, en la vista del historial (B6.6).
create or replace function pg_temp.in_history(p jsonb) returns int language sql as $$
  select (count(*) > 0)::int from public.order_history
   where id = (p->>'order')::uuid and items->0->>'name' = 'CI 2.3 plato'
$$;

-- 1) El día de Órdenes ----------------------------------------------------
do $$
declare
  -- [hora (UTC), inicio esperado (UTC), qué es]; Quito es UTC-5.
  v_cases constant jsonb := '[
    ["2026-10-15T05:10:00Z", "2026-10-14T05:00:00Z", "00:10: todavía es el día de ayer"],
    ["2026-10-15T10:59:59Z", "2026-10-14T05:00:00Z", "05:59:59: todavía ayer"],
    ["2026-10-15T11:00:00Z", "2026-10-15T05:00:00Z", "06:00: ya es hoy"],
    ["2026-10-15T04:59:59Z", "2026-10-14T05:00:00Z", "23:59:59 de ayer: ayer"],
    ["2026-10-15T20:00:00Z", "2026-10-15T05:00:00Z", "15:00: hoy"],
    ["2026-11-01T10:00:00Z", "2026-10-31T05:00:00Z", "05:00 del 1 de noviembre: todavía el 31"]
  ]';
  c jsonb;
  v_got timestamptz;
begin
  for c in select * from jsonb_array_elements(v_cases) loop
    v_got := public.orders_day_start((c->>0)::timestamptz);
    if v_got is distinct from (c->>1)::timestamptz then
      raise exception 'FALLA §1 (%): orders_day_start(%) = %', c->>2, c->>0, v_got;
    end if;
  end loop;
  raise notice 'OK §1: el día de Órdenes cambia a las 06:00 de Quito (a las 00:10 todavía es ayer)';
end $$;

-- 2) Lo que lee cada uno ---------------------------------------------------
begin;
do $$
declare
  v_main    uuid := (select id from public.branches where is_default limit 1);
  v_start   timestamptz := public.orders_day_start(now());
  v_old_at  timestamptz := public.orders_day_start(now()) - interval '2 days';
  v_other   uuid;
  v_role_h  uuid;
  v_owner   uuid := gen_random_uuid();
  v_emp     uuid;
  v_conta   uuid;
  v_hist    uuid;
  v_hist2   uuid;
  v_orders  jsonb[];
  v_names   text[] := array['hoy principal', 'cerrado principal', 'borde principal',
                            'hoy otra', 'cerrado otra'];
  v_who     record;
  v_got     int[];
  v_want    int[];
  v_hgot    int[];
  i         int;
begin
  insert into public.branches (legal_entity_id, name, address, city)
  values ((select legal_entity_id from public.branches where id = v_main), 'CI 2.3 otra', 'Calle 23', 'Quito')
  returning id into v_other;
  insert into auth.users (id, email) values (v_owner, 'o23-dueno-' || v_owner || '@ci.test');
  update public.profiles set role = 'admin' where id = v_owner;
  insert into public.roles (name) values ('CI 2.3 solo historial') returning id into v_role_h;
  insert into public.role_permissions (role_id, permission_key) values (v_role_h, 'orders.history');
  v_emp := pg_temp.mk_staff((select id from public.roles where system_key = 'employee' limit 1), v_main);
  v_conta := pg_temp.mk_staff((select id from public.roles where system_key = 'accounting' limit 1), v_main);
  v_hist := pg_temp.mk_staff(v_role_h, v_main);
  v_hist2 := pg_temp.mk_staff(v_role_h, v_other);
  v_orders := array[
    pg_temp.mk_order(v_main, now(), 'CI 2.3 hoy principal'),
    pg_temp.mk_order(v_main, v_old_at, 'CI 2.3 cerrado principal'),
    pg_temp.mk_order(v_main, v_start - interval '1 second', 'CI 2.3 borde principal'),
    pg_temp.mk_order(v_other, now(), 'CI 2.3 hoy otra'),
    pg_temp.mk_order(v_other, v_old_at, 'CI 2.3 cerrado otra')];

  -- Por persona, qué pedidos ve (1) y cuáles no (0), en el orden de v_orders:
  -- en las tablas (de cada uno que ve, las cinco; de los otros, ninguna) y
  -- en la vista del historial.
  for v_who in
    select * from (values
      ('Empleado (orders.view, principal)', v_emp, array[1, 0, 0, 0, 0], array[0, 0, 0, 0, 0]),
      ('orders.history sin orders.view (principal)', v_hist, array[0, 0, 0, 0, 0], array[1, 1, 1, 0, 0]),
      ('orders.history sin orders.view (otra)', v_hist2, array[0, 0, 0, 0, 0], array[0, 0, 0, 1, 1]),
      ('Contabilidad (principal)', v_conta, array[1, 0, 0, 0, 0], array[1, 1, 1, 0, 0]),
      ('el dueño', v_owner, array[1, 1, 1, 1, 1], array[1, 1, 1, 1, 1])
    ) as t(label, uid, sees, history)
  loop
    v_got := '{}';
    v_want := '{}';
    v_hgot := '{}';
    perform pg_temp.as_user(v_who.uid);
    set local role authenticated;
    for i in 1 .. array_length(v_orders, 1) loop
      v_got := v_got || pg_temp.seen(v_orders[i]);
      v_hgot := v_hgot || pg_temp.in_history(v_orders[i]);
    end loop;
    reset role;
    if v_hgot is distinct from v_who.history then
      raise exception 'FALLA §2 (%): en la vista del historial ve % (%) y debe ver %',
        v_who.label, v_hgot, array_to_string(v_names, ', '), v_who.history;
    end if;
    for i in 1 .. array_length(v_orders, 1) loop
      v_want := v_want || array_fill(v_who.sees[i], array[5]);
    end loop;
    if v_got is distinct from v_want then
      for i in 1 .. array_length(v_orders, 1) loop
        if v_got[(i - 1) * 5 + 1 : i * 5] is distinct from v_want[(i - 1) * 5 + 1 : i * 5] then
          raise exception 'FALLA §2 (%): del pedido «%» ve % (pedido, platos, cambios, eventos, entrega) y debe ver %',
            v_who.label, v_names[i], v_got[(i - 1) * 5 + 1 : i * 5], v_want[(i - 1) * 5 + 1 : i * 5];
        end if;
      end loop;
    end if;
  end loop;
  -- La vista es actualizable con los permisos de su dueño: solo se lee.
  perform pg_temp.as_user(v_hist);
  set local role authenticated;
  begin
    update public.order_history set customer_name = 'CI pisado' where id = (v_orders[2]->>'order')::uuid;
    reset role;
    raise exception 'FALLA §2: quien tiene orders.history cambió un pedido a través de la vista';
  exception when insufficient_privilege then
    reset role;
    -- Lo frena el permiso de la vista, no un disparador de orders (que
    -- dejaría pasar, por ejemplo, un cambio de estado).
    if sqlerrm not like 'permission denied%' then
      raise exception 'FALLA §2: la vista dejó intentar el cambio y lo frenó otra regla: %', sqlerrm;
    end if;
  end;
  raise notice 'OK §2: las tablas, solo lo de hoy de su sucursal (orders.view) y todo al dueño; la vista del historial, todo lo de SU sucursal con orders.history (también sin orders.view) y todo al dueño; la vista no cambia pedidos';
end $$;
rollback;

-- 3) La vista sin contacto -------------------------------------------------
do $$
declare v_extra text;
begin
  select string_agg(column_name, ', ' order by column_name) into v_extra
    from information_schema.columns
   where table_schema = 'public' and table_name = 'order_history'
     and column_name not in ('id', 'created_at', 'customer_name', 'order_type', 'status',
                             'payment_status', 'payment_method', 'total', 'reservation_at',
                             'people_count', 'table_number', 'not_picked_up_at', 'items',
                             -- D116 (4-nov): la sucursal del pedido (no es un dato de contacto).
                             'branch_id', 'branch_name');
  if v_extra is not null then
    raise exception 'FALLA §3: la vista order_history tiene columnas de más: %', v_extra;
  end if;
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'order_history' and column_name = 'items') then
    raise exception 'FALLA §3: la vista order_history no existe o no tiene los platos';
  end if;
  if has_table_privilege('anon', 'public.order_history', 'select') then
    raise exception 'FALLA §3: anon lee la vista order_history';
  end if;
  if not has_table_privilege('authenticated', 'public.order_history', 'select') then
    raise exception 'FALLA §3: el personal no lee la vista order_history';
  end if;
  if has_table_privilege('authenticated', 'public.order_history',
                         'insert, update, delete, truncate, references, trigger') then
    raise exception 'FALLA §3: el personal puede escribir en la vista order_history (solo se lee)';
  end if;
  raise notice 'OK §3: la vista del historial tiene solo sus columnas (sin teléfono, dirección, factura ni comprobante) y anon no la lee';
end $$;

-- 4) Lo interno del pedido, solo para el dueño y el personal (F-275) -------
-- Lo que ve la sesión de las cinco tablas de §2 y de order_adjustments.
create or replace function pg_temp.seen6(p jsonb) returns int[] language sql as $$
  select pg_temp.seen(p) || array[
    (select (count(*) > 0)::int from public.order_adjustments where order_id = (p->>'order')::uuid)]
$$;

begin;
do $$
declare
  v_main   uuid := (select id from public.branches where is_default limit 1);
  v_owner  uuid := gen_random_uuid();
  v_client uuid := gen_random_uuid();
  v_role_h uuid;
  v_emp    uuid;
  v_hist   uuid;
  p        jsonb;
  v_who    record;
  v_got    int[];
  v_export jsonb;
begin
  insert into auth.users (id, email) values (v_owner, 'o23-dueno-' || v_owner || '@ci.test');
  update public.profiles set role = 'admin' where id = v_owner;
  insert into auth.users (id, email) values (v_client, 'o23-cliente-' || v_client || '@ci.test');
  if (select role from public.profiles where id = v_client) is distinct from 'cliente' then
    raise exception 'FALLA §4 (preparación): la cuenta nueva no es de un cliente';
  end if;
  insert into public.roles (name) values ('CI F-275 solo historial') returning id into v_role_h;
  insert into public.role_permissions (role_id, permission_key) values (v_role_h, 'orders.history');
  v_emp := pg_temp.mk_staff((select id from public.roles where system_key = 'employee' limit 1), v_main);
  v_hist := pg_temp.mk_staff(v_role_h, v_main);
  -- El pedido de hoy del cliente, con su entrega (la deja mk_order), el
  -- cambio de su plato y un ajuste con lo interno: el costo, la nota del
  -- personal y quién lo autorizó; y lo que se le paga al motorizado.
  p := pg_temp.mk_order(v_main, now(), 'CI F-275 web');
  update public.orders set customer_id = v_client where id = (p->>'order')::uuid;
  update public.order_delivery set driver_cost = 3.50 where order_id = (p->>'order')::uuid;
  insert into public.order_adjustments (order_id, order_item_id, kind, item_snapshot, quantity, cost,
                                        reason_code, note, authorized_by, status)
  values ((p->>'order')::uuid, (p->>'item')::uuid, 'courtesy', '{"name": "CI 2.3 plato"}', 1, 2.75,
          'cortesia', 'CI nota interna', v_owner, 'aplicado');

  -- [pedido, platos, cambios del plato, eventos, entrega, ajustes]
  for v_who in
    select * from (values
      ('el cliente del pedido', v_client, array[1, 1, 0, 0, 0, 0]),
      ('Empleado (orders.view, principal)', v_emp, array[1, 1, 1, 1, 1, 1]),
      ('orders.history sin orders.view', v_hist, array[0, 0, 0, 0, 0, 0]),
      ('el dueño', v_owner, array[1, 1, 1, 1, 1, 1])
    ) as t(label, uid, sees)
  loop
    perform pg_temp.as_user(v_who.uid);
    set local role authenticated;
    v_got := pg_temp.seen6(p);
    reset role;
    if v_got is distinct from v_who.sees then
      raise exception 'FALLA §4 (%): ve % (pedido, platos, cambios, eventos, entrega, ajustes) y debe ver %',
        v_who.label, v_got, v_who.sees;
    end if;
  end loop;
  -- El titular sigue recibiendo su entrega en «Descargar mis datos», sin el
  -- motorizado ni su costo.
  perform pg_temp.as_user(v_client);
  set local role authenticated;
  v_export := public.export_my_data();
  reset role;
  if (v_export #> '{orders,0,delivery,lat}') is null
     or (v_export #> '{orders,0,delivery}') ? 'driver_cost' then
    raise exception 'FALLA §4: export_my_data da al titular su entrega sin el costo del motorizado: %',
      v_export #> '{orders,0,delivery}';
  end if;
  raise notice 'OK §4: el cliente lee su pedido y sus platos, no los cambios, la entrega ni los ajustes (sus coordenadas, por export_my_data); el empleado y el dueño, todo; solo historial, nada (F-275)';
end $$;
rollback;
