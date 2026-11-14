-- =====================================================================
-- Sonda ordenes-estados-concurrencia-1 · E3 (O1 y O2) · 29-oct
--
-- Qué saltos y regresos de estado deja un PATCH de `status` (lo único que
-- la tarjeta escribe directo: updateOrderStatus, lib/services/order-admin.ts)
-- a la caja (rol del sistema «cashier»: orders.update_status y
-- payments.confirm) y al dueño, comparado con lo que ofrece la tarjeta
-- (nextKitchen, components/admin/order-card/order-card-meta.ts:84-93).
-- Y la precondición `.eq("status", from)` cuando dos pantallas mueven el
-- mismo pedido una detrás de otra.
--
-- Datos «PRUEBA»; la herramienta sonda-rollback deshace todo al final.
-- =====================================================================

create temp table sonda_r (n int generated always as identity, caso text, quien text, resultado text);

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;

create or replace function pg_temp.main() returns uuid language sql as $$
  select id from public.branches where is_default and tenant_id = public.current_tenant_id() limit 1;
$$;

create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-ec1-dueno-' || v_id || '@prueba.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;

create or replace function pg_temp.mk_staff(p_key text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-ec1-' || v_id || '@prueba.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'PRUEBA sonda caja', 'sonda-ec1-' || v_id || '@prueba.test',
          'active', false);
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, (select id from public.roles where system_key = p_key limit 1), pg_temp.main());
  return v_id;
end $$;

-- Un pedido de p_type en p_status (sembrado como postgres, sin sesión).
create or replace function pg_temp.mk_order(p_type text, p_status text, p_paid boolean default true,
                                           p_method text default 'efectivo', p_channel text default null)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  perform pg_temp.as_user(null);
  insert into public.orders (customer_name, customer_phone, order_type, status, payment_status, payment_method,
                             subtotal, total, address, paid_at, branch_id, reservation_at, people_count,
                             channel, receipt_deadline_at)
  values ('PRUEBA sonda estados', '0990000000', p_type::public.order_type, p_status::public.order_status,
          case when p_paid then 'pagada' else 'pendiente' end::public.payment_status,
          p_method::public.payment_method, 12, 12,
          case when p_type = 'domicilio' then 'PRUEBA calle' end, case when p_paid then now() end,
          pg_temp.main(), case when p_type = 'reserva' then now() + interval '2 days' end,
          case when p_type = 'reserva' then 2 end, p_channel,
          case when p_channel = 'web' and p_method = 'transferencia' and not p_paid
               then now() + interval '2 hours' end)
  returning id into v_id;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_id, 'PRUEBA plato', 1, 12, 12);
  return v_id;
end $$;

-- Un PATCH como lo manda PostgREST con la sesión de p_uid (rol authenticated):
-- devuelve cuántas filas cambió y el estado que quedó, o el error.
create or replace function pg_temp.patch(p_uid uuid, p_order uuid, p_set text, p_where text default '')
returns text language plpgsql as $$
declare v_n int; v_after text;
begin
  perform pg_temp.as_user(p_uid);
  begin
    set local role authenticated;
    execute format('update public.orders set %s where id = %L %s', p_set, p_order, p_where);
    get diagnostics v_n = row_count;
    reset role;
  exception when others then
    reset role;
    return 'RECHAZADO (' || sqlstate || '): ' || left(sqlerrm, 160);
  end;
  select status::text into v_after from public.orders where id = p_order;
  return 'PASA: ' || v_n || ' fila(s); queda «' || v_after || '»';
end $$;

do $$
declare
  v_cashier uuid := pg_temp.mk_staff('cashier');
  v_owner   uuid := pg_temp.mk_owner();
  v_o       uuid;
  c         record;
begin
  -- 1) La matriz: (tipo, estado de partida, cobrado, estado al que se pide ir).
  --    La tarjeta solo ofrece: nueva→preparando; preparando→motorizado
  --    (domicilio), →retirada (para llevar), →entregado (local y reserva);
  --    motorizado/retirada→entregado.
  for c in select * from (values
      ('restaurante', 'nueva',      true,  'entregado',  'salto: la cocina nunca la tuvo'),
      ('restaurante', 'preparando', true,  'motorizado', 'estado de otro tipo (en camino, en mesa)'),
      ('restaurante', 'preparando', true,  'retirada',   'estado de otro tipo (listo para retirar, en mesa)'),
      ('para_llevar', 'preparando', true,  'motorizado', 'estado de otro tipo (en camino, para llevar)'),
      ('domicilio',   'preparando', true,  'retirada',   'estado de otro tipo (listo para retirar, domicilio)'),
      ('domicilio',   'nueva',      false, 'entregado',  'salto sin cobrar ni pasar por la cocina'),
      ('domicilio',   'entregado',  true,  'motorizado', 'regreso: entregado → en camino'),
      ('para_llevar', 'entregado',  true,  'retirada',   'regreso: entregado → listo para retirar'),
      ('domicilio',   'motorizado', true,  'retirada',   'lateral: en camino → listo para retirar'),
      ('reserva',     'nueva',      true,  'entregado',  'salto: reserva sin pasar por la cocina'),
      ('restaurante', 'entregado',  true,  'nueva',      'regreso a nueva (debe frenarse)'),
      ('restaurante', 'entregado',  true,  'preparando', 'regreso a la cocina (debe frenarse)'),
      ('restaurante', 'cancelada',  false, 'entregado',  'de cancelada a entregado (debe frenarse)')
    ) as t(kind, st, paid, target, label) loop
    v_o := pg_temp.mk_order(c.kind, c.st, c.paid);
    insert into sonda_r (caso, quien, resultado)
    values (format('1) %s · %s → %s (%s)', c.kind, c.st, c.target, c.label), 'caja',
            pg_temp.patch(v_cashier, v_o, format('status = %L', c.target)));
    v_o := pg_temp.mk_order(c.kind, c.st, c.paid);
    insert into sonda_r (caso, quien, resultado)
    values (format('1) %s · %s → %s (%s)', c.kind, c.st, c.target, c.label), 'dueño',
            pg_temp.patch(v_owner, v_o, format('status = %L', c.target)));
  end loop;

  -- 2) «No retirado»: un para llevar cobrado que se cerró con la marca
  --    (close_not_picked_up) vuelve a «listo para retirar» por PATCH y la
  --    función lo vuelve a cerrar (¿dos veces en la bitácora?).
  v_o := pg_temp.mk_order('para_llevar', 'preparando', true);
  perform pg_temp.as_user(v_cashier);
  insert into sonda_r (caso, quien, resultado)
  values ('2a) close_not_picked_up', 'caja', public.close_not_picked_up(jsonb_build_object('order_id', v_o))::text);
  insert into sonda_r (caso, quien, resultado)
  values ('2b) PATCH del «No retirado» entregado → retirada', 'caja',
          pg_temp.patch(v_cashier, v_o, 'status = ''retirada'''));
  perform pg_temp.as_user(v_cashier);
  insert into sonda_r (caso, quien, resultado)
  values ('2c) close_not_picked_up otra vez', 'caja', public.close_not_picked_up(jsonb_build_object('order_id', v_o))::text);
  perform pg_temp.as_user(null);
  insert into sonda_r (caso, quien, resultado)
  values ('2d) filas orders.not_picked_up en la bitácora de ese pedido', 'postgres',
          (select count(*)::text from public.audit_log where action = 'orders.not_picked_up' and target_id = v_o::text));

  -- 3) Sin captura no hay cocina (inv. 16) y la forma de pago: una
  --    transferencia de la web sin captura; la caja cambia la forma de pago
  --    por PATCH (payments.confirm) y después la pasa a la cocina sin cobrar.
  v_o := pg_temp.mk_order('para_llevar', 'nueva', false, 'transferencia', 'web');
  insert into sonda_r (caso, quien, resultado)
  values ('3a) web, transferencia sin captura: nueva → preparando', 'caja',
          pg_temp.patch(v_cashier, v_o, 'status = ''preparando'''));
  insert into sonda_r (caso, quien, resultado)
  values ('3b) la misma: payment_method transferencia → efectivo (sin cobrar)', 'caja',
          pg_temp.patch(v_cashier, v_o, 'payment_method = ''efectivo'''));
  insert into sonda_r (caso, quien, resultado)
  values ('3c) la misma, ya «efectivo»: nueva → preparando', 'caja',
          pg_temp.patch(v_cashier, v_o, 'status = ''preparando'''));
  perform pg_temp.as_user(null);
  insert into sonda_r (caso, quien, resultado)
  values ('3d) ¿queda sin cobrar y en la cocina?', 'postgres',
          (select format('status=%s payment_status=%s payment_method=%s receipt=%s', status, payment_status,
                         payment_method, coalesce(payment_receipt_url, 'null'))
             from public.orders where id = v_o));
  insert into sonda_r (caso, quien, resultado)
  values ('3e) eventos que dejó (event:to_status/método)', 'postgres',
          (select string_agg(e.event || ':' || coalesce(e.to_status::text, '-') || '/' || coalesce(e.payment_method::text, '-'),
                             ', ' order by e.id)
             from public.order_events e where e.order_id = v_o));

  -- 4) Dos pantallas (O2): A y B ven el pedido en «nueva». A lo pasa a la
  --    cocina con la precondición; B, con la vista vieja, manda lo mismo.
  v_o := pg_temp.mk_order('restaurante', 'nueva', true);
  insert into sonda_r (caso, quien, resultado)
  values ('4a) pantalla A: nueva → preparando con .eq(status, nueva)', 'caja',
          pg_temp.patch(v_cashier, v_o, 'status = ''preparando''', 'and status = ''nueva'''));
  insert into sonda_r (caso, quien, resultado)
  values ('4b) pantalla B (vista vieja): nueva → preparando con .eq(status, nueva)', 'dueño',
          pg_temp.patch(v_owner, v_o, 'status = ''preparando''', 'and status = ''nueva'''));
  insert into sonda_r (caso, quien, resultado)
  values ('4c) pantalla B sin la precondición (la API a mano): → entregado', 'dueño',
          pg_temp.patch(v_owner, v_o, 'status = ''entregado'''));
end $$;

select n, caso, quien, resultado from sonda_r order by n;
