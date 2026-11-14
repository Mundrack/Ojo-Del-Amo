-- Sonda modulos-inventario-gerencia-1 (revisión E5, 29-oct). Se deshace sola.
-- (a) end_expense de un gasto del HOGAR: ¿su huella en la bitácora la ve
--     Contabilidad (finance.view + audit.view)? void_expense como control.
-- (b) Anular una compra: ¿vuelve el costo promedio al de antes?
-- (c) adjust_stock «ajuste» sin motivo: ¿se acepta?
-- (d) register_purchase con una unidad distinta a la del insumo.
-- (e) Gasto insertado por REST: ¿deja huella de quién lo cargó?
\set ON_ERROR_STOP on
\pset footer off

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;

create temp table t_ids (k text primary key, v uuid);
grant all on t_ids to authenticated;

do $$
declare v_admin uuid := gen_random_uuid(); v_acc uuid := gen_random_uuid(); v_gas uuid := gen_random_uuid(); v_role uuid;
begin
  insert into auth.users (id, email) values (v_admin, 'prueba-admin-' || v_admin || '@ci.test');
  update public.profiles set role = 'admin' where id = v_admin;
  insert into auth.users (id, email) values (v_acc, 'prueba-acc-' || v_acc || '@ci.test');
  update public.profiles set role = 'personal' where id = v_acc;
  insert into public.staff_members (tenant_id, user_id, full_name, cedula, email, status, must_change_password)
  values (public.current_tenant_id(), v_acc, 'PRUEBA contabilidad', '99' || lpad((floor(random() * 100000000))::text, 8, '0'),
          'prueba-acc-' || v_acc || '@ci.test', 'active', false);
  insert into public.staff_roles (user_id, role_id)
  values (v_acc, (select id from public.roles where system_key = 'accounting' limit 1));
  -- Un rol propio con solo expenses.manage (para (e)).
  insert into auth.users (id, email) values (v_gas, 'prueba-gas-' || v_gas || '@ci.test');
  update public.profiles set role = 'personal' where id = v_gas;
  insert into public.staff_members (tenant_id, user_id, full_name, cedula, email, status, must_change_password)
  values (public.current_tenant_id(), v_gas, 'PRUEBA gastos', '99' || lpad((floor(random() * 100000000))::text, 8, '0'),
          'prueba-gas-' || v_gas || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA gastos ' || v_gas) returning id into v_role;
  insert into public.role_permissions (role_id, permission_key) values (v_role, 'expenses.manage');
  insert into public.staff_roles (user_id, role_id) values (v_gas, v_role);
  insert into t_ids values ('admin', v_admin), ('acc', v_acc), ('gas', v_gas);
end $$;

-- (a) El dueño registra dos gastos del hogar; termina uno y anula el otro.
set local role authenticated;
select pg_temp.as_user((select v from t_ids where k = 'admin'));
insert into public.expenses (scope, name, amount, frequency, start_date, category)
values ('hogar', 'PRUEBA hogar terminado', 321, 'mensual', '2026-01-01', 'otros'),
       ('hogar', 'PRUEBA hogar anulado', 123, 'mensual', '2026-01-01', 'otros');
select 'a1 end_expense hogar' as paso,
       public.end_expense((select id from public.expenses where name = 'PRUEBA hogar terminado'), '2026-10-31')->>'ok' as ok;
select 'a2 void_expense hogar' as paso,
       public.void_expense((select id from public.expenses where name = 'PRUEBA hogar anulado'), 'PRUEBA motivo')->>'ok' as ok;
reset role;
insert into t_ids select 'hogar_fin', id from public.expenses where name = 'PRUEBA hogar terminado';
insert into t_ids select 'hogar_anul', id from public.expenses where name = 'PRUEBA hogar anulado';

-- Contabilidad lee la bitácora.
set local role authenticated;
select pg_temp.as_user((select v from t_ids where k = 'acc'));
select 'a3 Contabilidad ve' as paso, r->>'action' as action, r->'detail'->>'name' as nombre,
       r->'detail'->>'amount' as monto, coalesce(r->'detail'->>'scope', '(sin scope)') as scope
  from jsonb_array_elements(public.audit_log_list('{}'::jsonb)->'rows') r
 where r->>'target_id' in ((select v::text from t_ids where k = 'hogar_fin'), (select v::text from t_ids where k = 'hogar_anul'));
-- Y por RLS no lee el gasto en sí:
select 'a4 Contabilidad lee la fila del gasto' as paso, count(*) as filas
  from public.expenses where id = (select v from t_ids where k = 'hogar_fin');
reset role;

-- (b) Costo promedio al anular una compra.
set local role authenticated;
select pg_temp.as_user((select v from t_ids where k = 'admin'));
insert into public.inventory_items (name, unit, quantity, avg_cost, category)
values ('PRUEBA insumo costo', 'kg', 10, 1, 'otros');
select 'b1 compra 10 a $3' as paso,
       public.register_purchase(jsonb_build_object('item_name', 'PRUEBA insumo costo',
         'inventory_item_id', (select id from public.inventory_items where name = 'PRUEBA insumo costo'),
         'quantity', 10, 'unit', 'kg', 'unit_price', 3), true) ->> 'avg_cost' as promedio_tras_compra;
select 'b2 anular la compra' as paso,
       public.void_purchase((select id from public.purchases where item_name = 'PRUEBA insumo costo'), 'PRUEBA anulada')->>'message' as msg;
select 'b3 insumo tras anular' as paso, quantity, avg_cost, round(quantity * avg_cost, 2) as valor_libro,
       10 * 1 as valor_esperado
  from public.inventory_items where name = 'PRUEBA insumo costo';
select 'b4 movimientos' as paso, kind, quantity, unit_cost, total_cost, balance_after, avg_cost_after
  from public.inventory_movements
 where inventory_item_id = (select id from public.inventory_items where name = 'PRUEBA insumo costo')
 order by id;

-- (c) Ajuste a la baja sin motivo.
select 'c1 ajuste sin motivo' as paso,
       public.adjust_stock(jsonb_build_object('id', (select id from public.inventory_items where name = 'PRUEBA insumo costo'),
         'kind', 'ajuste', 'quantity', 4)) ->> 'ok' as ok;
select 'c2 movimiento del ajuste' as paso, kind, quantity, total_cost, coalesce(reason, '(sin motivo)') as motivo
  from public.inventory_movements
 where inventory_item_id = (select id from public.inventory_items where name = 'PRUEBA insumo costo')
 order by id desc limit 1;

-- (d) Compra en «unidad» de un insumo que se lleva en kg.
select 'd1 compra 3 «unidad» sobre insumo en kg' as paso,
       public.register_purchase(jsonb_build_object('item_name', 'PRUEBA insumo costo',
         'inventory_item_id', (select id from public.inventory_items where name = 'PRUEBA insumo costo'),
         'quantity', 3, 'unit', 'unidad', 'unit_price', 2), true) ->> 'ok' as ok;
select 'd2 insumo' as paso, unit, quantity from public.inventory_items where name = 'PRUEBA insumo costo';
reset role;

-- (e) Un gasto del local insertado por REST por quien tiene expenses.manage.
set local role authenticated;
select pg_temp.as_user((select v from t_ids where k = 'gas'));
insert into public.expenses (scope, name, amount, frequency, start_date, category)
values ('restaurante', 'PRUEBA gasto por REST', 999, 'mensual', '2020-01-01', 'otros');
reset role;
select 'e1 huellas del alta' as paso,
       (select count(*) from public.audit_log a
         where a.target_id = (select id::text from public.expenses where name = 'PRUEBA gasto por REST')) as filas_bitacora,
       (select count(*) from information_schema.columns
         where table_schema = 'public' and table_name = 'expenses'
           and column_name in ('created_by', 'actor', 'user_id')) as columnas_de_autor;
