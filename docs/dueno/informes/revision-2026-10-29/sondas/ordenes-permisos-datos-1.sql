-- =====================================================================
-- Sonda ordenes-permisos-datos-1 · E3, lente «Permisos y datos personales»
-- (plan maestro del 29-oct, filas O12, O13 y O22). Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- que abre una transacción y SIEMPRE la deshace. Datos: solo «PRUEBA …»
-- creados aquí (cuentas @ci.test, una sucursal, dos turnos, tres pedidos).
--
-- Qué mide, como lo haría un PATCH de la API (rol authenticated o anon,
-- con request.jwt.claims):
--   A) por columna de orders: si un UPDATE del dueño y de una cajera
--      (orders.view + orders.update_status + payments.confirm) pasa y qué
--      cambió de verdad en la fila (los disparadores pueden reponer valores);
--   B) N2: mover un cobro en efectivo a un turno cerrado o sacarlo del turno
--      (cash_expected antes y después, lo guardado al cerrar, el rastro);
--   C) inv. 7: un pedido del panel con customer_id puesto por el dueño lo ve
--      ese cliente (con teléfono y cédula) y entra en «Descargar mis datos»;
--   D) inv. 16 / F-85: el dueño pone a mano una captura y la cocina empieza;
--   E) cliente y anon sobre orders; order_items, order_events,
--      order_adjustments y refund_requests por la API.
-- Cada intento va en un subbloque que se deshace solo (P0099), así uno no
-- contamina al siguiente.
-- =====================================================================

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
create or replace function pg_temp.mk_user(p_tag text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'prueba-permisos-' || p_tag || '-' || v_id || '@ci.test');
  return v_id;
end $$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user('duenio');
begin
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.mk_staff(p_keys text[], p_branch uuid) returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user('personal'); v_role uuid; k text;
begin
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal permisos', 'prueba-permisos-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol permisos ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, p_branch);
  return v_id;
end $$;
create or replace function pg_temp.main() returns uuid language sql stable as $$
  select id from public.branches where is_default and tenant_id = public.current_tenant_id() limit 1;
$$;
create or replace function pg_temp.row_of(p_order uuid) returns jsonb language sql stable as $$
  select to_jsonb(o) from public.orders o where o.id = p_order;
$$;
-- Las columnas cuyo valor cambió entre dos fotos de la fila.
create or replace function pg_temp.diff(a jsonb, b jsonb) returns text language sql immutable as $$
  select coalesce(string_agg(k, ',' order by k), '(nada: el disparador lo repuso)')
    from (select key as k from jsonb_each(a) union select key from jsonb_each(b)) ks
   where a -> k is distinct from b -> k;
$$;
-- Un UPDATE de orders como p_uid con el rol p_role; dice si pasó y qué cambió.
create or replace function pg_temp.try_patch(p_uid uuid, p_role text, p_order uuid, p_set text)
returns text language plpgsql as $$
declare v_before jsonb := pg_temp.row_of(p_order); n int; v_res text;
begin
  begin
    perform pg_temp.as_user(p_uid);
    execute format('set local role %I', p_role);
    execute format('update public.orders set %s where id = %L', p_set, p_order);
    get diagnostics n = row_count;
    reset role;
    v_res := case when n = 0 then '0 filas (la RLS no lo deja)'
                  else 'PASA; cambió: ' || pg_temp.diff(v_before, pg_temp.row_of(p_order)) end;
    raise exception using errcode = 'P0099', message = 'deshacer';
  exception
    when sqlstate 'P0099' then null;
    when others then v_res := 'FRENADO ' || sqlstate || ': ' || left(sqlerrm, 120);
  end;
  return v_res;
end $$;
-- Cualquier sentencia como p_uid con el rol p_role; dice si pasó y cuántas filas.
create or replace function pg_temp.try_sql(p_uid uuid, p_role text, p_sql text) returns text
language plpgsql as $$
declare n int; v_res text;
begin
  begin
    perform pg_temp.as_user(p_uid);
    execute format('set local role %I', p_role);
    execute p_sql;
    get diagnostics n = row_count;
    reset role;
    v_res := 'PASA (' || n || ' filas)';
    raise exception using errcode = 'P0099', message = 'deshacer';
  exception
    when sqlstate 'P0099' then null;
    when others then v_res := 'FRENADO ' || sqlstate || ': ' || left(sqlerrm, 120);
  end;
  return v_res;
end $$;

do $$
declare
  v_main     uuid := pg_temp.main();
  v_other    uuid;
  v_owner    uuid := pg_temp.mk_owner();
  v_cash     uuid := pg_temp.mk_staff(array['orders.view', 'orders.update_status', 'payments.confirm'], pg_temp.main());
  v_client   uuid := pg_temp.mk_user('cliente');
  v_member   uuid;
  v_reg1     uuid;
  v_reg2     uuid;
  v_s_open   uuid;
  v_s_closed uuid;
  v_paid     uuid;
  v_res      uuid;
  v_web      uuid;
  v_url      text;
  v_export   text;
  v_seen     record;
  c          record;
  w          record;
begin
  perform pg_temp.as_user(null);
  v_url := public.app_storage_host() || '/storage/v1/object/public/payment-receipts/'
           || to_char(now(), 'YYYY-MM-DD') || '/' || gen_random_uuid() || '.jpg';
  insert into public.branches (legal_entity_id, name, address, city)
  values ((select legal_entity_id from public.branches where id = v_main), 'PRUEBA sucursal permisos', 'PRUEBA', 'Quito')
  returning id into v_other;
  insert into public.loyalty_members (name, cedula_hmac, cedula_last3)
  values ('PRUEBA miembro', encode(sha256(convert_to('PRUEBA' || gen_random_uuid(), 'UTF8')), 'hex'), '000')
  returning id into v_member;
  select id into v_reg1 from public.cash_registers where branch_id = v_main order by id limit 1;
  select id into v_reg2 from public.cash_registers where branch_id = v_main and id <> v_reg1 order by id limit 1;
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opening_float, status)
  values (v_reg1, v_main, v_owner, 20, 'open') returning id into v_s_open;
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opened_at, opening_float, status,
                                    expected_cash, counted_cash, difference, closed_by, closed_at)
  values (v_reg2, v_main, v_cash, now() - interval '3 hours', 20, 'closed', 20, 20, 0, v_cash, now() - interval '1 hour')
  returning id into v_s_closed;
  -- Un cobro en efectivo del panel, en el turno abierto, ya servido.
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             branch_id, created_by, channel, cash_session_id, paid_at, paid_by, table_number)
  values ('PRUEBA mesa permisos', 'restaurante', 'entregado', 'pagada', 'efectivo', 12, 12,
          v_main, v_owner, 'dine_in', v_s_open, now(), v_owner, 3)
  returning id into v_paid;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_paid, 'PRUEBA plato permisos', 1, 12, 12);
  -- Una reserva del panel con su stock aplazado (4.4).
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             branch_id, created_by, channel, reservation_at, people_count, stock_deferred)
  values ('PRUEBA reserva permisos', 'reserva', 'nueva', 'pendiente', 'transferencia', 30, 30,
          v_main, v_owner, 'dine_in', now() + interval '3 days', 4, true)
  returning id into v_res;
  -- Una transferencia de la web sin captura, de un cliente con cuenta.
  insert into public.orders (customer_name, customer_phone, customer_id, order_type, status, payment_status,
                             payment_method, subtotal, total, branch_id, channel, receipt_deadline_at,
                             consent_version, consent_at)
  values ('PRUEBA cliente web', '0990000000', v_client, 'para_llevar', 'nueva', 'pendiente', 'transferencia', 15, 15,
          v_main, 'web', now() + interval '2 hours', to_char(now(), 'YYYY-MM-DD'), now())
  returning id into v_web;

  -- A) Columna por columna, el dueño y la cajera.
  for c in select * from (values
      ('cash_session_id → un turno cerrado', 'paid', format('cash_session_id = %L', v_s_closed)),
      ('cash_session_id → null (sale del turno)', 'paid', 'cash_session_id = null'),
      ('branch_id → otra sucursal', 'paid', format('branch_id = %L', v_other)),
      ('order_type restaurante → para_llevar', 'paid', 'order_type = ''para_llevar'''),
      ('channel → web', 'paid', 'channel = ''web'''),
      ('created_by → otra persona', 'paid', format('created_by = %L', v_client)),
      ('customer_id → un cliente (inv. 7)', 'paid', format('customer_id = %L', v_client)),
      ('customer_name', 'paid', 'customer_name = ''PRUEBA otro nombre'''),
      ('customer_phone', 'paid', 'customer_phone = ''0990000001'''),
      ('table_number', 'paid', 'table_number = 9'),
      ('loyalty_member_id (create_order pide consentimiento)', 'paid', format('loyalty_member_id = %L', v_member)),
      ('consent_version y consent_at', 'paid', 'consent_version = ''2020-01-01'', consent_at = now() - interval ''400 days'''),
      ('allergy_notes con health_consent_at', 'paid', 'health_consent_at = now(), allergy_notes = ''PRUEBA maní'''),
      ('anonymized_at', 'paid', 'anonymized_at = now()'),
      ('billing_type, billing_id, billing_name', 'paid', 'billing_type = ''factura'', billing_id = ''0000000000'', billing_name = ''PRUEBA comprador'''),
      ('created_at (F-241)', 'paid', 'created_at = now() - interval ''40 days'''),
      ('state_changed_at (F-241)', 'paid', 'state_changed_at = now() - interval ''40 days'''),
      ('paid_at (control)', 'paid', 'paid_at = now() - interval ''40 days'''),
      ('total (control)', 'paid', 'total = 1'),
      ('stock_deferred → false (N3)', 'res', 'stock_deferred = false'),
      ('reservation_at (fecha de la venta en Finanzas)', 'res', 'reservation_at = now() - interval ''30 days'''),
      ('order_type reserva → restaurante', 'res', 'order_type = ''restaurante'''),
      ('payment_receipt_url a mano (sin receipt_claim)', 'web', format('payment_receipt_url = %L', v_url)),
      ('receipt_deadline_at', 'web', 'receipt_deadline_at = now() + interval ''30 days'''),
      ('payment_method sin cobrar (control F-86)', 'web', 'payment_method = ''efectivo''')
    ) as t(label, target, set_clause)
  loop
    for w in select * from (values ('dueño', v_owner), ('cajera', v_cash)) as x(label, uid) loop
      raise notice 'A · % · % → %', w.label, c.label,
        pg_temp.try_patch(w.uid, 'authenticated',
          case c.target when 'paid' then v_paid when 'res' then v_res else v_web end, c.set_clause);
    end loop;
  end loop;

  -- B) N2: el dueño mueve el cobro de 12 al turno cerrado, y lo saca del turno.
  raise notice 'B · antes: esperado del turno abierto % · del cerrado % (guardado al cerrar %)',
    public.cash_expected(v_s_open), public.cash_expected(v_s_closed),
    (select expected_cash from public.cash_sessions where id = v_s_closed);
  begin
    perform pg_temp.as_user(v_owner);
    set local role authenticated;
    update public.orders set cash_session_id = v_s_closed where id = v_paid;
    reset role;
    raise notice 'B · dueño → turno cerrado: esperado del abierto % · del cerrado % (guardado al cerrar %) · eventos del pedido % · filas de bitácora del pedido %',
      public.cash_expected(v_s_open), public.cash_expected(v_s_closed),
      (select expected_cash from public.cash_sessions where id = v_s_closed),
      (select count(*) from public.order_events where order_id = v_paid),
      (select count(*) from public.audit_log where target_id = v_paid::text);
    raise exception using errcode = 'P0099', message = 'deshacer';
  exception when sqlstate 'P0099' then null;
            when others then raise notice 'B · FRENADO: %', sqlerrm;
  end;
  begin
    perform pg_temp.as_user(v_owner);
    set local role authenticated;
    update public.orders set cash_session_id = null where id = v_paid;
    reset role;
    raise notice 'B · dueño → sin turno: esperado del abierto % · el pedido sigue cobrado en efectivo: %',
      public.cash_expected(v_s_open),
      (select payment_status = 'pagada' and payment_method = 'efectivo' from public.orders where id = v_paid);
    raise exception using errcode = 'P0099', message = 'deshacer';
  exception when sqlstate 'P0099' then null;
            when others then raise notice 'B · FRENADO: %', sqlerrm;
  end;

  -- C) inv. 7: el dueño le pone customer_id a una orden del panel con datos.
  begin
    perform pg_temp.as_user(v_owner);
    set local role authenticated;
    update public.orders
       set customer_id = v_client, customer_phone = '0990000002', billing_type = 'factura',
           billing_id = '0000000000', billing_name = 'PRUEBA comprador'
     where id = v_paid;
    reset role;
    perform pg_temp.as_user(v_client);
    set local role authenticated;
    select count(*) as n, bool_or(customer_phone is not null) as phone, bool_or(billing_id is not null) as ced,
           bool_or(created_by is not null) as creado_por_personal
      into v_seen
      from public.orders where id = v_paid;
    v_export := public.export_my_data()::text;
    reset role;
    raise notice 'C · el cliente ve la orden del panel: % fila(s) · teléfono a la vista %, cédula a la vista %, created_by del personal %, en «Descargar mis datos» %',
      v_seen.n, v_seen.phone, v_seen.ced, v_seen.creado_por_personal,
      position(v_paid::text in v_export) > 0 or position('PRUEBA mesa permisos' in v_export) > 0;
    raise exception using errcode = 'P0099', message = 'deshacer';
  exception when sqlstate 'P0099' then null;
            when others then raise notice 'C · FRENADO: %', sqlerrm;
  end;
  -- Y al revés: el dueño le quita el customer_id a un pedido web del cliente.
  begin
    perform pg_temp.as_user(v_owner);
    set local role authenticated;
    update public.orders set customer_id = null where id = v_web;
    reset role;
    perform pg_temp.as_user(v_client);
    set local role authenticated;
    raise notice 'C · tras quitarle customer_id, el cliente ve su pedido web: % fila(s); en «Descargar mis datos» %',
      (select count(*) from public.orders where id = v_web),
      position(v_web::text in public.export_my_data()::text) > 0;
    reset role;
    raise exception using errcode = 'P0099', message = 'deshacer';
  exception when sqlstate 'P0099' then null;
            when others then raise notice 'C · FRENADO: %', sqlerrm;
  end;

  -- D) inv. 16 y F-85: sin la captura la cocina no empieza; con una URL a mano, sí.
  raise notice 'D · dueño, a la cocina sin captura → %',
    pg_temp.try_patch(v_owner, 'authenticated', v_web, 'status = ''preparando''');
  raise notice 'D · dueño, URL a mano y a la cocina en el mismo PATCH → %',
    pg_temp.try_patch(v_owner, 'authenticated', v_web,
      format('payment_receipt_url = %L, status = ''preparando''', v_url));
  raise notice 'D · el archivo de esa URL existe en Storage: %',
    exists (select 1 from storage.objects where bucket_id = 'payment-receipts'
             and name = substr(v_url, char_length(public.app_storage_host()
                                                 || '/storage/v1/object/public/payment-receipts/') + 1));

  -- E) Cliente y anon sobre orders; las tablas hijas por la API.
  raise notice 'E · cliente, su propio pedido (notes) → %',
    pg_temp.try_patch(v_client, 'authenticated', v_web, 'notes = ''PRUEBA''');
  raise notice 'E · anon, un pedido web (notes) → %',
    pg_temp.try_patch(null, 'anon', v_web, 'notes = ''PRUEBA''');
  raise notice 'E · dueño, order_items UPDATE precio → %',
    pg_temp.try_sql(v_owner, 'authenticated', format('update public.order_items set unit_price = 0 where order_id = %L', v_paid));
  raise notice 'E · dueño, order_items DELETE → %',
    pg_temp.try_sql(v_owner, 'authenticated', format('delete from public.order_items where order_id = %L', v_paid));
  raise notice 'E · dueño, order_items INSERT → %',
    pg_temp.try_sql(v_owner, 'authenticated', format(
      'insert into public.order_items (order_id, name, quantity, unit_price, subtotal) values (%L, ''PRUEBA'', 1, 1, 1)', v_paid));
  raise notice 'E · cajera, order_items UPDATE → %',
    pg_temp.try_sql(v_cash, 'authenticated', format('update public.order_items set quantity = 2 where order_id = %L', v_paid));
  raise notice 'E · dueño, orders DELETE → %',
    pg_temp.try_sql(v_owner, 'authenticated', format('delete from public.orders where id = %L', v_paid));
  raise notice 'E · dueño, order_events INSERT → %',
    pg_temp.try_sql(v_owner, 'authenticated', format(
      'insert into public.order_events (order_id, event, actor, note) values (%L, ''ajuste'', auth.uid(), ''PRUEBA'')', v_paid));
  raise notice 'E · dueño, order_events UPDATE → %',
    pg_temp.try_sql(v_owner, 'authenticated', format('update public.order_events set note = ''PRUEBA'' where order_id = %L', v_paid));
  raise notice 'E · dueño, order_events DELETE → %',
    pg_temp.try_sql(v_owner, 'authenticated', format('delete from public.order_events where order_id = %L', v_paid));
  raise notice 'E · anon, order_events INSERT → %',
    pg_temp.try_sql(null, 'anon', format(
      'insert into public.order_events (order_id, event, note) values (%L, ''ajuste'', ''PRUEBA'')', v_paid));
  raise notice 'E · anon, order_events SELECT → %',
    pg_temp.try_sql(null, 'anon', format('select * from public.order_events where order_id = %L', v_paid));
  raise notice 'E · dueño, order_adjustments UPDATE → %',
    pg_temp.try_sql(v_owner, 'authenticated', 'update public.order_adjustments set note = ''PRUEBA'' where false');
  raise notice 'E · dueño, refund_requests INSERT → %',
    pg_temp.try_sql(v_owner, 'authenticated', format(
      'insert into public.refund_requests (branch_id, order_id, kind, amount, method, reason_code, requested_by) values (%L, %L, ''cancel'', 1, ''efectivo'', ''x'', auth.uid())',
      v_main, v_paid));
  raise notice 'E · dueño, reservation_payments INSERT → %',
    pg_temp.try_sql(v_owner, 'authenticated',
      'insert into public.reservation_payments (reservation_id, amount, method) select id, 1, ''efectivo'' from public.reservations limit 1');
end $$;
