-- =====================================================================
-- Sonda verif-permisos-datos-1 · verificación adversaria de la lente
-- «Permisos y datos personales» (E3). Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que SIEMPRE se deshace). Datos: solo «PRUEBA …».
--
-- Qué comprueba, además de lo que ya miden ordenes-permisos-datos-1 a -8:
--   1) permisos-datos-1: cuántos eventos y filas de bitácora NUEVAS deja el
--      PATCH del dueño de cash_session_id (la sonda 1 B imprimía el total,
--      que incluye el «creado» del INSERT);
--   2) permisos-datos-2: el dueño pone anonymized_at = now() por PATCH en un
--      pedido viejo con contacto y la conservación lo salta (el teléfono
--      sigue);
--   3) extra: anon conserva SELECT y UPDATE en orders (relacl anon=rw) y
--      solo la RLS lo deja en 0 filas;
--   4) permisos-datos-7: el cliente lee también order_item_modifiers de su
--      pedido (inventory_item_id y quantity_delta de la receta);
--   5) permisos-datos-2: el dueño quita health_consent_at por PATCH y las
--      alergias de las líneas se borran sin evento ni bitácora.
-- =====================================================================

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
create or replace function pg_temp.mk_user(p_tag text, p_role text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'prueba-verif-' || p_tag || '-' || v_id || '@ci.test');
  if p_role is not null then
    update public.profiles set role = p_role::public.profile_role where id = v_id;
  end if;
  return v_id;
end $$;
create or replace function pg_temp.patch(p_uid uuid, p_role text, p_sql text) returns text language plpgsql as $$
declare n int;
begin
  perform pg_temp.as_user(p_uid);
  execute format('set local role %I', p_role);
  execute p_sql;
  get diagnostics n = row_count;
  reset role;
  perform pg_temp.as_user(null);
  return n || ' fila(s)';
exception when others then
  return 'FRENADO ' || sqlstate || ': ' || left(sqlerrm, 100);
end $$;

do $$
declare
  v_main   uuid := (select id from public.branches where is_default limit 1);
  v_owner  uuid := pg_temp.mk_user('duenio', 'admin');
  v_client uuid := pg_temp.mk_user('cliente', null);
  v_reg    uuid;
  v_sess   uuid;
  v_paid   uuid;
  v_old    uuid;
  v_web    uuid;
  v_line   uuid;
  v_ev0    int; v_au0 int;
  v_r      jsonb;
  v_seen   record;
begin
  perform pg_temp.as_user(null);
  select id into v_reg from public.cash_registers where branch_id = v_main order by id limit 1;
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opening_float, status)
  values (v_reg, v_main, v_owner, 20, 'open') returning id into v_sess;

  -- 1) Rastro del PATCH del dueño de cash_session_id.
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             branch_id, created_by, channel, cash_session_id, paid_at, paid_by, table_number)
  values ('PRUEBA verif cobro', 'restaurante', 'entregado', 'pagada', 'efectivo', 12, 12,
          v_main, v_owner, 'dine_in', v_sess, now(), v_owner, 3)
  returning id into v_paid;
  v_ev0 := (select count(*) from public.order_events where order_id = v_paid);
  v_au0 := (select count(*) from public.audit_log where target_id = v_paid::text);
  raise notice '1 · eventos del pedido tras el INSERT (el «creado» del disparador): % · bitácora: %', v_ev0, v_au0;
  raise notice '1 · dueño, PATCH cash_session_id = null → % · eventos nuevos % · bitácora nueva %',
    pg_temp.patch(v_owner, 'authenticated', format('update public.orders set cash_session_id = null where id = %L', v_paid)),
    (select count(*) from public.order_events where order_id = v_paid) - v_ev0,
    (select count(*) from public.audit_log where target_id = v_paid::text) - v_au0;

  -- 2) anonymized_at a mano y la conservación.
  insert into public.orders (customer_name, customer_phone, order_type, status, payment_status, payment_method,
                             subtotal, total, address, branch_id, channel, created_at, paid_at)
  values ('PRUEBA verif viejo', '0990000007', 'domicilio', 'entregado', 'pagada', 'efectivo', 10, 10,
          'PRUEBA calle', v_main, 'delivery', now() - interval '100 days', now() - interval '100 days')
  returning id into v_old;
  raise notice '2 · dueño, PATCH anonymized_at = now() en un pedido entregado de hace 100 días con teléfono → %',
    pg_temp.patch(v_owner, 'authenticated', format('update public.orders set anonymized_at = now() where id = %L', v_old));
  v_r := public.run_scheduled_retention('manual');
  raise notice '2 · corrida de conservación: ok % · el pedido conserva el teléfono: % · la dirección: % · lo cuenta como anonimizado: %',
    v_r->>'ok',
    (select customer_phone is not null from public.orders where id = v_old),
    (select address is not null from public.orders where id = v_old),
    (select anonymized_at is not null from public.orders where id = v_old);

  -- 3) anon sobre orders: permiso de tabla y lo que la RLS deja.
  raise notice '3 · anon tiene SELECT en orders: % · UPDATE: % · DELETE: % · INSERT: %',
    has_table_privilege('anon', 'public.orders', 'SELECT'), has_table_privilege('anon', 'public.orders', 'UPDATE'),
    has_table_privilege('anon', 'public.orders', 'DELETE'), has_table_privilege('anon', 'public.orders', 'INSERT');
  raise notice '3 · policies de orders para anon: %',
    (select count(*) from pg_policies where schemaname = 'public' and tablename = 'orders' and 'anon' = any(roles));
  perform pg_temp.as_user(null);
  set local role anon;
  raise notice '3 · anon, select count(*) from orders → % fila(s) (de % en la base)',
    (select count(*) from public.orders), 0;
  reset role;
  raise notice '3 · anon, UPDATE notes de todos los pedidos → %',
    pg_temp.patch(null, 'anon', 'update public.orders set notes = ''PRUEBA'' where true');

  -- 4) Lo que el cliente lee de order_item_modifiers de su pedido.
  insert into public.orders (customer_name, customer_id, order_type, status, payment_status, payment_method,
                             subtotal, total, branch_id, channel, consent_version, consent_at, health_consent_at,
                             allergy_notes)
  values ('PRUEBA verif web', v_client, 'para_llevar', 'entregado', 'pagada', 'efectivo', 15, 15, v_main, 'web',
          to_char(now(), 'YYYY-MM-DD'), now(), now(), 'PRUEBA maní')
  returning id into v_web;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal, allergens)
  values (v_web, 'PRUEBA plato verif', 1, 15, 15, array['mani']::public.allergen[]) returning id into v_line;
  insert into public.order_item_modifiers (order_item_id, name, action, price_delta, inventory_item_id, quantity_delta)
  values (v_line, 'PRUEBA sin cebolla', 'remove', 0, (select id from public.inventory_items order by id limit 1), -0.05);
  perform pg_temp.as_user(v_client);
  set local role authenticated;
  select count(*) as n, bool_or(inventory_item_id is not null) as insumo, bool_or(quantity_delta is not null) as delta
    into v_seen from public.order_item_modifiers where order_item_id = v_line;
  reset role;
  raise notice '4 · el cliente lee los modificadores de su línea: % fila(s) · con el insumo de la receta % · con la cantidad %',
    v_seen.n, v_seen.insumo, v_seen.delta;

  -- 5) El dueño retira el permiso de salud por PATCH: las alergias de la línea se borran, sin rastro.
  v_ev0 := (select count(*) from public.order_events where order_id = v_web);
  v_au0 := (select count(*) from public.audit_log where target_id = v_web::text);
  raise notice '5 · antes: alergias de la línea % · dueño, PATCH health_consent_at = null → % · después: alergias de la línea % · allergy_notes sigue: % · eventos nuevos % · bitácora nueva %',
    (select cardinality(coalesce(allergens, '{}')) from public.order_items where id = v_line),
    pg_temp.patch(v_owner, 'authenticated', format('update public.orders set health_consent_at = null where id = %L', v_web)),
    (select cardinality(coalesce(allergens, '{}')) from public.order_items where id = v_line),
    (select allergy_notes is not null from public.orders where id = v_web),
    (select count(*) from public.order_events where order_id = v_web) - v_ev0,
    (select count(*) from public.audit_log where target_id = v_web::text) - v_au0;
end $$;
