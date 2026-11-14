-- =====================================================================
-- Sonda ordenes-estados-concurrencia-2 · E3 (O12 = N2 y O13 = N3) · 29-oct
--
-- N2: con la sesión del dueño, un PATCH a `orders` cambia columnas que
-- ninguna regla cuida (orders_staff_guard sale con is_admin(); las otras
-- guardias solo miran sus columnas). La misma prueba con la caja (rol
-- «cashier») muestra que al personal sí lo frena orders_staff_guard.
-- N3: la caja pone stock_deferred = false en una reserva y la cocina la
-- empieza sin descontar sus insumos.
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
create or replace function pg_temp.mk_user(p_tag text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-ec2-' || p_tag || '-' || v_id || '@prueba.test');
  return v_id;
end $$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user('dueno');
begin
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.mk_staff(p_key text) returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user('caja');
begin
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'PRUEBA sonda caja', 'sonda-ec2-' || v_id || '@prueba.test',
          'active', false);
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, (select id from public.roles where system_key = p_key limit 1), pg_temp.main());
  return v_id;
end $$;
create or replace function pg_temp.mk_order(p_type text, p_status text, p_paid boolean,
                                           p_method text, p_channel text, p_session uuid default null)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  perform pg_temp.as_user(null);
  insert into public.orders (customer_name, customer_phone, order_type, status, payment_status, payment_method,
                             subtotal, total, address, paid_at, branch_id, reservation_at, people_count,
                             channel, receipt_deadline_at, cash_session_id)
  values ('PRUEBA sonda N2', '0990000000', p_type::public.order_type, p_status::public.order_status,
          case when p_paid then 'pagada' else 'pendiente' end::public.payment_status,
          p_method::public.payment_method, 20, 20,
          case when p_type = 'domicilio' then 'PRUEBA calle' end, case when p_paid then now() end,
          pg_temp.main(), case when p_type = 'reserva' then now() + interval '2 days' end,
          case when p_type = 'reserva' then 2 end, p_channel,
          case when p_channel = 'web' and p_method = 'transferencia' and not p_paid
               then now() + interval '2 hours' end, p_session)
  returning id into v_id;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_id, 'PRUEBA plato', 1, 20, 20);
  return v_id;
end $$;
create or replace function pg_temp.patch(p_uid uuid, p_order uuid, p_set text) returns text
language plpgsql as $$
declare v_n int;
begin
  perform pg_temp.as_user(p_uid);
  begin
    set local role authenticated;
    execute format('update public.orders set %s where id = %L', p_set, p_order);
    get diagnostics v_n = row_count;
    reset role;
  exception when others then
    reset role;
    return 'RECHAZADO (' || sqlstate || '): ' || left(sqlerrm, 120);
  end;
  return 'PASA: ' || v_n || ' fila(s)';
end $$;
-- Lo que verían los libros: la entidad, la sucursal y las líneas del asiento.
create or replace function pg_temp.books(p_order uuid) returns text language plpgsql as $$
declare v jsonb;
begin
  v := public.acct_order_target(p_order);
  return format('entidad=%s sucursal=%s líneas=%s', left(v->>'entity', 8), left(v->>'branch', 8),
    (select string_agg((l->>'key') || ':' || (l->>'amt') || coalesce('@caja ' || left(l->>'register_id', 8), ''), ' | ')
       from jsonb_array_elements(v->'lines') l));
exception when others then
  return 'acct_order_target falló: ' || left(sqlerrm, 120);
end $$;

do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_cashier uuid := pg_temp.mk_staff('cashier');
  v_client  uuid := pg_temp.mk_user('cliente');
  v_reg     uuid := (select id from public.cash_registers where branch_id = pg_temp.main() and kind = 'pos' limit 1);
  v_open    uuid;
  v_closed  uuid;
  v_other   uuid;
  v_entity2 uuid;
  v_o       uuid;
  v_url     text := public.app_storage_host()
                    || '/storage/v1/object/public/payment-receipts/2026-10-29/0000aaaa-bbbb-cccc.jpg';
  v_inv     uuid;
  v_dish    uuid;
  v_q0      numeric;
  v_seen    text;
  c         record;
begin
  perform pg_temp.as_user(null);
  -- Dos turnos de la caja principal: uno abierto (del dueño) y otro ya
  -- cerrado con lo esperado guardado al cerrar (10 de fondo, sin ventas).
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opening_float, status)
  values (v_reg, pg_temp.main(), v_owner, 10, 'open') returning id into v_open;
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opening_float, status,
                                    expected_cash, counted_cash, difference, closed_at, closed_by)
  values (v_reg, pg_temp.main(), v_owner, 10, 'closed', 10, 10, 0, now() - interval '1 hour', v_owner)
  returning id into v_closed;
  -- Otra sucursal de otra entidad (otro RUC), solo dentro de la sonda.
  insert into public.legal_entities (legal_name, ruc) values ('PRUEBA entidad 2', '1790000000001')
  returning id into v_entity2;
  insert into public.branches (legal_entity_id, name, address, city)
  values (v_entity2, 'PRUEBA sucursal 2', 'PRUEBA calle 2', 'Quito') returning id into v_other;

  -- ---------------------------------------------------------------
  -- N2-a) cash_session_id: un cobro en efectivo del turno abierto pasa al
  -- turno cerrado.
  v_o := pg_temp.mk_order('para_llevar', 'entregado', true, 'efectivo', 'takeaway', v_open);
  insert into sonda_r (caso, quien, resultado) values ('a0) antes: esperado abierto / cerrado (recalculado) / cerrado (guardado)', 'postgres',
    format('%s / %s / %s', public.cash_expected(v_open), public.cash_expected(v_closed),
           (select expected_cash from public.cash_sessions where id = v_closed)));
  insert into sonda_r (caso, quien, resultado) values ('a1) PATCH cash_session_id → turno cerrado', 'caja',
    pg_temp.patch(v_cashier, v_o, format('cash_session_id = %L', v_closed)));
  insert into sonda_r (caso, quien, resultado) values ('a2) PATCH cash_session_id → turno cerrado', 'dueño',
    pg_temp.patch(v_owner, v_o, format('cash_session_id = %L', v_closed)));
  insert into sonda_r (caso, quien, resultado) values ('a3) después: esperado abierto / cerrado (recalculado) / cerrado (guardado)', 'postgres',
    format('%s / %s / %s', public.cash_expected(v_open), public.cash_expected(v_closed),
           (select expected_cash from public.cash_sessions where id = v_closed)));
  insert into sonda_r (caso, quien, resultado) values ('a4) ¿dejó un evento del pedido o una fila de bitácora?', 'postgres',
    format('eventos=%s bitácora=%s',
      (select count(*) from public.order_events where order_id = v_o),
      (select count(*) from public.audit_log where target_id = v_o::text)));

  -- N2-b) branch_id: la venta pasa a otra sucursal de otro RUC (y sale de la
  -- vista del personal de la principal).
  v_o := pg_temp.mk_order('restaurante', 'entregado', true, 'tarjeta', 'dine_in');
  insert into sonda_r (caso, quien, resultado) values ('b0) libros antes', 'postgres', pg_temp.books(v_o));
  insert into sonda_r (caso, quien, resultado) values ('b1) PATCH branch_id → otra sucursal', 'caja',
    pg_temp.patch(v_cashier, v_o, format('branch_id = %L', v_other)));
  insert into sonda_r (caso, quien, resultado) values ('b2) PATCH branch_id → otra sucursal', 'dueño',
    pg_temp.patch(v_owner, v_o, format('branch_id = %L', v_other)));
  insert into sonda_r (caso, quien, resultado) values ('b3) libros después', 'postgres', pg_temp.books(v_o));

  -- N2-c) order_type: una venta cobrada en el local pasa a «reserva» (no
  -- entregada en los libros) o a «para llevar».
  v_o := pg_temp.mk_order('restaurante', 'preparando', true, 'tarjeta', 'dine_in');
  insert into sonda_r (caso, quien, resultado) values ('c0) libros antes', 'postgres', pg_temp.books(v_o));
  insert into sonda_r (caso, quien, resultado) values ('c1) PATCH order_type → reserva (con su fecha)', 'caja',
    pg_temp.patch(v_cashier, v_o, 'order_type = ''reserva'', reservation_at = now() + interval ''10 days'''));
  insert into sonda_r (caso, quien, resultado) values ('c2) PATCH order_type → reserva (con su fecha)', 'dueño',
    pg_temp.patch(v_owner, v_o, 'order_type = ''reserva'', reservation_at = now() + interval ''10 days'''));
  insert into sonda_r (caso, quien, resultado) values ('c3) libros después', 'postgres', pg_temp.books(v_o));
  insert into sonda_r (caso, quien, resultado) values ('c4) día de la venta en Finanzas (order_sale_at, Quito)', 'postgres',
    (select (public.order_sale_at(o) at time zone 'America/Guayaquil')::date::text from public.orders o where o.id = v_o));

  -- N2-d) payment_receipt_url: una URL bien formada de un archivo que no
  -- existe, puesta por PATCH en una transferencia de la web sin captura.
  v_o := pg_temp.mk_order('para_llevar', 'nueva', false, 'transferencia', 'web');
  insert into sonda_r (caso, quien, resultado) values ('d0) ¿existe el archivo en Storage? / ¿falta la captura?', 'postgres',
    format('%s / %s',
      (select count(*) from storage.objects where bucket_id = 'payment-receipts'
          and name = '2026-10-29/0000aaaa-bbbb-cccc.jpg'),
      (select public.order_receipt_missing(o) from public.orders o where o.id = v_o)));
  insert into sonda_r (caso, quien, resultado) values ('d1) PATCH payment_receipt_url', 'caja',
    pg_temp.patch(v_cashier, v_o, format('payment_receipt_url = %L', v_url)));
  insert into sonda_r (caso, quien, resultado) values ('d2) PATCH payment_receipt_url', 'dueño',
    pg_temp.patch(v_owner, v_o, format('payment_receipt_url = %L', v_url)));
  insert into sonda_r (caso, quien, resultado) values ('d3) ¿falta la captura? y nueva → preparando', 'dueño',
    (select public.order_receipt_missing(o)::text from public.orders o where o.id = v_o) || ' · '
    || pg_temp.patch(v_owner, v_o, 'status = ''preparando'''));

  -- N2-e) receipt_deadline_at: el plazo de la captura se alarga 30 días.
  v_o := pg_temp.mk_order('para_llevar', 'nueva', false, 'transferencia', 'web');
  insert into sonda_r (caso, quien, resultado) values ('e1) PATCH receipt_deadline_at +30 días', 'caja',
    pg_temp.patch(v_cashier, v_o, 'receipt_deadline_at = now() + interval ''30 days'''));
  insert into sonda_r (caso, quien, resultado) values ('e2) PATCH receipt_deadline_at +30 días', 'dueño',
    pg_temp.patch(v_owner, v_o, 'receipt_deadline_at = now() + interval ''30 days'''));
  insert into sonda_r (caso, quien, resultado) values ('e3) plazo efectivo (order_receipt_deadline, Quito)', 'postgres',
    (select to_char(public.order_receipt_deadline(o) at time zone 'America/Guayaquil', 'DD/MM HH24:MI')
       from public.orders o where o.id = v_o));

  -- N2-f) channel: «web» → «takeaway»: deja de ser de la web y la regla de
  -- la captura ya no la mira.
  v_o := pg_temp.mk_order('para_llevar', 'nueva', false, 'transferencia', 'web');
  insert into sonda_r (caso, quien, resultado) values ('f1) PATCH channel web → takeaway', 'caja',
    pg_temp.patch(v_cashier, v_o, 'channel = ''takeaway'''));
  insert into sonda_r (caso, quien, resultado) values ('f2) PATCH channel web → takeaway y nueva → preparando', 'dueño',
    pg_temp.patch(v_owner, v_o, 'channel = ''takeaway''') || ' · ' || pg_temp.patch(v_owner, v_o, 'status = ''preparando'''));

  -- N2-g) customer_id: una orden del panel (inv. 7: nunca lleva cliente)
  -- queda ligada a la cuenta de un cliente, que entonces la lee entera.
  v_o := pg_temp.mk_order('domicilio', 'entregado', true, 'efectivo', 'delivery');
  perform pg_temp.as_user(v_client);
  set local role authenticated;
  select count(*)::text into v_seen from public.orders where id = v_o;
  reset role;
  insert into sonda_r (caso, quien, resultado) values ('g0) el cliente ve la orden (antes)', 'cliente', v_seen);
  insert into sonda_r (caso, quien, resultado) values ('g1) PATCH customer_id → la cuenta del cliente', 'caja',
    pg_temp.patch(v_cashier, v_o, format('customer_id = %L', v_client)));
  insert into sonda_r (caso, quien, resultado) values ('g2) PATCH customer_id → la cuenta del cliente', 'dueño',
    pg_temp.patch(v_owner, v_o, format('customer_id = %L', v_client)));
  perform pg_temp.as_user(v_client);
  set local role authenticated;
  select count(*)::text || ' / ' || count(*) filter (where customer_phone is not null and address is not null)::text
    into v_seen from public.orders where id = v_o;
  reset role;
  insert into sonda_r (caso, quien, resultado)
  values ('g3) el cliente ve la orden (después): filas / con teléfono y dirección', 'cliente', v_seen);

  -- N2-h) reservation_at, created_by y anonymized_at, de una vez.
  v_o := pg_temp.mk_order('reserva', 'nueva', true, 'transferencia', 'dine_in');
  insert into sonda_r (caso, quien, resultado) values ('h0) día de la venta en Finanzas (antes)', 'postgres',
    (select (public.order_sale_at(o) at time zone 'America/Guayaquil')::date::text from public.orders o where o.id = v_o));
  insert into sonda_r (caso, quien, resultado) values ('h1) PATCH reservation_at −40 días', 'caja',
    pg_temp.patch(v_cashier, v_o, 'reservation_at = now() - interval ''40 days'''));
  insert into sonda_r (caso, quien, resultado) values ('h2) PATCH reservation_at −40 días', 'dueño',
    pg_temp.patch(v_owner, v_o, 'reservation_at = now() - interval ''40 days'''));
  insert into sonda_r (caso, quien, resultado) values ('h3) día de la venta en Finanzas (después)', 'postgres',
    (select (public.order_sale_at(o) at time zone 'America/Guayaquil')::date::text from public.orders o where o.id = v_o));
  insert into sonda_r (caso, quien, resultado) values ('h4) PATCH created_by → otra persona', 'dueño',
    pg_temp.patch(v_owner, v_o, format('created_by = %L', v_cashier)));
  insert into sonda_r (caso, quien, resultado) values ('h5) PATCH anonymized_at = now()', 'dueño',
    pg_temp.patch(v_owner, v_o, 'anonymized_at = now()'));

  -- ---------------------------------------------------------------
  -- N3) stock_deferred: dos reservas iguales con 2 platos de 1 unidad de un
  -- insumo de prueba (100 en inventario). La de control descuenta al pasar
  -- a la cocina; en la otra, la caja pone stock_deferred = false antes.
  insert into public.inventory_items (name, unit, quantity, avg_cost)
  values ('PRUEBA sonda N3 insumo', 'u', 100, 1) returning id into v_inv;
  insert into public.menu_categories (key, label, sort_order) values ('prueba_sonda_ntres', 'PRUEBA sonda N3', 995);
  insert into public.menu_items (name, category, price, is_active, tax_category)
  values ('PRUEBA sonda N3 plato', 'prueba_sonda_ntres', 10, true, 'general') returning id into v_dish;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_inv, 1);
  for c in select * from (values ('control', false), ('N3', true)) as t(label, tamper) loop
    insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                               branch_id, reservation_at, people_count, stock_deferred, channel)
    values ('PRUEBA sonda N3', 'reserva', 'nueva', 'pendiente', 'efectivo', 20, 20, pg_temp.main(),
            now() + interval '1 hour', 2, true, 'dine_in')
    returning id into v_o;
    insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal)
    values (v_o, v_dish, 'PRUEBA sonda N3 plato', 2, 10, 20);
    v_q0 := (select quantity from public.inventory_items where id = v_inv);
    if c.tamper then
      insert into sonda_r (caso, quien, resultado) values ('N3-1) PATCH stock_deferred = false', 'caja',
        pg_temp.patch(v_cashier, v_o, 'stock_deferred = false'));
    end if;
    insert into sonda_r (caso, quien, resultado) values (format('N3-2) %s: nueva → preparando', c.label), 'caja',
      pg_temp.patch(v_cashier, v_o, 'status = ''preparando'''));
    perform pg_temp.as_user(null);
    insert into sonda_r (caso, quien, resultado) values (format('N3-3) %s: insumo antes → después; stock_consumed; movimientos', c.label), 'postgres',
      (select format('%s → %s; %s; %s', v_q0, i.quantity, coalesce(o.stock_consumed::text, 'null'),
                     (select count(*) from public.inventory_movements m where m.order_id = v_o))
         from public.inventory_items i, public.orders o where i.id = v_inv and o.id = v_o));
  end loop;
  insert into sonda_r (caso, quien, resultado) values ('N3-4) PATCH stock_deferred = true (el dueño, la misma reserva)', 'dueño',
    pg_temp.patch(v_owner, v_o, 'stock_deferred = true'));
end $$;

select n, caso, quien, resultado from sonda_r order by n;
