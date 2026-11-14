-- =====================================================================
-- D61 y D62 · La orden y el plato registrados por error, y el plato que
-- salió y el cliente no se queda (F-253, F-254) · pruebas como postgres (CI
-- y npm run ci:local; migración 20261029230000, docs/02 y docs/03). Cada
-- bloque va en una transacción que se deshace: las cuentas, las sesiones,
-- los platos, los insumos y los pedidos de prueba también. No usa nada de
-- la carta ni de los pedidos que ya hay.
--
-- Dos platos de una categoría propia (IVA general, 10 % de servicio en la
-- mesa): A de 11,50 (base 10,00) con 0,5 de insumo A y B de 5,75 (base 5,00)
-- con 1 de insumo B; 20 de cada insumo a 2,00. El ticket de «Nueva orden»
-- nace «preparando» (F-246): 2 A + 1 B suman 28,75 + 2,50 = 31,25.
-- 0) Permisos: remove_unpaid_item es SECURITY DEFINER con search_path =
--    public, la ejecuta authenticated y no anon ni public; las internas
--    siguen sin EXECUTE. «Error al registrar el pedido» está en anular y
--    en quitar un plato; «Salió otro plato», en rehacer y en quitar.
-- 1) Sin cobrar, registrada por error (void_order): el personal con
--    orders.adjust recibe forbidden; el dueño con la contraseña vieja,
--    password_required; el dueño la anula: los insumos vuelven como
--    devolución al costo de la venta, sin merma; anulada con el motivo y
--    sin «Deshacer»; la bitácora dice que no hubo merma.
-- 2) Guardia: con otro motivo el personal con orders.adjust anula y lo
--    usado va a merma, como antes.
-- 3) Cobrada al crearla: R1 sigue con otro motivo; la caja pide la
--    devolución por error de registro; un gerente no la autoriza (sí la
--    rechaza con nota); el dueño la autoriza: devuelto entero, anulado e
--    insumos de vuelta sin merma.
-- 4) Con factura: la anulación por error deja su solicitud de nota de
--    crédito por el camino de siempre: bloqueada a consumidor final (F-24)
--    y pendiente con los datos del cliente.
-- 5) remove_unpaid_item (D62, respuesta del dueño del 30-oct): quién (sin
--    sesión y un cliente, forbidden, también con un pedido que no existe;
--    con la cocina empezada, el error de registro solo el dueño, y «Salió
--    otro plato» el dueño o orders.adjust); la forma y el motivo; quitar B
--    por error de registro (la línea «quitada», bajan subtotal, servicio y
--    total, el insumo vuelve sin merma, el ajuste sin dinero devuelto, el
--    evento, la bitácora, ninguna devolución y Pérdidas sin dinero nuevo);
--    quitar lo último no; 1 de 2 A porque salió otro plato (lo usado queda
--    como merma); cobrada, ya no; la contraseña vieja; la regla de «Agregar
--    platos» (lo que salió de la cocina no); en una orden que la cocina no
--    empezó, «Salió otro plato» no y el error de registro lo autoriza quien
--    anula.
-- 6) Cobrada, el plato por error en dos pasos: la caja lo pide, un gerente
--    no lo autoriza, el dueño sí: el insumo vuelve sin merma y la
--    devolución parcial queda con su solicitud.
-- 7) Cobrada, «Salió otro plato» en dos pasos: lo autoriza un gerente (es
--    falla del local) y lo usado queda como merma.
-- =====================================================================
\set ON_ERROR_STOP on

-- La sucursal principal del negocio de la base.
create or replace function pg_temp.branch() returns uuid language sql stable as $$
  select id from public.branches where is_default and tenant_id = public.current_tenant_id() limit 1;
$$;
-- El día de Quito (Finanzas cuenta por la hora de Ecuador).
create or replace function pg_temp.today() returns date language sql stable as $$
  select (now() at time zone 'America/Guayaquil')::date;
$$;
-- Una sesión viva con la contraseña de hace p_age segundos (null: sin sesión,
-- lo que se siembra no lleva autor).
create or replace function pg_temp.as_user(p_uid uuid, p_age int default 30) returns void
language plpgsql as $$
declare v_sess uuid := gen_random_uuid();
begin
  if p_uid is null then
    perform set_config('request.jwt.claims', '', true);
    return;
  end if;
  insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_sess, p_uid, now(), now(), 'aal2');
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2', 'session_id', v_sess,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())) - p_age)))::text,
    true);
end $$;
create or replace function pg_temp.mk_client() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'd61-' || v_id || '@ci.test');
  return v_id;
end $$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_client();
begin
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Personal con solo esos permisos en la sucursal principal.
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_client(); v_role uuid; k text;
begin
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal D61', 'd61-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol D61 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, pg_temp.branch());
  return v_id;
end $$;
-- El emisor de la sucursal principal con el 10 % de servicio (régimen
-- general, tope de consumidor final 500), Caja apagada y Facturación como
-- pida el bloque (con su establecimiento y su punto de emisión); los dos
-- platos y sus insumos. Se llama sin sesión. Devuelve {a, b, ia, ib}.
create or replace function pg_temp.setup(p_billing boolean) returns jsonb language plpgsql as $$
declare
  v_entity   uuid := (select legal_entity_id from public.branches where id = pg_temp.branch());
  v_register uuid := (select id from public.cash_registers
                       where branch_id = pg_temp.branch() and kind = 'pos' and active order by created_at limit 1);
  v_estab    uuid;
  v_a        uuid;
  v_b        uuid;
  v_ia       uuid;
  v_ib       uuid;
begin
  insert into public.module_switches (key, enabled) values ('module_facturacion', p_billing)
  on conflict (tenant_id, key) do update set enabled = p_billing;
  update public.module_switches set enabled = false where key = 'module_caja';
  update public.legal_entities set ruc = '1790000000001', regime = 'general' where id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, environment, service_charge_pct,
                                          final_consumer_cap)
  values (v_entity, 'Prueba de la CI', 1, 10, 500)
  on conflict (legal_entity_id) do update set environment = 1, service_charge_pct = 10, final_consumer_cap = 500,
    tourism_registry = false;
  if p_billing then
    insert into public.sri_establishments (branch_id, code, address)
    values (pg_temp.branch(), '001', 'Prueba de la CI')
    on conflict (branch_id) do update set address = excluded.address
    returning id into v_estab;
    insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
    values (v_estab, v_register, '931', 1, '01')
    on conflict (cash_register_id, environment, doc_type) do nothing;
  end if;
  insert into public.menu_categories (key, label, sort_order) values ('prueba_registrada_por_error', 'PRUEBA D61', 992);
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA D61 plato A', 'prueba_registrada_por_error', 11.50, true, 'general') returning id into v_a;
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA D61 plato B', 'prueba_registrada_por_error', 5.75, true, 'general') returning id into v_b;
  insert into public.inventory_items (name, unit, quantity, avg_cost)
  values ('PRUEBA D61 insumo A', 'kg', 20, 2) returning id into v_ia;
  insert into public.inventory_items (name, unit, quantity, avg_cost)
  values ('PRUEBA D61 insumo B', 'kg', 20, 2) returning id into v_ib;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_a, v_ia, 0.5), (v_b, v_ib, 1);
  return jsonb_build_object('a', v_a, 'b', v_b, 'ia', v_ia, 'ib', v_ib);
end $$;
-- Un ticket como lo guarda «Nueva orden» (F-246: «preparando»), cobrado en
-- efectivo al crearlo o sin cobrar; en la mesa 1 o para llevar; o «nueva»,
-- una orden que la cocina todavía no empezó. Como quien llama.
create or replace function pg_temp.ticket(p_k jsonb, p_a int, p_b int, p_paid boolean,
                                          p_type text default 'restaurante',
                                          p_status text default 'preparando') returns uuid
language plpgsql as $$
declare
  v_items jsonb := '[]'::jsonb;
  v_r     jsonb;
begin
  if p_a > 0 then v_items := v_items || jsonb_build_object('menu_item_id', p_k->>'a', 'quantity', p_a); end if;
  if p_b > 0 then v_items := v_items || jsonb_build_object('menu_item_id', p_k->>'b', 'quantity', p_b); end if;
  v_r := public.create_order(
    jsonb_build_object('customer_name', 'PRUEBA D61 mesa', 'order_type', p_type, 'payment_method', 'efectivo',
      'status', p_status, 'payment_status', case when p_paid then 'pagada' else 'pendiente' end,
      'billing_type', 'consumidor_final', 'branch_id', pg_temp.branch(),
      'table_number', case when p_type = 'restaurante' then 1 end),
    v_items);
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA (preparación): el ticket no se creó: %', v_r;
  end if;
  return (v_r->>'order_id')::uuid;
end $$;
create or replace function pg_temp.line(p_order uuid, p_dish text) returns uuid language sql as $$
  select id from public.order_items where order_id = p_order and menu_item_id = p_dish::uuid;
$$;
create or replace function pg_temp.stock(p_item text) returns numeric language sql as $$
  select quantity from public.inventory_items where id = p_item::uuid;
$$;
-- Cuántos movimientos de ese tipo dejó el pedido (de un insumo, si se dice).
create or replace function pg_temp.moves(p_order uuid, p_kind text, p_item text default null) returns int
language sql as $$
  select count(*)::int from public.inventory_movements m
   where m.order_id = p_order and m.kind = p_kind and (p_item is null or m.inventory_item_id = p_item::uuid);
$$;
create or replace function pg_temp.void(p_order uuid, p_code text) returns jsonb language sql as $$
  select public.void_order(jsonb_build_object('order_id', p_order, 'reason_code', p_code));
$$;
create or replace function pg_temp.ask(p_order uuid, p_code text, p_note text default null) returns jsonb
language sql as $$
  select public.request_refund(jsonb_build_object('order_id', p_order, 'reason_code', p_code, 'note', p_note));
$$;
create or replace function pg_temp.decide(p_req jsonb, p_approve boolean) returns jsonb language sql as $$
  select public.decide_refund(jsonb_build_object('request_id', p_req->>'request_id', 'approve', p_approve,
                                                 'note', case when p_approve then null else 'PRUEBA no se autoriza' end));
$$;
-- En plpgsql: sin la migración, la función no existe y falla el bloque que
-- la llama (no la creación de este ayudante).
create or replace function pg_temp.remove(p_order uuid, p_line uuid, p_qty int, p_code text default 'entry_error')
returns jsonb language plpgsql as $$
begin
  return public.remove_unpaid_item(jsonb_build_object('order_id', p_order, 'item_id', p_line,
                                                      'quantity', p_qty, 'reason_code', p_code));
end $$;
-- Lo que no cambia si se rechaza: montos, estado, cobro, stock, líneas,
-- ajustes, eventos, movimientos y bitácora.
create or replace function pg_temp.snap(p_order uuid) returns jsonb language sql as $$
  select jsonb_build_object(
    'subtotal', o.subtotal, 'service', o.service_charge, 'total', o.total, 'status', o.status,
    'payment', o.payment_status, 'stock', o.stock_consumed,
    'items', (select jsonb_agg(jsonb_build_array(i.quantity, i.subtotal, i.line_kind) order by i.id)
                from public.order_items i where i.order_id = o.id),
    'adjustments', (select count(*) from public.order_adjustments a where a.order_id = o.id),
    'events', (select count(*) from public.order_events e where e.order_id = o.id),
    'moves', (select count(*) from public.inventory_movements m where m.order_id = o.id),
    'audit', (select count(*) from public.audit_log a where a.target_id = o.id::text))
    from public.orders o where o.id = p_order;
$$;

-- ---------------------------------------------------------------------
-- 0) Permisos y motivos
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_fn text;
begin
  if has_function_privilege('anon', 'public.remove_unpaid_item(jsonb)', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.remove_unpaid_item(jsonb)', 'EXECUTE') then
    raise exception 'FALLA §0: remove_unpaid_item la ejecuta authenticated y no anon (el control va adentro)';
  end if;
  if exists (select 1 from pg_proc p cross join lateral aclexplode(p.proacl) a
              where p.oid = 'public.remove_unpaid_item(jsonb)'::regprocedure
                and a.grantee = 0 and a.privilege_type = 'EXECUTE') then
    raise exception 'FALLA §0: public no debe tener EXECUTE sobre remove_unpaid_item';
  end if;
  foreach v_fn in array array['public.remove_unpaid_item(jsonb)', 'public.void_order(jsonb)',
                              'public.request_refund(jsonb)', 'public.decide_refund(jsonb)',
                              'public.order_void_waste(public.orders, text)',
                              'public.order_remove_item(public.orders, public.refund_requests)'] loop
    if (select prosecdef from pg_proc where oid = v_fn::regprocedure) is not true
       or not exists (select 1 from pg_proc where oid = v_fn::regprocedure
                         and 'search_path=public' = any(proconfig)) then
      raise exception 'FALLA §0: % debe ser SECURITY DEFINER con search_path = public', v_fn;
    end if;
  end loop;
  foreach v_fn in array array['public.order_void_waste(public.orders, text)',
                              'public.order_remove_item(public.orders, public.refund_requests)'] loop
    if has_function_privilege('authenticated', v_fn, 'EXECUTE') or has_function_privilege('anon', v_fn, 'EXECUTE') then
      raise exception 'FALLA §0: % es interna (sin EXECUTE por la API)', v_fn;
    end if;
  end loop;
  if (select count(*) from public.order_action_reasons
       where code = 'entry_error' and action in ('cancel', 'void', 'removal') and not needs_note) <> 3 then
    raise exception 'FALLA §0: «Error al registrar el pedido» va en cancelar, anular y quitar un plato, sin nota obligatoria';
  end if;
  if (select count(*) from public.order_action_reasons
       where code = 'wrong_dish' and action in ('remake', 'removal') and not needs_note) <> 2 then
    raise exception 'FALLA §0: «Salió otro plato» va en rehacer y en quitar un plato, sin nota obligatoria';
  end if;
  raise notice 'OK §0: remove_unpaid_item solo para authenticated (definer, search_path fijo); las internas sin EXECUTE; los motivos en anular y quitar';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 1) Sin cobrar, registrada por error: void_order con entry_error (D61)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  k        jsonb := pg_temp.setup(false);
  v_owner  uuid := pg_temp.mk_owner();
  v_adjust uuid := pg_temp.mk_staff(array['orders.view', 'orders.update_status', 'orders.adjust']);
  v_order  uuid;
  v_before jsonb;
  v_o      public.orders%rowtype;
  r        jsonb;
begin
  perform pg_temp.as_user(v_owner);
  v_order := pg_temp.ticket(k, 2, 1, false);
  if (select status from public.orders where id = v_order) <> 'preparando'
     or pg_temp.stock(k->>'ia') <> 19 or pg_temp.stock(k->>'ib') <> 19 then
    raise exception 'FALLA §1 (preparación): el ticket nace «preparando» y descuenta 1 de cada insumo';
  end if;
  v_before := pg_temp.snap(v_order);

  -- Quien anula con «Anular, corregir y dar cortesías» no la anula por error de registro.
  perform pg_temp.as_user(v_adjust);
  r := pg_temp.void(v_order, 'entry_error');
  if r->>'error' is distinct from 'forbidden' or r->>'message' not like '%solo el dueño%' then
    raise exception 'FALLA §1a: el personal con orders.adjust recibe forbidden: %', r;
  end if;
  -- El dueño con la contraseña de hace más de 5 minutos, tampoco.
  perform pg_temp.as_user(v_owner, 400);
  r := pg_temp.void(v_order, 'entry_error');
  if r->>'error' is distinct from 'password_required' then
    raise exception 'FALLA §1b: sin la contraseña de ahora, password_required: %', r;
  end if;
  if pg_temp.snap(v_order) <> v_before then
    raise exception 'FALLA §1b: lo rechazado no cambia nada';
  end if;

  perform pg_temp.as_user(v_owner);
  r := pg_temp.void(v_order, 'entry_error');
  select * into v_o from public.orders where id = v_order;
  if r->>'ok' is distinct from 'true' or (r->>'waste')::boolean is not false then
    raise exception 'FALLA §1c: el dueño la anula y no hay merma: %', r;
  end if;
  if pg_temp.stock(k->>'ia') <> 20 or pg_temp.stock(k->>'ib') <> 20
     or pg_temp.moves(v_order, 'merma') <> 0 or pg_temp.moves(v_order, 'devolucion') <> 2
     or exists (select 1 from public.inventory_movements m where m.order_id = v_order and m.kind = 'devolucion'
                  and (m.reason is distinct from 'Pedido registrado por error' or m.unit_cost <> 2)) then
    raise exception 'FALLA §1c: los insumos vuelven como devolución, al costo de la venta, y sin merma';
  end if;
  if v_o.status <> 'cancelada' or v_o.cancel_kind is distinct from 'void'
     or v_o.cancel_reason_code is distinct from 'entry_error' or v_o.stock_restored_at is null
     or public.order_can_undo(v_o) then
    raise exception 'FALLA §1c: anulada con su motivo, el stock marcado como devuelto y sin «Deshacer»: %', row_to_json(v_o);
  end if;
  if not exists (select 1 from public.audit_log a
                  where a.action = 'orders.voided' and a.target_id = v_order::text
                    and a.detail->>'reason_code' = 'entry_error' and a.detail->>'waste' = 'false') then
    raise exception 'FALLA §1c: la bitácora dice el motivo y que no hubo merma';
  end if;
  raise notice 'OK §1: sin cobrar y registrada por error, la anula solo el dueño con su contraseña; los insumos vuelven sin merma y no se deshace';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Guardia: con otro motivo, como antes
-- ---------------------------------------------------------------------
begin;
do $$
declare
  k        jsonb := pg_temp.setup(false);
  v_owner  uuid := pg_temp.mk_owner();
  v_adjust uuid := pg_temp.mk_staff(array['orders.view', 'orders.update_status', 'orders.adjust']);
  v_order  uuid;
  r        jsonb;
begin
  perform pg_temp.as_user(v_owner);
  v_order := pg_temp.ticket(k, 2, 1, false);
  perform pg_temp.as_user(v_adjust);
  r := pg_temp.void(v_order, 'restaurant_error');
  if r->>'ok' is distinct from 'true' or (r->>'waste')::boolean is not true
     or pg_temp.moves(v_order, 'merma') <> 2 or pg_temp.stock(k->>'ia') <> 19 or pg_temp.stock(k->>'ib') <> 19 then
    raise exception 'FALLA §2: con «Error del local» el personal con orders.adjust anula y lo usado va a merma: %', r;
  end if;
  raise notice 'OK §2: con otro motivo el personal con orders.adjust anula y lo usado va a merma, como antes';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Cobrada al crearla (F-246): la devolución por error de registro
-- ---------------------------------------------------------------------
begin;
do $$
declare
  k         jsonb := pg_temp.setup(false);
  v_owner   uuid := pg_temp.mk_owner();
  v_cashier uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm']);
  v_manager uuid := pg_temp.mk_staff(array['orders.view', 'payments.refund', 'orders.adjust']);
  v_order   uuid;
  v_total   numeric;
  v_req     jsonb;
  r         jsonb;
begin
  perform pg_temp.as_user(v_owner);
  v_order := pg_temp.ticket(k, 2, 1, true);
  v_total := (select total from public.orders where id = v_order);
  if (select status::text || '/' || payment_status::text from public.orders where id = v_order) <> 'preparando/pagada'
     or v_total <> 31.25 then
    raise exception 'FALLA §3 (preparación): cobrada al crearla nace «preparando» (F-246) y suma 31,25';
  end if;

  -- R1 sigue con cualquier otro motivo, y el mensaje nombra el error de registro.
  perform pg_temp.as_user(v_cashier);
  r := pg_temp.ask(v_order, 'other', 'PRUEBA el cliente se arrepintió');
  if r->>'error' is distinct from 'invalid_state' or r->>'message' not like '%no se devuelve el dinero%'
     or r->>'message' not like '%se registró por error%' then
    raise exception 'FALLA §3a: R1 con otro motivo: %', r;
  end if;
  v_req := pg_temp.ask(v_order, 'entry_error');
  if v_req->>'ok' is distinct from 'true' or v_req->>'kind' is distinct from 'void' then
    raise exception 'FALLA §3b: con la cocina empezada la caja pide la devolución por error de registro: %', v_req;
  end if;

  -- Un gerente con «Revertir cobros» y «Anular…» no la autoriza; sí la rechaza.
  perform pg_temp.as_user(v_manager);
  r := pg_temp.decide(v_req, true);
  if r->>'error' is distinct from 'forbidden' or r->>'message' not like '%solo el dueño%' then
    raise exception 'FALLA §3c: un gerente no autoriza la devolución por error de registro: %', r;
  end if;
  r := pg_temp.decide(v_req, false);
  if r->>'ok' is distinct from 'true'
     or (select status from public.refund_requests where id = (v_req->>'request_id')::uuid) <> 'rechazada'
     or (select payment_status::text || '/' || status::text from public.orders where id = v_order) <> 'pagada/preparando' then
    raise exception 'FALLA §3c: el gerente sí la rechaza con su nota y el pedido sigue: %', r;
  end if;

  -- Otra vez, y la autoriza el dueño.
  perform pg_temp.as_user(v_cashier);
  v_req := pg_temp.ask(v_order, 'entry_error');
  perform pg_temp.as_user(v_owner);
  r := pg_temp.decide(v_req, true);
  if r->>'ok' is distinct from 'true' or (r->>'waste')::boolean is not false then
    raise exception 'FALLA §3d: el dueño la autoriza y no hay merma: %', r;
  end if;
  if (select payment_status::text || '/' || status::text || '/' || cancel_kind || '/' || cancel_reason_code
        from public.orders where id = v_order) <> 'reembolsada/cancelada/void/entry_error'
     or pg_temp.stock(k->>'ia') <> 20 or pg_temp.stock(k->>'ib') <> 20 or pg_temp.moves(v_order, 'merma') <> 0
     or (select count(*) from public.order_refunds where order_id = v_order and kind = 'full' and amount = v_total) <> 1
     or (select status from public.refund_requests where id = (v_req->>'request_id')::uuid) <> 'autorizada' then
    raise exception 'FALLA §3d: devuelto entero, anulado con su motivo y los insumos de vuelta sin merma';
  end if;
  raise notice 'OK §3: cobrada al crearla, la caja pide la devolución por error de registro; un gerente no la autoriza (sí la rechaza) y el dueño sí: dinero devuelto e insumos sin merma';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Con factura: la nota de crédito por el camino de siempre
-- ---------------------------------------------------------------------
begin;
do $$
declare
  k       jsonb := pg_temp.setup(true);
  v_owner uuid := pg_temp.mk_owner();
  v_final uuid;
  v_data  uuid;
  v_order uuid;
  v_req   jsonb;
  r       jsonb;
begin
  -- Nada sale al SRI: sri_dispatch_now responde false sin llamar a jobs_post.
  perform set_config('ojo.sri_dispatched', '1', true);
  perform pg_temp.as_user(v_owner);
  v_final := pg_temp.ticket(k, 1, 1, true);
  v_data := pg_temp.ticket(k, 1, 1, true);
  -- La factura sale al final de la transacción del cobro (orders_auto_invoice, diferido).
  set constraints all immediate;
  set constraints all deferred;
  if (select count(*) from public.electronic_invoices where order_id in (v_final, v_data) and doc_type = '01') <> 2 then
    raise exception 'FALLA §4 (preparación): cada cobro debía facturarse';
  end if;
  perform pg_temp.as_user(null);
  update public.electronic_invoices set buyer_id_type = '05', buyer_id = '1710034065'
   where order_id = v_data and doc_type = '01';

  perform pg_temp.as_user(v_owner);
  foreach v_order in array array[v_final, v_data] loop
    v_req := pg_temp.ask(v_order, 'entry_error');
    r := pg_temp.decide(v_req, true);
    if v_req->>'ok' is distinct from 'true' or r->>'ok' is distinct from 'true' then
      raise exception 'FALLA §4: con factura, el dueño pide y autoriza la devolución por error de registro: % / %', v_req, r;
    end if;
  end loop;
  if (select string_agg(c.cause || '/' || c.status, ',') from public.credit_note_requests c where c.order_id = v_final)
       is distinct from 'cancelada/bloqueada'
     or not exists (select 1 from public.credit_note_requests c
                     where c.order_id = v_final and c.note like '%consumidor final%') then
    raise exception 'FALLA §4a: a consumidor final la solicitud queda bloqueada con la nota del SRI (F-24)';
  end if;
  if (select string_agg(c.cause || '/' || c.status, ',') from public.credit_note_requests c where c.order_id = v_data)
       is distinct from 'cancelada/pendiente' then
    raise exception 'FALLA §4b: con los datos del cliente la solicitud de nota de crédito queda pendiente';
  end if;
  raise notice 'OK §4: con factura, la anulación por error pide su nota de crédito como siempre: bloqueada a consumidor final y pendiente con datos';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) remove_unpaid_item: quitar sin cobrar un plato registrado por error o
--    que salió y el cliente no se queda (D62)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  k          jsonb := pg_temp.setup(false);
  v_owner    uuid := pg_temp.mk_owner();
  v_client   uuid := pg_temp.mk_client();
  v_staff    uuid := pg_temp.mk_staff(array['orders.view', 'orders.create', 'payments.confirm']);
  v_adjust   uuid := pg_temp.mk_staff(array['orders.view', 'orders.create', 'orders.adjust']);
  v_order    uuid;
  v_a        uuid;
  v_b        uuid;
  v_o        public.orders%rowtype;
  v_before   jsonb;
  v_share    numeric;
  v_refunded numeric;
  v_other    uuid;
  v_out      uuid;
  v_new      uuid;
  v_stock    numeric;
  v_p        jsonb;
  r          jsonb;
begin
  perform pg_temp.as_user(v_owner);
  v_order := pg_temp.ticket(k, 2, 1, false);
  v_a := pg_temp.line(v_order, k->>'a');
  v_b := pg_temp.line(v_order, k->>'b');
  select * into v_o from public.orders where id = v_order;
  if v_o.subtotal <> 28.75 or v_o.service_charge <> 2.50 or v_o.total <> 31.25 then
    raise exception 'FALLA §5 (preparación): 2 × 11,50 + 5,75 = 28,75 más 2,50 de servicio: % / % / %',
      v_o.subtotal, v_o.service_charge, v_o.total;
  end if;
  v_before := pg_temp.snap(v_order);

  -- (a) Quién: sin sesión y un cliente, forbidden, antes de buscar el pedido
  -- (uno que existe y uno que no les responden lo mismo).
  perform pg_temp.as_user(null);
  r := pg_temp.remove(v_order, v_b, 1);
  if r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §5a: sin sesión, forbidden: %', r;
  end if;
  perform pg_temp.as_user(v_client);
  foreach v_new in array array[v_order, gen_random_uuid()] loop
    r := pg_temp.remove(v_new, v_b, 1);
    if r->>'error' is distinct from 'forbidden' or r->>'message' is distinct from 'Solo el personal del local quita platos.' then
      raise exception 'FALLA §5a: un cliente recibe forbidden, exista o no el pedido: %', r;
    end if;
  end loop;
  -- Con la cocina empezada, el error de registro (sin merma) solo el dueño,
  -- aun con «Anular, corregir y dar cortesías».
  foreach v_new in array array[v_staff, v_adjust] loop
    perform pg_temp.as_user(v_new);
    r := pg_temp.remove(v_order, v_b, 1);
    if r->>'error' is distinct from 'forbidden' or r->>'message' not like '%solo el dueño%' then
      raise exception 'FALLA §5a: el personal no quita por error de registro con la cocina empezada: %', r;
    end if;
  end loop;
  -- «Salió otro plato» (a merma), sin «Anular, corregir y dar cortesías», tampoco.
  perform pg_temp.as_user(v_staff);
  r := pg_temp.remove(v_order, v_b, 1, 'wrong_dish');
  if r->>'error' is distinct from 'forbidden' or r->>'message' not like '%Anular, corregir y dar cortesías%' then
    raise exception 'FALLA §5a: sin orders.adjust, «Salió otro plato» recibe forbidden: %', r;
  end if;
  if pg_temp.snap(v_order) <> v_before then
    raise exception 'FALLA §5a: lo rechazado no cambia nada';
  end if;

  -- (b) La forma, antes de castear, y el motivo.
  perform pg_temp.as_user(v_owner);
  foreach v_p in array array[null::jsonb, '[]'::jsonb] loop
    r := public.remove_unpaid_item(v_p);
    if r->>'error' is distinct from 'invalid_input' then
      raise exception 'FALLA §5b: % → invalid_input: %', v_p, r;
    end if;
  end loop;
  r := public.remove_unpaid_item(jsonb_build_object('order_id', 'x', 'item_id', v_b, 'quantity', 1,
                                                    'reason_code', 'entry_error'));
  if r->>'error' is distinct from 'not_found' then
    raise exception 'FALLA §5b: un pedido que no es uuid → not_found: %', r;
  end if;
  r := pg_temp.remove(v_order, v_b, 1, 'other');
  if r->>'error' is distinct from 'invalid_input' or r->>'message' not like '%Salió otro plato%' then
    raise exception 'FALLA §5b: sin cobrar solo se quita por error de registro o porque salió otro plato: %', r;
  end if;
  foreach v_p in array array['"customer_request"'::jsonb, '"rejected_replacement"'::jsonb, 'null'::jsonb] loop
    r := pg_temp.remove(v_order, v_b, 1, v_p #>> '{}');
    if r->>'error' is distinct from 'invalid_input' then
      raise exception 'FALLA §5b: el motivo % no vale sin cobrar: %', v_p, r;
    end if;
  end loop;
  r := pg_temp.remove(v_order, gen_random_uuid(), 1);
  if r->>'error' is distinct from 'not_found' then
    raise exception 'FALLA §5b: un plato que no está en la orden → not_found: %', r;
  end if;
  r := pg_temp.remove(v_order, v_b, 2);
  if r->>'error' is distinct from 'invalid_input' or r->>'message' is distinct from 'Elige cuántos quitar: de 1 a 1.' then
    raise exception 'FALLA §5b: más de lo que hay → invalid_input: %', r;
  end if;
  r := public.remove_unpaid_item(jsonb_build_object('order_id', v_order, 'item_id', v_b, 'quantity', 'uno',
                                                    'reason_code', 'entry_error'));
  if r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §5b: una cantidad que no es número → invalid_input: %', r;
  end if;
  if pg_temp.snap(v_order) <> v_before then
    raise exception 'FALLA §5b: lo rechazado no cambia nada';
  end if;

  -- (c) El dueño quita B, registrado por error: la línea queda «quitada»,
  -- bajan el plato y su parte del servicio, el insumo vuelve sin merma y no
  -- hay dinero devuelto.
  v_share := public.order_service_share(v_order, (k->>'b')::uuid, 1, 5.75);
  v_refunded := coalesce((public.finance_losses(pg_temp.today(), pg_temp.today())
                            ->'kinds'->'removal'->>'refunded')::numeric, 0);
  r := pg_temp.remove(v_order, v_b, 1);
  select * into v_o from public.orders where id = v_order;
  if r->>'ok' is distinct from 'true' or (r->>'amount')::numeric <> 5.75 + v_share or v_share <> 0.50
     or (r->>'waste')::boolean is not false then
    raise exception 'FALLA §5c: el dueño quita B: 5,75 más 0,50 de servicio, sin merma: % (parte %)', r, v_share;
  end if;
  if (select line_kind::text || '/' || subtotal::text from public.order_items where id = v_b) <> 'quitada/0.00'
     or v_o.subtotal <> 23.00 or v_o.service_charge <> 2.00 or v_o.total <> 25.00
     or v_o.total <> v_o.subtotal + v_o.service_charge or 31.25 - v_o.total <> (r->>'amount')::numeric
     or v_o.status <> 'preparando' or v_o.payment_status <> 'pendiente' then
    raise exception 'FALLA §5c: la línea «quitada» a 0 y el pedido 23,00 + 2,00 = 25,00, sin cobrar y en la cocina: % / % / %',
      v_o.subtotal, v_o.service_charge, v_o.total;
  end if;
  if pg_temp.stock(k->>'ib') <> 20 or pg_temp.moves(v_order, 'merma') <> 0
     or (select count(*) from public.inventory_movements m
          where m.order_id = v_order and m.kind = 'devolucion' and m.inventory_item_id = (k->>'ib')::uuid
            and m.reason = 'Plato registrado por error') <> 1
     or (v_o.stock_consumed->>(k->>'ib'))::numeric <> 0 then
    raise exception 'FALLA §5c: el insumo B vuelve como devolución, sin merma, y ya no cuenta como descontado';
  end if;
  if (select count(*) from public.order_adjustments a
       where a.order_id = v_order and a.order_item_id = v_b and a.kind = 'removal' and a.status = 'aplicado'
         and a.quantity = 1 and a.refund_request_id is null and a.amount = 0 and a.service_share = 0
         and a.reason_code = 'entry_error' and a.authorized_by = v_owner) <> 1 then
    raise exception 'FALLA §5c: el ajuste del plato quitado, sin solicitud y sin dinero devuelto';
  end if;
  if (select count(*) from public.order_events e
       where e.order_id = v_order and e.event = 'ajuste' and e.reason_code = 'entry_error'
         and e.total = (r->>'amount')::numeric
         and e.note = 'Quitado 1× PRUEBA D61 plato B (sin cobrar)') <> 1 then
    raise exception 'FALLA §5c: el evento «ajuste» dice lo quitado sin cobrar y su motivo';
  end if;
  if (select count(*) from public.audit_log a
       where a.action = 'orders.item_removed_unpaid' and a.target_id = v_order::text
         and a.detail->>'reason_code' = 'entry_error' and (a.detail->>'quantity')::int = 1
         and a.detail->>'waste' = 'false' and (a.detail->>'amount')::numeric = (r->>'amount')::numeric
         and (a.detail->>'total_before')::numeric = 31.25 and (a.detail->>'total_after')::numeric = 25.00) <> 1
     or public.audit_action_area('orders.item_removed_unpaid') <> 'orders' then
    raise exception 'FALLA §5c: la bitácora orders.item_removed_unpaid, sin merma, en el área de Órdenes';
  end if;
  if exists (select 1 from public.refund_requests where order_id = v_order)
     or exists (select 1 from public.order_refunds where order_id = v_order)
     or coalesce((public.finance_losses(pg_temp.today(), pg_temp.today())
                   ->'kinds'->'removal'->>'refunded')::numeric, 0) <> v_refunded then
    raise exception 'FALLA §5c: sin cobro no hay solicitud, ni devolución, ni dinero devuelto en Pérdidas';
  end if;

  -- (d) Quitar lo que queda deja la orden sin platos: no.
  r := pg_temp.remove(v_order, v_a, 2, 'wrong_dish');
  if r->>'error' is distinct from 'invalid_state' or r->>'message' not like '%Agregar platos%'
     or r->>'message' not like '%Cancelar pedido%' then
    raise exception 'FALLA §5d: la orden no se queda sin platos: %', r;
  end if;
  -- (e) Salió otro plato: quien tiene «Anular, corregir y dar cortesías»
  -- quita 1 de los 2 A; la línea baja a 1 y lo usado queda como merma (el
  -- insumo no vuelve).
  perform pg_temp.as_user(v_adjust);
  r := pg_temp.remove(v_order, v_a, 1, 'wrong_dish');
  select * into v_o from public.orders where id = v_order;
  if r->>'ok' is distinct from 'true' or (r->>'waste')::boolean is not true
     or (select quantity::text || '/' || subtotal::text || '/' || line_kind::text
           from public.order_items where id = v_a) <> '1/11.50/normal'
     or v_o.subtotal <> 11.50 or v_o.service_charge <> 1.00 or v_o.total <> 12.50 then
    raise exception 'FALLA §5e: «Salió otro plato» quita 1 de 2 A, con merma, y deja 11,50 + 1,00: % (% / % / %)', r,
      v_o.subtotal, v_o.service_charge, v_o.total;
  end if;
  if pg_temp.stock(k->>'ia') <> 19
     or (select count(*) from public.inventory_movements m
          where m.order_id = v_order and m.kind = 'merma' and m.inventory_item_id = (k->>'ia')::uuid
            and m.quantity = -0.5 and m.reason = 'Merma: plato quitado ya preparado') <> 1
     or (v_o.stock_consumed->>(k->>'ia'))::numeric <> 0.5 then
    raise exception 'FALLA §5e: lo usado de A queda como merma (el stock sigue en 19) y el pedido descontó 0,5';
  end if;
  if (select count(*) from public.order_adjustments a
       where a.order_id = v_order and a.order_item_id = v_a and a.kind = 'removal' and a.reason_code = 'wrong_dish'
         and a.amount = 0 and a.service_share = 0 and a.refund_request_id is null and a.authorized_by = v_adjust) <> 1
     or (select count(*) from public.order_events e
          where e.order_id = v_order and e.event = 'ajuste' and e.reason_code = 'wrong_dish'
            and e.note = 'Quitado 1× PRUEBA D61 plato A (sin cobrar)') <> 1
     or (select count(*) from public.audit_log a
          where a.action = 'orders.item_removed_unpaid' and a.target_id = v_order::text
            and a.detail->>'reason_code' = 'wrong_dish' and a.detail->>'waste' = 'true') <> 1 then
    raise exception 'FALLA §5e: el ajuste, el evento y la bitácora dicen «Salió otro plato» y que hubo merma';
  end if;

  -- (f) Ya cobrada, no: es «Quitar un plato» con devolución.
  perform pg_temp.as_user(null);
  update public.orders set payment_status = 'pagada', paid_at = now() where id = v_order;
  perform pg_temp.as_user(v_owner);
  r := pg_temp.remove(v_order, v_a, 1);
  if r->>'error' is distinct from 'invalid_state' or r->>'message' not like '%ya está cobrada%' then
    raise exception 'FALLA §5f: una orden cobrada no se cambia sin cobrar: %', r;
  end if;

  -- (g) La contraseña de hace más de 5 minutos.
  v_other := pg_temp.ticket(k, 1, 1, false);
  v_before := pg_temp.snap(v_other);
  perform pg_temp.as_user(v_owner, 400);
  r := pg_temp.remove(v_other, pg_temp.line(v_other, k->>'b'), 1);
  if r->>'error' is distinct from 'password_required' or pg_temp.snap(v_other) <> v_before then
    raise exception 'FALLA §5g: sin la contraseña de ahora, password_required y nada cambia: %', r;
  end if;

  -- (h) La regla de «Agregar platos»: lo que ya salió de la cocina, no.
  perform pg_temp.as_user(v_owner);
  v_out := pg_temp.ticket(k, 1, 1, false, 'para_llevar');
  perform pg_temp.as_user(null);
  update public.orders set status = 'retirada' where id = v_out;
  perform pg_temp.as_user(v_owner);
  v_before := pg_temp.snap(v_out);
  r := pg_temp.remove(v_out, pg_temp.line(v_out, k->>'b'), 1);
  if r->>'error' is distinct from 'invalid_state'
     or r->>'message' is distinct from (select public.order_items_blocker(o) from public.orders o where o.id = v_out)
     or pg_temp.snap(v_out) <> v_before then
    raise exception 'FALLA §5h: con la regla de «Agregar platos», lo que salió de la cocina no se cambia: %', r;
  end if;

  -- (i) Una orden que la cocina todavía no empezó: no salió ningún plato, y
  -- el error de registro lo autoriza quien anula (nadie tiene que afirmarlo).
  v_new := pg_temp.ticket(k, 1, 1, false, 'restaurante', 'nueva');
  if public.order_kitchen_started((select o from public.orders o where o.id = v_new)) then
    raise exception 'FALLA §5i (preparación): la orden «nueva» no empezó en la cocina';
  end if;
  perform pg_temp.as_user(v_adjust);
  v_before := pg_temp.snap(v_new);
  r := pg_temp.remove(v_new, pg_temp.line(v_new, k->>'b'), 1, 'wrong_dish');
  if r->>'error' is distinct from 'invalid_state' or r->>'message' not like '%todavía no empezó%'
     or pg_temp.snap(v_new) <> v_before then
    raise exception 'FALLA §5i: en una orden que la cocina no empezó, «Salió otro plato» no: %', r;
  end if;
  v_stock := pg_temp.stock(k->>'ib');
  r := pg_temp.remove(v_new, pg_temp.line(v_new, k->>'b'), 1);
  if r->>'ok' is distinct from 'true' or (r->>'waste')::boolean is not false
     or pg_temp.stock(k->>'ib') <> v_stock + 1 or pg_temp.moves(v_new, 'merma') <> 0 then
    raise exception 'FALLA §5i: sin la cocina empezada, quien anula quita el plato registrado por error y vuelve sin merma: %', r;
  end if;
  raise notice 'OK §5: sin cobrar, el plato registrado por error lo quita sin merma solo el dueño (con la cocina empezada) y el que salió y el cliente no se queda lo quita quien anula, como merma; baja el total con su servicio y no hay dinero devuelto; lo último, lo cobrado, la contraseña vieja y lo que salió de la cocina, no';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) Cobrada: el plato registrado por error, en dos pasos
-- ---------------------------------------------------------------------
begin;
do $$
declare
  k         jsonb := pg_temp.setup(false);
  v_owner   uuid := pg_temp.mk_owner();
  v_cashier uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm']);
  v_manager uuid := pg_temp.mk_staff(array['orders.view', 'payments.refund', 'orders.adjust']);
  v_order   uuid;
  v_b       uuid;
  v_req     jsonb;
  r         jsonb;
begin
  perform pg_temp.as_user(v_owner);
  v_order := pg_temp.ticket(k, 2, 1, true);
  v_b := pg_temp.line(v_order, k->>'b');
  perform pg_temp.as_user(v_cashier);
  v_req := public.request_item_removal(jsonb_build_object('order_id', v_order, 'item_id', v_b, 'quantity', 1,
                                                          'reason_code', 'entry_error'));
  if v_req->>'ok' is distinct from 'true' or (v_req->>'amount')::numeric <> 6.25 then
    raise exception 'FALLA §6a: cobrada, la caja pide quitar el plato por error de registro (5,75 + 0,50): %', v_req;
  end if;
  perform pg_temp.as_user(v_manager);
  r := pg_temp.decide(v_req, true);
  if r->>'error' is distinct from 'forbidden' or r->>'message' not like '%solo el dueño%' then
    raise exception 'FALLA §6b: un gerente no lo autoriza: %', r;
  end if;
  perform pg_temp.as_user(v_owner);
  r := pg_temp.decide(v_req, true);
  if r->>'ok' is distinct from 'true' or (r->>'waste')::boolean is not false then
    raise exception 'FALLA §6c: el dueño lo autoriza y no hay merma: %', r;
  end if;
  if pg_temp.stock(k->>'ib') <> 20 or pg_temp.moves(v_order, 'merma') <> 0
     or (select count(*) from public.inventory_movements m
          where m.order_id = v_order and m.kind = 'devolucion' and m.reason = 'Plato registrado por error') <> 1
     or (select count(*) from public.order_adjustments a
          where a.order_id = v_order and a.kind = 'removal' and a.refund_request_id = (v_req->>'request_id')::uuid
            and a.amount = 6.25 and a.service_share = 0.50) <> 1
     or (select count(*) from public.order_refunds where order_id = v_order and kind = 'partial' and amount = 6.25) <> 1
     or (select total from public.orders where id = v_order) <> 25.00 then
    raise exception 'FALLA §6c: el insumo vuelve sin merma y la devolución parcial queda con su solicitud';
  end if;
  raise notice 'OK §6: cobrada, la caja pide quitar el plato por error de registro; un gerente no lo autoriza y el dueño sí: devolución parcial e insumo sin merma';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) Cobrada: «Salió otro plato» en dos pasos (falla del local, a merma)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  k         jsonb := pg_temp.setup(false);
  v_owner   uuid := pg_temp.mk_owner();
  v_cashier uuid := pg_temp.mk_staff(array['orders.view', 'payments.confirm']);
  v_manager uuid := pg_temp.mk_staff(array['orders.view', 'payments.refund', 'orders.adjust']);
  v_order   uuid;
  v_b       uuid;
  v_req     jsonb;
  r         jsonb;
begin
  perform pg_temp.as_user(v_owner);
  v_order := pg_temp.ticket(k, 2, 1, true);
  v_b := pg_temp.line(v_order, k->>'b');
  perform pg_temp.as_user(v_cashier);
  v_req := public.request_item_removal(jsonb_build_object('order_id', v_order, 'item_id', v_b, 'quantity', 1,
                                                          'reason_code', 'wrong_dish'));
  if v_req->>'ok' is distinct from 'true' or (v_req->>'amount')::numeric <> 6.25 then
    raise exception 'FALLA §7a: cobrada, la caja pide quitar el plato que salió equivocado (5,75 + 0,50): %', v_req;
  end if;
  perform pg_temp.as_user(v_manager);
  r := pg_temp.decide(v_req, true);
  if r->>'ok' is distinct from 'true' or (r->>'waste')::boolean is not true then
    raise exception 'FALLA §7b: un gerente lo autoriza y lo usado queda como merma: %', r;
  end if;
  if pg_temp.stock(k->>'ib') <> 19 or pg_temp.moves(v_order, 'merma', k->>'ib') <> 1
     or (select count(*) from public.order_refunds where order_id = v_order and kind = 'partial' and amount = 6.25) <> 1
     or (select total from public.orders where id = v_order) <> 25.00 then
    raise exception 'FALLA §7b: la devolución parcial y el insumo B como merma (el stock no vuelve)';
  end if;
  raise notice 'OK §7: cobrada, «Salió otro plato» lo pide la caja y lo autoriza un gerente: devolución parcial y lo usado como merma';
end $$;
rollback;
