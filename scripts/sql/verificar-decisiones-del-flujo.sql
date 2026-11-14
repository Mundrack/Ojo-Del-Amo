-- =====================================================================
-- Las decisiones chicas del flujo (B6.6 del plan de cierre, migración
-- 20261024035000, docs/03) · pruebas como postgres (CI). Cada bloque va en
-- una transacción que se deshace. El historial sin contacto (la vista
-- order_history y las policies) lo prueba verificar-ordenes-historial.sql.
--
-- 1) reopen_order (F-46): vuelve a la cocina un pedido entregado, listo o
--    en camino con un motivo de la lista «reopen» (y nota con «Otro»); el
--    motivo queda en su evento y en la bitácora; no el público, ni quien no
--    cambia estados, ni otra sucursal; el dueño, sí; no desde «Nueva», la
--    cocina, lo cancelado ni lo «No retirado»; a un cliente, un pedido que
--    existe y uno que no le responden lo mismo, y el personal no toca lo
--    cerrado de días anteriores (F-94). Desde D94 (F-268, migración
--    20261030105000) un domicilio en camino o entregado no vuelve, tampoco
--    con el dueño: los casos de §1c y §1e que usaban un domicilio pasan a
--    otros tipos y §1f prueba la regla nueva.
-- 2) Por la API (un PATCH), un pedido entregado, listo o en camino no vuelve
--    a la cocina, y la marca de «No retirado» no se toca (desde D51, migración
--    20261029110000, la frena el privilegio por columna: por la API solo se
--    cambia el estado).
-- 3) close_not_picked_up (R1): un pedido para llevar pagado, en la cocina o
--    listo, se cierra entregado con la marca, el motivo en su evento y la
--    bitácora; no sin cobrar, de otro tipo, en otro estado, con una
--    devolución pedida ni sin permiso; el stock no se mueve.
-- 4) F-52: un borrador borrado deja su foto (con sus líneas) en
--    deleted_rows y en la bitácora solo la referencia; lo que se rehace solo
--    (un asiento automático, el borrador del cierre, las líneas calculadas
--    de una salida) y lo creado y borrado en la misma transacción no dejan
--    foto (F-97); la conservación borra la foto de RRHH vencida y deja lo
--    demás, también lo de una persona retenida por un juicio (F-98).
-- 5) track_orders_v2: el enlace vale 30 días (una reserva, desde su fecha) y
--    dice si se cerró como «No retirado».
-- 6) Los permisos de las funciones nuevas.
-- 7) F-93 (Q-B6.10, migración 20261027220000): order_delivered_paid dice a
--    la tarjeta si un cobro ya pasó por «Entregado», solo al personal.
-- =====================================================================
\set ON_ERROR_STOP on

-- Claims de una sesión (null = el público).
create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'b66-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una cuenta del personal activa con el rol del sistema p_key en p_branch.
create or replace function pg_temp.mk_staff(p_key text, p_branch uuid)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'b66-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'CI B6.6', 'b66-' || v_id || '@ci.test', 'active', false);
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, (select id from public.roles where system_key = p_key limit 1), p_branch);
  return v_id;
end $$;
-- Un cliente con cuenta (handle_new_user le da el rol «cliente»).
create or replace function pg_temp.mk_client() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'b66-cliente-' || v_id || '@ci.test');
  return v_id;
end $$;
create or replace function pg_temp.main() returns uuid language sql as $$
  select id from public.branches where is_default limit 1;
$$;
-- Un pedido de p_type en p_status, cobrado o no, con un plato.
create or replace function pg_temp.mk_order(p_type text, p_status text, p_paid boolean default true,
                                           p_branch uuid default null, p_at timestamptz default now())
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.orders (customer_name, customer_phone, order_type, status, payment_status, payment_method,
                             subtotal, total, address, paid_at, created_at, branch_id, reservation_at, people_count)
  values ('CI B6.6', '0990000066', p_type::public.order_type, p_status::public.order_status,
          case when p_paid then 'pagada' else 'pendiente' end::public.payment_status, 'efectivo', 12, 12,
          case when p_type = 'domicilio' then 'Calle B6.6' end, case when p_paid then p_at end, p_at,
          coalesce(p_branch, pg_temp.main()),
          case when p_type = 'reserva' then p_at + interval '2 days' end,
          case when p_type = 'reserva' then 2 end)
  returning id into v_id;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_id, 'CI B6.6 plato', 1, 12, 12);
  return v_id;
end $$;
-- El último evento del pedido: {to_status, reason_code, note}.
create or replace function pg_temp.last_event(p_order uuid) returns jsonb language sql as $$
  select jsonb_build_object('to', e.to_status, 'reason', e.reason_code, 'note', e.note)
    from public.order_events e where e.order_id = p_order order by e.id desc limit 1;
$$;
create or replace function pg_temp.audit(p_action text, p_order uuid) returns jsonb language sql as $$
  select detail from public.audit_log where action = p_action and target_id = p_order::text
   order by id desc limit 1;
$$;

-- 1) Volver a la cocina con motivo ----------------------------------------
begin;
do $$
declare
  v_other   uuid;
  v_cashier uuid := pg_temp.mk_staff('cashier', pg_temp.main());
  v_emp     uuid := pg_temp.mk_staff('employee', pg_temp.main());
  v_owner   uuid := pg_temp.mk_admin();
  v_far     uuid;
  v_o       uuid;
  v_old     uuid;
  v_r       jsonb;
  v_ev      jsonb;
  c         record;
begin
  insert into public.branches (legal_entity_id, name, address, city)
  values ((select legal_entity_id from public.branches where id = pg_temp.main()), 'CI B6.6 otra', 'Calle 66', 'Quito')
  returning id into v_other;
  v_far := pg_temp.mk_staff('cashier', v_other);
  v_o := pg_temp.mk_order('domicilio', 'entregado');

  -- a) El público y los datos que no sirven.
  perform pg_temp.as_user(null);
  v_r := public.reopen_order(jsonb_build_object('order_id', v_o, 'reason_code', 'status_by_mistake'));
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §1a: el público volvió un pedido a la cocina: %', v_r;
  end if;
  perform pg_temp.as_user(v_cashier);
  for c in select * from (values
      (null::jsonb, 'invalid_input', 'sin datos'),
      ('[]'::jsonb, 'invalid_input', 'no es un objeto'),
      (jsonb_build_object('order_id', 'x', 'reason_code', 'status_by_mistake'), 'invalid_input', 'el pedido no es un uuid'),
      (jsonb_build_object('order_id', v_o, 'reason_code', 'no_existe'), 'invalid_input', 'motivo fuera de la lista'),
      (jsonb_build_object('order_id', v_o, 'reason_code', 'customer_request'), 'invalid_input', 'motivo de otra acción'),
      (jsonb_build_object('order_id', v_o), 'invalid_input', 'sin motivo'),
      (jsonb_build_object('order_id', v_o, 'reason_code', 'other'), 'invalid_input', '«Otro» sin nota'),
      (jsonb_build_object('order_id', v_o, 'reason_code', 'other', 'note', ' ab '), 'invalid_input', '«Otro» con nota corta'),
      (jsonb_build_object('order_id', gen_random_uuid(), 'reason_code', 'status_by_mistake'), 'not_found', 'un pedido que no existe')
    ) as t(p, err, label) loop
    v_r := public.reopen_order(c.p);
    if v_r->>'error' is distinct from c.err then
      raise exception 'FALLA §1a (%): responde % y debe responder %', c.label, v_r, c.err;
    end if;
  end loop;

  -- b) Sin el permiso de cambiar estados, o en otra sucursal: no.
  for c in select * from (values (v_emp, 'el Empleado (orders.view)'), (v_far, 'la caja de otra sucursal')) as t(uid, label) loop
    perform pg_temp.as_user(c.uid);
    v_r := public.reopen_order(jsonb_build_object('order_id', v_o, 'reason_code', 'status_by_mistake'));
    if v_r->>'error' is distinct from 'forbidden' then
      raise exception 'FALLA §1b (%): %', c.label, v_r;
    end if;
  end loop;
  if (select status from public.orders where id = v_o) <> 'entregado' then
    raise exception 'FALLA §1b: el pedido cambió con una respuesta de error';
  end if;
  -- F-94: a un cliente, un pedido que existe y uno que no le responden lo
  -- mismo; y el personal no actúa sobre un pedido cerrado de días anteriores
  -- (no lo ve en Órdenes): «no existe».
  perform pg_temp.as_user(pg_temp.mk_client());
  if public.reopen_order(jsonb_build_object('order_id', v_o, 'reason_code', 'status_by_mistake'))->>'error'
       is distinct from 'forbidden'
     or public.reopen_order(jsonb_build_object('order_id', gen_random_uuid(), 'reason_code', 'status_by_mistake'))->>'error'
       is distinct from 'forbidden' then
    raise exception 'FALLA §1b: a un cliente le responde distinto un pedido que existe y uno que no';
  end if;
  -- D94: un domicilio entregado ya no vuelve a la cocina (§1f); lo de días
  -- anteriores se prueba con un pedido para llevar.
  v_old := pg_temp.mk_order('para_llevar', 'entregado', true, null, now() - interval '3 days');
  perform pg_temp.as_user(v_cashier);
  v_r := public.reopen_order(jsonb_build_object('order_id', v_old, 'reason_code', 'status_by_mistake'));
  if v_r->>'error' is distinct from 'not_found' then
    raise exception 'FALLA §1b: la caja volvió a la cocina un pedido cerrado hace 3 días: %', v_r;
  end if;
  raise notice 'OK §1a-b: el público, un cliente, los datos que no sirven, quien no cambia estados, otra sucursal y lo cerrado de otros días no vuelven un pedido a la cocina';

  -- c) Entregado o listo vuelve, con el motivo en el evento y la bitácora.
  --    D94: el domicilio entregado y el «en camino» ya no vuelven (§1f); los
  --    mismos motivos van con una mesa y una reserva servidas.
  perform pg_temp.as_user(v_cashier);
  for c in select * from (values
      ('restaurante', 'entregado', 'status_by_mistake', null::text),
      ('para_llevar', 'retirada', 'items_missing', null),
      ('reserva', 'entregado', 'other', 'Volvió por la bebida')
    ) as t(kind, status, code, note) loop
    v_o := pg_temp.mk_order(c.kind, c.status);
    v_r := public.reopen_order(jsonb_build_object('order_id', v_o, 'reason_code', c.code, 'note', c.note));
    if not coalesce((v_r->>'ok')::boolean, false) then
      raise exception 'FALLA §1c (% %): %', c.kind, c.status, v_r;
    end if;
    if (select status from public.orders where id = v_o) <> 'preparando' then
      raise exception 'FALLA §1c (%): el pedido no volvió a la cocina', c.status;
    end if;
    v_ev := pg_temp.last_event(v_o);
    if v_ev->>'to' is distinct from 'preparando' or v_ev->>'reason' is distinct from c.code
       or v_ev->>'note' is distinct from c.note then
      raise exception 'FALLA §1c (%): el evento dice % y debe decir preparando, %, %', c.status, v_ev, c.code, c.note;
    end if;
    v_r := pg_temp.audit('orders.reopened', v_o);
    if v_r->>'reason_code' is distinct from c.code or v_r->>'from' is distinct from c.status then
      raise exception 'FALLA §1c (%): la bitácora dice %', c.status, v_r;
    end if;
    -- El motivo no se queda pegado a la sesión: el próximo cambio va sin él.
    if coalesce(current_setting('ojo.order_reason', true), '') <> '' then
      raise exception 'FALLA §1c: ojo.order_reason quedó en «%»', current_setting('ojo.order_reason', true);
    end if;
  end loop;
  raise notice 'OK §1c: lo entregado y lo listo vuelven a la cocina, con el motivo en su evento y en la bitácora';

  -- d) Desde otro estado, o un «No retirado», no.
  for c in select * from (values ('para_llevar', 'nueva'), ('para_llevar', 'preparando'), ('para_llevar', 'cancelada')) as t(kind, status) loop
    v_o := pg_temp.mk_order(c.kind, c.status, false);
    v_r := public.reopen_order(jsonb_build_object('order_id', v_o, 'reason_code', 'status_by_mistake'));
    if v_r->>'error' is distinct from 'invalid_state' then
      raise exception 'FALLA §1d (%): %', c.status, v_r;
    end if;
  end loop;
  v_o := pg_temp.mk_order('para_llevar', 'retirada');
  v_r := public.close_not_picked_up(jsonb_build_object('order_id', v_o));
  v_r := public.reopen_order(jsonb_build_object('order_id', v_o, 'reason_code', 'status_by_mistake'));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §1d (No retirado): %', v_r;
  end if;

  -- e) El dueño, sí. D94: con una mesa servida de la otra sucursal (un
  --    domicilio entregado ya no vuelve, §1f).
  perform pg_temp.as_user(v_owner);
  v_o := pg_temp.mk_order('restaurante', 'entregado', true, v_other);
  v_r := public.reopen_order(jsonb_build_object('order_id', v_o, 'reason_code', 'status_by_mistake'));
  if not coalesce((v_r->>'ok')::boolean, false) then
    raise exception 'FALLA §1e: el dueño no pudo volver un pedido a la cocina: %', v_r;
  end if;
  v_r := public.reopen_order(jsonb_build_object('order_id', v_old, 'reason_code', 'status_by_mistake'));
  if not coalesce((v_r->>'ok')::boolean, false) then
    raise exception 'FALLA §1e: el dueño no pudo volver a la cocina un pedido de hace 3 días: %', v_r;
  end if;
  raise notice 'OK §1d-e: desde «Nueva», la cocina, lo cancelado o un «No retirado» no; el dueño, en cualquier sucursal y de cualquier día, sí';

  -- f) D94 (F-268): un domicilio que ya salió no vuelve, ni con la caja ni
  --    con el dueño, y su estado no cambia.
  for c in select * from (values (v_cashier, 'motorizado'), (v_cashier, 'entregado'),
                                 (v_owner, 'motorizado'), (v_owner, 'entregado')) as t(uid, status) loop
    v_o := pg_temp.mk_order('domicilio', c.status);
    perform pg_temp.as_user(c.uid);
    v_r := public.reopen_order(jsonb_build_object('order_id', v_o, 'reason_code', 'items_missing'));
    if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%no vuelve a la cocina%'
       or (select status from public.orders where id = v_o)::text <> c.status then
      raise exception 'FALLA §1f (domicilio %): %', c.status, v_r;
    end if;
  end loop;
  raise notice 'OK §1f: un domicilio en camino o entregado no vuelve a la cocina, ni con la caja ni con el dueño (D94)';
end $$;
rollback;

-- 2) Por la API, no -----------------------------------------------------------
begin;
do $$
declare
  v_cashier uuid := pg_temp.mk_staff('cashier', pg_temp.main());
  v_owner   uuid := pg_temp.mk_admin();
  v_o       uuid;
  c         record;
begin
  for c in select * from (values ('domicilio', 'entregado'), ('para_llevar', 'retirada'), ('domicilio', 'motorizado')) as t(kind, status) loop
    v_o := pg_temp.mk_order(c.kind, c.status);
    perform pg_temp.as_user(v_cashier);
    set local role authenticated;
    begin
      update public.orders set status = 'preparando' where id = v_o;
      reset role;
      raise exception 'FALLA §2: un PATCH volvió un pedido % a la cocina sin motivo', c.status;
    exception when insufficient_privilege then
      reset role;
      if sqlerrm not like '%Volver a la cocina%' then
        raise exception 'FALLA §2 (%): lo frenó otra regla: %', c.status, sqlerrm;
      end if;
    end;
  end loop;
  -- La marca: ni el personal ni el dueño (a él no lo frena orders_staff_guard).
  -- D51 (20261029110000): por la API solo se cambia `status`, así que la
  -- frena el privilegio por columna antes que orders_action_guard (que sigue
  -- como defensa en profundidad): se mira ese mensaje.
  v_o := pg_temp.mk_order('para_llevar', 'retirada');
  for c in select * from (values (v_cashier, 'la caja'), (v_owner, 'el dueño')) as t(uid, label) loop
    perform pg_temp.as_user(c.uid);
    set local role authenticated;
    begin
      update public.orders set not_picked_up_at = now() where id = v_o;
      reset role;
      raise exception 'FALLA §2: un PATCH de % puso la marca de «No retirado»', c.label;
    exception when insufficient_privilege then
      reset role;
      if sqlerrm not like 'permission denied for table orders%' then
        raise exception 'FALLA §2 (marca, %): lo frenó otra regla: %', c.label, sqlerrm;
      end if;
    end;
  end loop;
  perform pg_temp.as_user(v_cashier);
  -- Lo de siempre sigue: la cocina avanza un pedido por la API.
  v_o := pg_temp.mk_order('para_llevar', 'preparando');
  set local role authenticated;
  update public.orders set status = 'retirada' where id = v_o;
  reset role;
  if (select status from public.orders where id = v_o) <> 'retirada' then
    raise exception 'FALLA §2: la cocina ya no avanza un pedido por la API';
  end if;
  raise notice 'OK §2: por la API un pedido entregado, listo o en camino no vuelve a la cocina y la marca de «No retirado» no se toca; avanzar sigue igual';
end $$;
rollback;

-- 3) «No retirado» --------------------------------------------------------------
begin;
do $$
declare
  v_cashier uuid := pg_temp.mk_staff('cashier', pg_temp.main());
  v_emp     uuid := pg_temp.mk_staff('employee', pg_temp.main());
  v_o       uuid;
  v_r       jsonb;
  v_ev      jsonb;
  v_moves   bigint;
  c         record;
begin
  perform pg_temp.as_user(v_cashier);
  for c in select * from (values ('preparando'), ('retirada')) as t(status) loop
    v_o := pg_temp.mk_order('para_llevar', c.status);
    v_moves := (select count(*) from public.inventory_movements);
    v_r := public.close_not_picked_up(jsonb_build_object('order_id', v_o));
    if not coalesce((v_r->>'ok')::boolean, false) then
      raise exception 'FALLA §3a (%): %', c.status, v_r;
    end if;
    if (select status::text || '/' || payment_status::text || '/' || (not_picked_up_at is not null)::text
          from public.orders where id = v_o) <> 'entregado/pagada/true' then
      raise exception 'FALLA §3a (%): el pedido quedó %', c.status,
        (select row(status, payment_status, not_picked_up_at) from public.orders where id = v_o);
    end if;
    v_ev := pg_temp.last_event(v_o);
    if v_ev->>'to' is distinct from 'entregado' or v_ev->>'reason' is distinct from 'not_picked_up' then
      raise exception 'FALLA §3a (%): el evento dice %', c.status, v_ev;
    end if;
    if pg_temp.audit('orders.not_picked_up', v_o) is null then
      raise exception 'FALLA §3a (%): no quedó en la bitácora', c.status;
    end if;
    if (select count(*) from public.inventory_movements) <> v_moves then
      raise exception 'FALLA §3a (%): cerrar como «No retirado» movió el stock', c.status;
    end if;
    -- Ya cerrado, otra vez no.
    v_r := public.close_not_picked_up(jsonb_build_object('order_id', v_o));
    if v_r->>'error' is distinct from 'invalid_state' then
      raise exception 'FALLA §3a: se cerró dos veces: %', v_r;
    end if;
  end loop;
  raise notice 'OK §3a: un pedido para llevar pagado, en la cocina o listo, se cierra entregado y «No retirado», con su evento y la bitácora, sin mover el stock';

  for c in select * from (values
      ('para_llevar', 'retirada', false, 'sin cobrar'),
      ('domicilio', 'preparando', true, 'un domicilio'),
      ('restaurante', 'preparando', true, 'en el local'),
      ('para_llevar', 'nueva', true, 'todavía «Nueva»'),
      ('para_llevar', 'cancelada', false, 'cancelado')
    ) as t(kind, status, paid, label) loop
    v_o := pg_temp.mk_order(c.kind, c.status, c.paid);
    v_r := public.close_not_picked_up(jsonb_build_object('order_id', v_o));
    if v_r->>'error' is distinct from 'invalid_state' then
      raise exception 'FALLA §3b (%): %', c.label, v_r;
    end if;
  end loop;
  -- Con una devolución pedida, primero se resuelve.
  v_o := pg_temp.mk_order('para_llevar', 'retirada');
  insert into public.refund_requests (order_id, kind, amount, method, reason_code, requested_by)
  values (v_o, 'cancel', 12, 'efectivo', 'customer_request', v_cashier);
  v_r := public.close_not_picked_up(jsonb_build_object('order_id', v_o));
  if v_r->>'error' is distinct from 'invalid_state' then
    raise exception 'FALLA §3b (devolución pedida): %', v_r;
  end if;
  -- Sin permiso, el público o sin datos.
  v_o := pg_temp.mk_order('para_llevar', 'retirada');
  perform pg_temp.as_user(v_emp);
  v_r := public.close_not_picked_up(jsonb_build_object('order_id', v_o));
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §3b (Empleado): %', v_r;
  end if;
  perform pg_temp.as_user(null);
  v_r := public.close_not_picked_up(jsonb_build_object('order_id', v_o));
  if v_r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA §3b (el público): %', v_r;
  end if;
  perform pg_temp.as_user(pg_temp.mk_client());
  if public.close_not_picked_up(jsonb_build_object('order_id', v_o))->>'error' is distinct from 'forbidden'
     or public.close_not_picked_up(jsonb_build_object('order_id', gen_random_uuid()))->>'error'
       is distinct from 'forbidden' then
    raise exception 'FALLA §3b: a un cliente le responde distinto un pedido que existe y uno que no';
  end if;
  perform pg_temp.as_user(v_cashier);
  for c in select * from (values (null::jsonb), ('[]'::jsonb), ('{"order_id": "x"}'::jsonb)) as t(p) loop
    v_r := public.close_not_picked_up(c.p);
    if v_r->>'error' is distinct from 'invalid_input' then
      raise exception 'FALLA §3b (datos %): %', c.p, v_r;
    end if;
  end loop;
  if (select not_picked_up_at from public.orders where id = v_o) is not null then
    raise exception 'FALLA §3b: el pedido quedó marcado con una respuesta de error';
  end if;
  raise notice 'OK §3b: sin cobrar, de otro tipo, en otro estado, con una devolución pedida, sin permiso o sin datos, no';
end $$;
rollback;

-- 4) La foto de los borradores (F-52) --------------------------------------------
-- Las filas que se borran «nacen» una hora antes: una fila creada y borrada
-- en la misma transacción no deja foto (F-97), y eso se prueba aparte (§4b).
begin;
do $$
declare
  v_owner  uuid := pg_temp.mk_admin();
  v_entity uuid := (select legal_entity_id from public.branches where id = pg_temp.main());
  v_acc    uuid[];
  v_e      uuid;
  v_auto   uuid;
  v_close  uuid;
  v_fresh  uuid;
  v_emp    uuid;
  v_held   uuid;
  v_term   uuid;
  v_run    uuid;
  v_slip   uuid;
  v_saved  public.deleted_rows%rowtype;
  v_detail jsonb;
  v_before bigint;
  v_years  int;
begin
  perform pg_temp.as_user(v_owner);
  select array_agg(id order by code) into v_acc
    from (select id, code from public.ledger_accounts where is_postable order by code limit 2) a;

  -- a) Un asiento manual en borrador, con sus dos líneas.
  insert into public.journal_entries (legal_entity_id, entry_date, family, origin, memo, created_at)
  values (v_entity, current_date, 'manual', 'manual', 'CI B6.6 borrador', now() - interval '1 hour')
  returning id into v_e;
  insert into public.journal_lines (entry_id, line_no, account_id, debit, credit)
  values (v_e, 1, v_acc[1], 5, 0), (v_e, 2, v_acc[2], 0, 5);
  delete from public.journal_entries where id = v_e;
  select * into v_saved from public.deleted_rows where table_name = 'journal_entries' and row_id = v_e::text;
  if v_saved.id is null or jsonb_array_length(v_saved.row_data->'lines') <> 2
     or v_saved.row_data->>'memo' <> 'CI B6.6 borrador' or v_saved.deleted_by is distinct from v_owner then
    raise exception 'FALLA §4a: la foto del asiento es %', to_jsonb(v_saved);
  end if;
  v_detail := (select detail from public.audit_log where action = 'journal_entries.deleted' and target_id = v_e::text);
  if v_detail is distinct from jsonb_build_object('deleted_row', v_saved.id) then
    raise exception 'FALLA §4a: la bitácora debe traer solo la referencia a la foto y trae %', v_detail;
  end if;

  -- b) Lo que se rehace solo no deja foto: un asiento automático, el borrador
  --    del cierre del ejercicio (F-97) y lo creado y borrado en la misma
  --    transacción (F-97: el camino de error de create_profit_sharing_run).
  insert into public.journal_entries (legal_entity_id, entry_date, family, origin, auto_key, memo, created_at)
  values (v_entity, current_date, 'sales', 'auto', 'ci-b66-auto', 'CI B6.6 automático', now() - interval '1 hour')
  returning id into v_auto;
  insert into public.journal_entries (legal_entity_id, entry_date, family, origin, memo, created_at)
  values (v_entity, current_date, 'closing', 'manual', 'CI B6.6 cierre', now() - interval '1 hour')
  returning id into v_close;
  insert into public.journal_entries (legal_entity_id, entry_date, family, origin, memo)
  values (v_entity, current_date, 'manual', 'manual', 'CI B6.6 de un momento') returning id into v_fresh;
  delete from public.journal_entries where id in (v_auto, v_close, v_fresh);
  if exists (select 1 from public.deleted_rows where row_id in (v_auto::text, v_close::text, v_fresh::text))
     or exists (select 1 from public.audit_log where target_id in (v_auto::text, v_close::text, v_fresh::text)) then
    raise exception 'FALLA §4b: dejó foto o bitácora: %',
      (select array_agg(row_data->>'memo') from public.deleted_rows
        where row_id in (v_auto::text, v_close::text, v_fresh::text));
  end if;
  raise notice 'OK §4a-b: el asiento manual borrado deja su foto con sus líneas y la bitácora solo la referencia; el automático, el borrador del cierre y lo de la misma transacción, no';

  -- c) Una nómina en borrador con un rol y sus rubros.
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values (pg_temp.main(), 'CI', 'B6.6', '9900006601', date '1990-01-01', date '2024-01-01') returning id into v_emp;
  insert into public.payroll_runs (period, created_at) values (date '2031-01-01', now() - interval '1 hour')
  returning id into v_run;
  insert into public.payroll_slips (run_id, employee_id, branch_id, snapshot, paid_days, gross, taxable,
                                    income_total, deduction_total, net, employer_cost)
  values (v_run, v_emp, pg_temp.main(), '{}', 30, 500, 450, 500, 50, 450, 600) returning id into v_slip;
  insert into public.payroll_lines (slip_id, position, concept, side, amount, formula)
  values (v_slip, 1, 'base_salary', 'income', 500, 'prueba'), (v_slip, 2, 'iess_personal', 'deduction', 50, 'prueba');
  delete from public.payroll_runs where id = v_run;
  select * into v_saved from public.deleted_rows where table_name = 'payroll_runs' and row_id = v_run::text;
  if v_saved.id is null or jsonb_array_length(v_saved.row_data->'slips') <> 1
     or jsonb_array_length(v_saved.row_data->'slips'->0->'lines') <> 2 then
    raise exception 'FALLA §4c: la foto de la nómina es %', v_saved.row_data;
  end if;
  if exists (select 1 from public.audit_log where action = 'payroll_runs.deleted' and target_id = v_run::text
                                             and detail ? 'slips') then
    raise exception 'FALLA §4c: la bitácora trae los roles de pago';
  end if;

  -- d) Las líneas de una salida: la manual deja foto; la calculada, no.
  insert into public.employee_terminations (employee_id, terminated_on, cause, status)
  values (v_emp, date '2031-01-31', 'resignation', 'draft') returning id into v_term;
  insert into public.employee_termination_lines (termination_id, position, concept, side, source, amount, formula)
  values (v_term, 1, 'ci_manual', 'income', 'manual', 10, 'prueba'),
         (v_term, 2, 'ci_calculada', 'income', 'calc', 20, 'prueba');
  v_before := (select count(*) from public.deleted_rows where table_name = 'employee_termination_lines');
  delete from public.employee_termination_lines where termination_id = v_term and source = 'calc';
  if (select count(*) from public.deleted_rows where table_name = 'employee_termination_lines') <> v_before then
    raise exception 'FALLA §4d: la línea calculada dejó foto (se rehace en cada recálculo)';
  end if;
  delete from public.employee_termination_lines where termination_id = v_term and source = 'manual';
  if (select count(*) from public.deleted_rows where table_name = 'employee_termination_lines') <> v_before + 1 then
    raise exception 'FALLA §4d: la línea manual no dejó foto';
  end if;

  -- e) Una ausencia y un turno; y el turno de una persona con un documento
  --    retenido por un juicio (para §4f).
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values (pg_temp.main(), 'CI', 'B6.6 retenida', '9900006602', date '1990-01-01', date '2024-01-01')
  returning id into v_held;
  insert into public.employee_documents (employee_id, type_id, file_path, file_name, mime, status, legal_hold,
                                         legal_hold_reason)
  values (v_held, (select id from public.employee_document_types order by code limit 1),
          'ci-b66/' || gen_random_uuid(), 'retenido.pdf', 'application/pdf', 'clean', true, 'Juicio laboral sintético');
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by, created_at)
  values (v_emp, 'licencia_sin_sueldo', date '2031-02-01', date '2031-02-02', 'sin_pago', now() - interval '1 hour');
  delete from public.employee_leaves where employee_id = v_emp;
  insert into public.work_shifts (employee_id, branch_id, starts_at, ends_at, created_at)
  values (v_emp, pg_temp.main(), timestamptz '2031-02-03 13:00Z', timestamptz '2031-02-03 21:00Z', now() - interval '1 hour'),
         (v_held, pg_temp.main(), timestamptz '2031-02-04 13:00Z', timestamptz '2031-02-04 21:00Z', now() - interval '1 hour');
  delete from public.work_shifts where employee_id in (v_emp, v_held);
  if (select count(distinct table_name) from public.deleted_rows
       where table_name in ('employee_leaves', 'work_shifts') and row_data->>'employee_id' = v_emp::text) <> 2
     or not exists (select 1 from public.deleted_rows
                     where table_name = 'work_shifts' and row_data->>'employee_id' = v_held::text) then
    raise exception 'FALLA §4e: la ausencia o los turnos borrados no dejaron foto';
  end if;
  raise notice 'OK §4c-e: la nómina deja su foto con sus roles y rubros (la bitácora no); la línea manual de una salida, la ausencia y el turno también; la línea calculada, no';

  -- f) La conservación: la foto de RRHH vencida se borra; la vigente, la de
  --    contabilidad y la de una persona retenida por un juicio (F-98) se
  --    quedan. Las ausencias, con el plazo de salud.
  v_years := public.legal_num('payroll_record_retention_years')::int;
  update public.deleted_rows set deleted_at = now() - make_interval(years => v_years, days => 1)
   where table_name in ('payroll_runs', 'journal_entries', 'work_shifts');
  update public.deleted_rows
     set deleted_at = now() - make_interval(years => public.legal_num('health_record_retention_years')::int, days => 1)
   where table_name = 'employee_leaves' and row_data->>'employee_id' = v_emp::text;
  perform pg_temp.as_user(null);
  v_detail := public.run_scheduled_retention('manual');
  if not coalesce((v_detail->>'ok')::boolean, false) then
    raise exception 'FALLA §4f: la conservación falló: %', v_detail;
  end if;
  if exists (select 1 from public.deleted_rows
              where table_name in ('payroll_runs', 'work_shifts', 'employee_leaves')
                and (row_id = v_run::text or row_data->>'employee_id' = v_emp::text)) then
    raise exception 'FALLA §4f: quedó una foto de RRHH vencida';
  end if;
  if not exists (select 1 from public.deleted_rows
                  where table_name = 'work_shifts' and row_data->>'employee_id' = v_held::text) then
    raise exception 'FALLA §4f: la conservación borró la foto de una persona retenida por un juicio';
  end if;
  if not exists (select 1 from public.deleted_rows where table_name = 'journal_entries' and row_id = v_e::text) then
    raise exception 'FALLA §4f: la conservación borró la foto de un asiento (no es de RRHH)';
  end if;
  if not exists (select 1 from public.deleted_rows where table_name = 'employee_termination_lines'
                                                   and row_data->>'termination_id' = v_term::text) then
    raise exception 'FALLA §4f: la conservación borró la foto vigente de una salida';
  end if;
  raise notice 'OK §4f: la conservación borra la foto de RRHH vencida (las ausencias, con el plazo de salud) y deja la vigente, la de contabilidad y la de una persona retenida por un juicio';
end $$;
rollback;

-- 5) El seguimiento: 30 días y «No retirado» --------------------------------------
begin;
do $$
declare
  v_cashier uuid := pg_temp.mk_staff('cashier', pg_temp.main());
  v_new     uuid := pg_temp.mk_order('para_llevar', 'retirada', true, null, now() - interval '29 days');
  v_old     uuid := pg_temp.mk_order('para_llevar', 'entregado', true, null, now() - interval '31 days');
  v_res     uuid := pg_temp.mk_order('reserva', 'entregado', true, null, now() - interval '40 days');
  v_r       jsonb;
  v_ids     text[];
begin
  -- La reserva se pidió hace 40 días para dentro de 15 días después (hace 25).
  update public.orders set reservation_at = now() - interval '25 days' where id = v_res;
  perform pg_temp.as_user(v_cashier);
  v_r := public.close_not_picked_up(jsonb_build_object('order_id', v_new));
  perform pg_temp.as_user(null);
  delete from public.rate_limits;
  v_r := public.track_orders_v2(array[v_new, v_old, v_res]);
  select array_agg(o->>'id' order by o->>'id') into v_ids from jsonb_array_elements(v_r->'orders') o;
  if v_ids is distinct from (select array_agg(x order by x) from unnest(array[v_new::text, v_res::text]) x) then
    raise exception 'FALLA §5: el seguimiento devuelve % y debe devolver el de hace 29 días y la reserva (no el de hace 31)', v_ids;
  end if;
  if (select (o->>'not_picked_up')::boolean from jsonb_array_elements(v_r->'orders') o where o->>'id' = v_new::text) is not true
     or (select (o->>'not_picked_up')::boolean from jsonb_array_elements(v_r->'orders') o where o->>'id' = v_res::text) is not false then
    raise exception 'FALLA §5: «No retirado» no sale bien en el seguimiento: %', v_r;
  end if;
  raise notice 'OK §5: el enlace vale 30 días (la reserva, desde su fecha) y dice si se cerró como «No retirado»';
end $$;
rollback;

-- 6) Los permisos -------------------------------------------------------------------
do $$
declare
  c record;
begin
  for c in select * from (values
      ('public.reopen_order(jsonb)', false, true),
      ('public.close_not_picked_up(jsonb)', false, true),
      ('public.audit_row_delete_private()', false, false),
      ('public.order_delivered_paid(public.orders)', false, true),
      ('public.order_was_delivered(public.orders)', false, false)
    ) as t(fn, anon_ok, auth_ok) loop
    if has_function_privilege('anon', c.fn, 'execute') <> c.anon_ok
       or has_function_privilege('authenticated', c.fn, 'execute') <> c.auth_ok then
      raise exception 'FALLA §6: % tiene anon=% authenticated=% y debe tener anon=% authenticated=%', c.fn,
        has_function_privilege('anon', c.fn, 'execute'), has_function_privilege('authenticated', c.fn, 'execute'),
        c.anon_ok, c.auth_ok;
    end if;
  end loop;
  raise notice 'OK §6: reopen_order y close_not_picked_up solo para el personal (la base revisa el permiso); el disparador de las fotos, para nadie; order_delivered_paid para la tarjeta y order_was_delivered, interna';
end $$;

-- 7) F-93 (Q-B6.10): la tarjeta sabe si un cobro ya pasó por «Entregado» ---------------
begin;
do $$
declare
  v_admin   uuid := pg_temp.mk_admin();
  v_cashier uuid := pg_temp.mk_staff('cashier', pg_temp.main());
  v_client  uuid := pg_temp.mk_client();
  v_paid    uuid := pg_temp.mk_order('para_llevar', 'entregado');
  v_unpaid  uuid := pg_temp.mk_order('para_llevar', 'entregado', false);
  v_kitchen uuid := pg_temp.mk_order('para_llevar', 'preparando');
  v_r       jsonb;
begin
  -- Entregado por error y de vuelta en la cocina: sigue contando como entregado.
  perform pg_temp.as_user(v_cashier);
  v_r := public.reopen_order(jsonb_build_object('order_id', v_paid, 'reason_code', 'status_by_mistake'));
  if not coalesce((v_r->>'ok')::boolean, false) then
    raise exception 'FALLA §7: el pedido no volvió a la cocina: %', v_r;
  end if;
  if (select public.order_delivered_paid(o) from public.orders o where o.id = v_paid) is not true
     or (select public.order_delivered_paid(o) from public.orders o where o.id = v_unpaid) is not false
     or (select public.order_delivered_paid(o) from public.orders o where o.id = v_kitchen) is not false then
    raise exception 'FALLA §7: la columna no distingue «cobrado y entregado» de «sin cobrar» y de «nunca entregado»';
  end if;
  perform pg_temp.as_user(v_admin);
  if (select public.order_delivered_paid(o) from public.orders o where o.id = v_paid) is not true then
    raise exception 'FALLA §7: el dueño no ve que el pedido ya se entregó';
  end if;
  -- Un cliente y el público reciben false (la columna es solo para el personal).
  perform pg_temp.as_user(v_client);
  if (select public.order_delivered_paid(o) from public.orders o where o.id = v_paid) is not false then
    raise exception 'FALLA §7: un cliente lee la columna del personal';
  end if;
  perform pg_temp.as_user(null);
  if (select public.order_delivered_paid(o) from public.orders o where o.id = v_paid) is not false then
    raise exception 'FALLA §7: el público lee la columna del personal';
  end if;
  raise notice 'OK §7: cobrado y entregado una vez, aunque vuelva a la cocina, la tarjeta lo sabe (sin cobrar o sin entregar, no); solo el personal';
end $$;
rollback;
