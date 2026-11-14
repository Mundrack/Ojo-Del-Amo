-- Sonda modulos-inventario-gerencia-2 (revisión E5, 29-oct). Se deshace sola.
-- (f) Error de tipeo en el precio de una compra y anularla: ¿el promedio vuelve?
-- (g) Una compra con fecha de la semana pasada: ¿cómo queda el libro?
-- (h) set_recipe con un insumo archivado.
-- (i) Archivar un insumo con stock: valor de Inventario frente a inventory_valuation.
-- (j) «Qué comprar»: nivel de Inventario (mínimo efectivo) frente a Marketing → Compras.
-- (k) Quien lleva la carta (menu.manage) cambia por REST el precio y el objetivo de producción.
-- (l) Una compra con fecha futura.
\set ON_ERROR_STOP on
\pset footer off

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
create temp table t_ids (k text primary key, v uuid);
grant all on t_ids to authenticated;

do $$
declare v_admin uuid := gen_random_uuid(); v_menu uuid := gen_random_uuid(); v_role uuid;
begin
  insert into auth.users (id, email) values (v_admin, 'prueba-admin-' || v_admin || '@ci.test');
  update public.profiles set role = 'admin' where id = v_admin;
  insert into auth.users (id, email) values (v_menu, 'prueba-carta-' || v_menu || '@ci.test');
  update public.profiles set role = 'personal' where id = v_menu;
  insert into public.staff_members (tenant_id, user_id, full_name, cedula, email, status, must_change_password)
  values (public.current_tenant_id(), v_menu, 'PRUEBA carta', '99' || lpad((floor(random() * 100000000))::text, 8, '0'),
          'prueba-carta-' || v_menu || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA carta ' || v_menu) returning id into v_role;
  insert into public.role_permissions (role_id, permission_key) values (v_role, 'menu.manage'), (v_role, 'audit.view');
  insert into public.staff_roles (user_id, role_id) values (v_menu, v_role);
  insert into t_ids values ('admin', v_admin), ('menu', v_menu);
end $$;

set local role authenticated;
select pg_temp.as_user((select v from t_ids where k = 'admin'));

-- (f) 10 kg a $1; se compran 10 kg y se escribe $30 en vez de $3; se anula.
insert into public.inventory_items (name, unit, quantity, avg_cost, category)
values ('PRUEBA insumo tipeo', 'kg', 10, 1, 'otros');
select 'f1 compra con tipeo' as paso,
       public.register_purchase(jsonb_build_object('item_name', 'PRUEBA insumo tipeo',
         'inventory_item_id', (select id from public.inventory_items where name = 'PRUEBA insumo tipeo'),
         'quantity', 10, 'unit', 'kg', 'unit_price', 30), true) ->> 'avg_cost' as promedio;
select 'f2 anular' as paso,
       public.void_purchase((select id from public.purchases where item_name = 'PRUEBA insumo tipeo'), 'PRUEBA tipeo')->>'ok' as ok;
select 'f3 tras anular' as paso, quantity, avg_cost, round(quantity * avg_cost, 2) as valor_libro, 10.00 as valor_real
  from public.inventory_items where name = 'PRUEBA insumo tipeo';

-- (g) Una venta (merma como sustituto) hoy y después una compra fechada hace 7 días.
insert into public.inventory_items (name, unit, quantity, avg_cost, category)
values ('PRUEBA insumo fecha', 'kg', 5, 2, 'otros');
select 'g1 merma de hoy' as paso,
       public.adjust_stock(jsonb_build_object('id', (select id from public.inventory_items where name = 'PRUEBA insumo fecha'),
         'kind', 'merma', 'quantity', 2, 'reason', 'PRUEBA merma'))->>'ok' as ok;
select 'g2 compra fechada hace 7 días' as paso,
       public.register_purchase(jsonb_build_object('item_name', 'PRUEBA insumo fecha',
         'inventory_item_id', (select id from public.inventory_items where name = 'PRUEBA insumo fecha'),
         'quantity', 10, 'unit', 'kg', 'unit_price', 2,
         'purchased_at', (now() - interval '7 days')::text), true)->>'ok' as ok;
select 'g3 el libro en el orden de la pantalla (at desc)' as paso, kind, quantity, balance_after,
       (at at time zone 'America/Guayaquil')::date as dia
  from public.inventory_movements
 where inventory_item_id = (select id from public.inventory_items where name = 'PRUEBA insumo fecha')
 order by at desc, id desc;

-- (h) Receta con un insumo ya archivado.
insert into public.inventory_items (name, unit, quantity, avg_cost, category)
values ('PRUEBA insumo archivado', 'kg', 3, 4, 'otros');
update public.inventory_items set archived_at = now() where name = 'PRUEBA insumo archivado';
insert into public.menu_items (name, category, price, is_active)
values ('PRUEBA plato', 'entradas', 5, true);
select 'h1 set_recipe con insumo archivado' as paso,
       public.set_recipe((select id from public.menu_items where name = 'PRUEBA plato'), 20,
         jsonb_build_array(jsonb_build_object('inventory_item_id',
           (select id from public.inventory_items where name = 'PRUEBA insumo archivado'), 'quantity_needed', 0.16)))->>'ok' as ok;

-- (i) Valor: lo que suma Inventario (no archivados) frente a inventory_valuation (todos).
select 'i1 valor' as paso,
       (select round(sum(quantity * avg_cost), 2) from public.inventory_items where archived_at is null) as inventario_pantalla,
       (public.inventory_valuation()->>'total')::numeric as movimientos_pantalla,
       (select round(sum(quantity * avg_cost), 2) from public.inventory_items where archived_at is not null) as diferencia_archivados;

-- (j) Un insumo nuevo sin mínimo manual en una receta con objetivo: nivel de Inventario y sugerencia de Compras.
insert into public.inventory_items (name, unit, quantity, avg_cost, category)
values ('PRUEBA insumo objetivo', 'kg', 1, 5, 'otros');
insert into public.menu_items (name, category, price, is_active)
values ('PRUEBA plato objetivo', 'entradas', 5, true);
select 'j0 receta' as paso, public.set_recipe((select id from public.menu_items where name = 'PRUEBA plato objetivo'), 20,
         jsonb_build_array(jsonb_build_object('inventory_item_id',
           (select id from public.inventory_items where name = 'PRUEBA insumo objetivo'), 'quantity_needed', 0.16)))->>'ok' as ok;
-- Un insumo archivado con mínimo manual y en 0 (para ver si Compras lo sugiere).
insert into public.inventory_items (name, unit, quantity, avg_cost, category, min_quantity)
values ('PRUEBA insumo viejo', 'kg', 0, 0, 'otros', 5);
update public.inventory_items set archived_at = now() where name = 'PRUEBA insumo viejo';
reset role;
select 'j1 Inventario: cantidad / mínimo efectivo' as paso, i.name, i.quantity,
       greatest(coalesce(i.min_quantity, 0), 0.16 * 20) as minimo_efectivo,
       round(i.quantity / greatest(coalesce(i.min_quantity, 0), 0.16 * 20), 3) as cobertura_0_a_1
  from public.inventory_items i where i.name = 'PRUEBA insumo objetivo';
select 'j2 Compras: inventory_coverage_rows' as paso, r.name, r.stock_now, r.min_quantity, r.suggested_qty
  from public.inventory_coverage_rows(4) r where r.name in ('PRUEBA insumo objetivo', 'PRUEBA insumo viejo');

-- (k) Carta por REST.
set local role authenticated;
select pg_temp.as_user((select v from t_ids where k = 'menu'));
update public.menu_items set price = 1.50, target_batch = 500 where name = 'PRUEBA plato objetivo';
select 'k1 cambió' as paso, price, target_batch from public.menu_items where name = 'PRUEBA plato objetivo';
select 'k2 ¿set_recipe para quien lleva la carta?' as paso,
       public.set_recipe((select id from public.menu_items where name = 'PRUEBA plato objetivo'), 7, '[]'::jsonb)->>'error' as error;
reset role;
select 'k3 huellas del cambio de precio' as paso, count(*) as filas_bitacora
  from public.audit_log where target_id = (select id::text from public.menu_items where name = 'PRUEBA plato objetivo')
    and created_at > now() - interval '1 hour';

-- (l) Compra con fecha futura.
set local role authenticated;
select pg_temp.as_user((select v from t_ids where k = 'admin'));
select 'l1 compra fechada en 2027' as paso,
       public.register_purchase(jsonb_build_object('item_name', 'PRUEBA compra futura', 'quantity', 1, 'unit', 'unidad',
         'unit_price', 50, 'purchased_at', '2027-06-01T12:00:00-05:00'), false)->>'ok' as ok;
reset role;
select 'l2 guardada' as paso, (purchased_at at time zone 'America/Guayaquil')::date as dia, total
  from public.purchases where item_name = 'PRUEBA compra futura';
