-- =====================================================================
-- Sonda ordenes-permisos-datos-6 · E3, lente «Permisos y datos personales»
-- (invariante 15 de docs/03 y F-248: las alergias de una línea solo existen
-- con el permiso de salud de su pedido). Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que SIEMPRE se deshace). Datos: solo «PRUEBA …».
--
-- Una reserva del panel con dos cuentas: «PRUEBA Ana» pide un plato con
-- alergia (maní, con el permiso de salud) y otro sin alergias; «PRUEBA Luis»,
-- uno sin alergias. Con «Pasar platos» (move_reservation_item) el plato con
-- alergia pasa a la cuenta de Luis. Se mira si la cuenta que lo recibe tiene
-- la fecha del permiso y, como hacen la conservación y «Borrar mi cuenta»
-- (health_consent_at → null en los pedidos de la reserva), si esas alergias
-- se borran.
-- Control: «Juntar cuentas» (merge_reservation_accounts) sí pasa la fecha.
-- =====================================================================

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
create or replace function pg_temp.acc_order(p_res uuid, p_name text) returns uuid language sql as $$
  select o.id from public.orders o join public.reservation_accounts a on a.id = o.reservation_account_id
   where a.reservation_id = p_res and a.name = p_name;
$$;
create or replace function pg_temp.acc(p_res uuid, p_name text) returns uuid language sql as $$
  select id from public.reservation_accounts where reservation_id = p_res and name = p_name;
$$;

do $$
declare
  v_owner  uuid := gen_random_uuid();
  v_dish   uuid;
  v_plain  uuid;
  v_r      jsonb;
  v_res    uuid;
  v_ana    uuid;
  v_luis   uuid;
  v_line   uuid;
  v_res2   uuid;
begin
  perform pg_temp.as_user(null);
  delete from public.rate_limits;
  insert into auth.users (id, email) values (v_owner, 'prueba-alergias-duenio-' || v_owner || '@ci.test');
  update public.profiles set role = 'admin' where id = v_owner;
  insert into public.menu_items (name, category, price, is_active)
  values ('PRUEBA plato con alergia', (select category from public.menu_items m
                                         join public.menu_categories c on c.key = m.category
                                        where m.is_active and not coalesce(c.reservation_only, false)
                                          and not coalesce(c.is_addon, false)
                                        order by m.id limit 1), 5.00, true)
  returning id into v_dish;
  insert into public.menu_items (name, category, price, is_active)
  values ('PRUEBA plato sin alergia', (select category from public.menu_items where id = v_dish), 4.00, true)
  returning id into v_plain;

  perform pg_temp.as_user(v_owner);
  v_r := public.create_reservation(
    jsonb_build_object('client_ref', gen_random_uuid(), 'customer_name', 'PRUEBA reserva alergias',
                       'customer_phone', '0990000005', 'reservation_at', now() + interval '3 hours',
                       'people_count', 4, 'advance_plan', 'ninguno', 'health_consent', true),
    jsonb_build_array(
      jsonb_build_object('name', 'PRUEBA Ana', 'items', jsonb_build_array(
        jsonb_build_object('menu_item_id', v_dish, 'quantity', 1, 'allergens', jsonb_build_array('mani')),
        jsonb_build_object('menu_item_id', v_plain, 'quantity', 1))),
      jsonb_build_object('name', 'PRUEBA Luis', 'items', jsonb_build_array(
        jsonb_build_object('menu_item_id', v_plain, 'quantity', 1)))));
  if (v_r->>'ok')::boolean is not true then
    raise exception 'PRUEBA: no se creó la reserva: %', v_r;
  end if;
  v_res := (v_r->>'reservation_id')::uuid;
  v_ana := pg_temp.acc_order(v_res, 'PRUEBA Ana');
  v_luis := pg_temp.acc_order(v_res, 'PRUEBA Luis');
  select id into v_line from public.order_items where order_id = v_ana and cardinality(coalesce(allergens, '{}')) > 0;
  raise notice 'Al reservar: permiso de salud de la cuenta de Ana % · de la de Luis % · líneas con alergia en Ana %',
    (select health_consent_at is not null from public.orders where id = v_ana),
    (select health_consent_at is not null from public.orders where id = v_luis),
    (select count(*) from public.order_items where order_id = v_ana and cardinality(coalesce(allergens, '{}')) > 0);

  v_r := public.move_reservation_item(jsonb_build_object('item_id', v_line, 'account_id',
                                                         pg_temp.acc(v_res, 'PRUEBA Luis'), 'quantity', 1));
  raise notice 'Pasar el plato con alergia a Luis: ok % %', v_r->>'ok', coalesce(v_r->>'message', '');
  raise notice 'Después: la línea con alergia está en la cuenta de Luis % · permiso de salud de esa cuenta %',
    (select order_id = v_luis from public.order_items where id = v_line),
    (select health_consent_at is not null from public.orders where id = v_luis);

  -- Como la conservación (paso c) y delete_my_account: el permiso se retira en
  -- los pedidos de la reserva.
  perform pg_temp.as_user(null);
  update public.orders set health_consent_at = null, allergy_notes = null
   where id in (v_ana, v_luis) and health_consent_at is not null;
  raise notice 'Retirado el permiso (como la conservación): la línea movida conserva sus alergias: %',
    (select cardinality(coalesce(allergens, '{}')) > 0 from public.order_items where id = v_line);

  -- Control con «Juntar cuentas».
  perform pg_temp.as_user(v_owner);
  v_r := public.create_reservation(
    jsonb_build_object('client_ref', gen_random_uuid(), 'customer_name', 'PRUEBA reserva alergias 2',
                       'customer_phone', '0990000006', 'reservation_at', now() + interval '4 hours',
                       'people_count', 4, 'advance_plan', 'ninguno', 'health_consent', true),
    jsonb_build_array(
      jsonb_build_object('name', 'PRUEBA Ana', 'items', jsonb_build_array(
        jsonb_build_object('menu_item_id', v_dish, 'quantity', 1, 'allergens', jsonb_build_array('mani')))),
      jsonb_build_object('name', 'PRUEBA Luis', 'items', jsonb_build_array(
        jsonb_build_object('menu_item_id', v_plain, 'quantity', 1)))));
  v_res2 := (v_r->>'reservation_id')::uuid;
  v_r := public.merge_reservation_accounts(jsonb_build_object(
           'from_account_id', pg_temp.acc(v_res2, 'PRUEBA Ana'), 'to_account_id', pg_temp.acc(v_res2, 'PRUEBA Luis')));
  raise notice 'Control · juntar Ana en Luis: ok % % · permiso de salud de la cuenta de Luis %',
    v_r->>'ok', coalesce(v_r->>'message', ''),
    (select health_consent_at is not null from public.orders where id = pg_temp.acc_order(v_res2, 'PRUEBA Luis'));
  perform pg_temp.as_user(null);
end $$;
