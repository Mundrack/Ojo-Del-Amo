-- =====================================================================
-- Un pedido de otro negocio no existe para quien llama (B9.1, F-37;
-- migración 20261027080000) · pruebas como postgres (CI y npm run
-- ci:local). Cada bloque va en una transacción que se deshace.
--
-- 1) Con un segundo negocio (su entidad, su sucursal y un pedido cobrado),
--    el dueño del primero recibe not_found en cada RPC que recibe un pedido,
--    y el pedido queda igual. Con un pedido propio, las mismas llamadas sí
--    pasan de esa revisión (el control).
-- 2) Las 13 funciones de la migración que siguen vigentes llaman a
--    order_in_my_tenant (F-18 borró demo_clear_delivery_locations).
-- 3) La cuenta de una reserva de otro negocio (segunda tanda, migración
--    20261027090000): add_order_items responde not_found y la reserva queda
--    igual (antes la reabría).
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_admin(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'f37-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Sin disparadores (para sembrar el pedido del otro negocio tal cual): en
-- Supabase, postgres solo cambia session_replication_role con set local
-- dentro de plpgsql.
create or replace function pg_temp.replica(p_on boolean) returns void language plpgsql as $$
begin
  if p_on then
    set local session_replication_role = replica;
  else
    set local session_replication_role = origin;
  end if;
end $$;
-- Un pedido cobrado y entregado en esa sucursal.
create or replace function pg_temp.paid_order(p_branch uuid, p_name text) returns uuid language plpgsql as $$
declare v_id uuid;
begin
  perform pg_temp.replica(true);
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status,
                             subtotal, total, branch_id)
  values (p_name, 'para_llevar', 'efectivo', 'pagada', 'entregado', 9, 9, p_branch)
  returning id into v_id;
  perform pg_temp.replica(false);
  return v_id;
end $$;
-- Las llamadas de la prueba con ese pedido (los datos pasan la validación de
-- cada función: los códigos son de su lista y sin nota obligatoria).
create or replace function pg_temp.calls(p_order uuid) returns text[] language sql as $$
  select array[
    format('select public.cancel_order(%L)', jsonb_build_object('order_id', p_order, 'reason_code', 'customer_request')),
    format('select public.void_order(%L)', jsonb_build_object('order_id', p_order, 'reason_code', 'restaurant_error')),
    format('select public.confirm_payment(%L)', jsonb_build_object('order_id', p_order, 'method', 'efectivo')),
    format('select public.add_courtesy_item(%L)', jsonb_build_object('order_id', p_order,
           'menu_item_id', (select id from public.menu_items where is_active order by id limit 1),
           'quantity', 1, 'reason_code', 'guest')),
    format('select public.correct_order_item(%L)', jsonb_build_object('order_id', p_order,
           'item_id', gen_random_uuid(), 'quantity', 1, 'reason_code', 'quality')),
    format('select public.reopen_order(%L)', jsonb_build_object('order_id', p_order, 'reason_code', 'status_by_mistake')),
    format('select public.close_not_picked_up(%L)', jsonb_build_object('order_id', p_order)),
    format('select public.get_charge_rule(%L)', p_order),
    format('select public.prepare_invoice(%L)', p_order),
    format('select public.mark_driver_paid(%L, true)', p_order)];
$$;

-- ---------------------------------------------------------------------
-- 1) El pedido de otro negocio
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
insert into public.module_switches (key, enabled) values ('module_facturacion', true)
on conflict (tenant_id, key) do update set enabled = true;
do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_tenant uuid;
  v_entity uuid;
  v_branch uuid;
  v_other  uuid;
  v_mine   uuid;
  v_before jsonb;
  v_call   text;
  v_r      jsonb;
  v_passed int := 0;
begin
  -- El otro negocio es más nuevo: current_tenant_id() sigue siendo el de la base.
  insert into public.tenants (slug, name)
  values ('ci-f37-' || substr(md5(random()::text), 1, 8), 'CI F-37 otro negocio') returning id into v_tenant;
  insert into public.legal_entities (tenant_id, legal_name) values (v_tenant, 'CI F-37 entidad')
  returning id into v_entity;
  insert into public.branches (tenant_id, legal_entity_id, name) values (v_tenant, v_entity, 'CI F-37 sucursal')
  returning id into v_branch;
  if public.current_tenant_id() = v_tenant then
    raise exception 'FALLA §1: la prueba necesita que el negocio de la base sea el más viejo';
  end if;
  v_other := pg_temp.paid_order(v_branch, 'CI F-37 ajeno');
  v_mine := pg_temp.paid_order((select id from public.branches where is_default and tenant_id = public.current_tenant_id()),
                               'CI F-37 propio');
  v_before := (select to_jsonb(o) - 'updated_at' from public.orders o where id = v_other);

  perform pg_temp.as_admin(v_admin);
  foreach v_call in array pg_temp.calls(v_other) loop
    execute v_call into v_r;
    if v_r->>'error' is distinct from 'not_found' then
      raise exception 'FALLA §1: % con un pedido de otro negocio → %', v_call, v_r;
    end if;
  end loop;
  if public.order_has_invoice(v_other) then
    raise exception 'FALLA §1: order_has_invoice respondió por un pedido de otro negocio';
  end if;
  if (select to_jsonb(o) - 'updated_at' from public.orders o where id = v_other) is distinct from v_before then
    raise exception 'FALLA §1: el pedido del otro negocio cambió';
  end if;
  -- El control: con el pedido propio, cada llamada pasa de la revisión del
  -- negocio (responde otra cosa: lo que dice su estado, su permiso o la
  -- contraseña; correct_order_item, que el plato no existe).
  foreach v_call in array pg_temp.calls(v_mine) loop
    execute v_call into v_r;
    if v_r->>'error' is distinct from 'not_found' or v_r->>'message' not in ('Ese pedido no existe.', 'Ese pedido no tiene un despacho registrado.') then
      v_passed := v_passed + 1;
    end if;
  end loop;
  if v_passed < array_length(pg_temp.calls(v_mine), 1) - 1 then
    raise exception 'FALLA §1: con un pedido propio, % de % llamadas pasaron la revisión del negocio',
      v_passed, array_length(pg_temp.calls(v_mine), 1);
  end if;
  raise notice 'OK §1: el pedido de otro negocio da not_found en las % llamadas y no cambia; el propio pasa (%)',
    array_length(pg_temp.calls(v_other), 1), v_passed;
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Las funciones de la migración miran el negocio del pedido
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_missing text;
begin
  -- F-18 (docs/41: «quitar de la base la exención de la semilla R37 y retirar
  -- su sembrador»): demo_clear_delivery_locations ya no existe y sale de la
  -- lista; las 13 que quedan siguen igual.
  select string_agg(f, ', ') into v_missing
    from unnest(array['cancel_order(jsonb)', 'void_order(jsonb)', 'confirm_payment(jsonb)',
                      'add_courtesy_item(jsonb)', 'correct_order_item(jsonb)', 'prepare_invoice(uuid)',
                      'dispatch_order(uuid, uuid, numeric)', 'get_charge_rule(uuid)', 'reopen_order(jsonb)',
                      'close_not_picked_up(jsonb)', 'attach_order_receipt(jsonb)', 'order_has_invoice(uuid)',
                      'mark_driver_paid(uuid, boolean)']) f
   where position('order_in_my_tenant' in pg_get_functiondef(('public.' || f)::regprocedure)) = 0;
  if v_missing is not null then
    raise exception 'FALLA §2: no miran el negocio del pedido: %', v_missing;
  end if;
  raise notice 'OK §2: las 13 funciones llaman a order_in_my_tenant';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) La cuenta de una reserva de otro negocio (segunda tanda, migración
--    20261027090000): add_order_items responde not_found y no toca nada
-- ---------------------------------------------------------------------
-- Antes, create_order ya frenaba los platos (la sucursal de otro negocio no
-- existe para él), pero add_order_items reabría antes la reserva cerrada del
-- otro negocio, y sus mensajes decían si la cuenta existía y en qué estado.
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin   uuid := pg_temp.mk_admin();
  v_tenant  uuid;
  v_entity  uuid;
  v_branch  uuid;
  v_res     uuid;
  v_account uuid;
  v_before  jsonb;
  v_r       jsonb;
begin
  insert into public.tenants (slug, name)
  values ('ci-f37b-' || substr(md5(random()::text), 1, 8), 'CI F-37 otro negocio') returning id into v_tenant;
  insert into public.legal_entities (tenant_id, legal_name) values (v_tenant, 'CI F-37 entidad')
  returning id into v_entity;
  insert into public.branches (tenant_id, legal_entity_id, name) values (v_tenant, v_entity, 'CI F-37 sucursal')
  returning id into v_branch;
  perform pg_temp.replica(true);
  insert into public.reservations (tenant_id, branch_id, reserved_at, people_count, holder_name, advance_plan,
                                   channel, status, closed_at)
  values (v_tenant, v_branch, now() - interval '1 day', 2, 'CI F-37 reserva ajena', 'ninguno', 'panel',
          'cerrada', now())
  returning id into v_res;
  insert into public.reservation_accounts (reservation_id, position, name) values (v_res, 1, 'CI F-37 cuenta')
  returning id into v_account;
  perform pg_temp.replica(false);
  v_before := (select to_jsonb(r) from public.reservations r where id = v_res);

  perform pg_temp.as_admin(v_admin);
  v_r := public.add_order_items(jsonb_build_object('account_id', v_account,
           'items', jsonb_build_array(jsonb_build_object(
             'menu_item_id', (select id from public.menu_items where is_active order by id limit 1)))));
  if (select to_jsonb(r) from public.reservations r where id = v_res) is distinct from v_before then
    raise exception 'FALLA §3: la reserva cerrada del otro negocio cambió (%): %', v_r,
      (select to_jsonb(r) - 'id' - 'tenant_id' - 'branch_id' from public.reservations r where id = v_res);
  end if;
  if v_r->>'error' is distinct from 'not_found' then
    raise exception 'FALLA §3: add_order_items con la cuenta de otro negocio → %', v_r;
  end if;
  if exists (select 1 from public.orders where reservation_account_id = v_account) then
    raise exception 'FALLA §3: la cuenta del otro negocio recibió un pedido';
  end if;
  raise notice 'OK §3: la cuenta de una reserva de otro negocio da not_found y su reserva queda igual';
end $$;
rollback;
