-- Sonda verif-inventario-gerencia-1 (verificación adversaria E5, 29-oct). Se deshace sola.
-- (q) set_expense_category de un gasto del LOCAL: ¿Contabilidad ve la huella
--     'expense.category_changed'? (inventario-gerencia-1, segunda parte)
-- (r) end_expense con un último día PASADO: ¿se acepta? ¿septiembre vale 0
--     en Finanzas? (inventario-gerencia-10)
-- (s) INSERT de un gasto con monto 0 por quien tiene expenses.manage
--     (inventario-gerencia-16)
-- (t) Un plato nuevo por REST, sin alérgenos: ¿queda activo y visible para
--     anon? ¿Un segundo INSERT igual choca con el índice único?
--     (inventario-gerencia-5)
\set ON_ERROR_STOP on
\pset footer off

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
create temp table t_ids (k text primary key, v uuid);
grant all on t_ids to authenticated, anon;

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

-- (q) El dueño cambia el rubro de un gasto del local.
set local role authenticated;
select pg_temp.as_user((select v from t_ids where k = 'admin'));
insert into public.expenses (scope, name, amount, frequency, start_date, category)
values ('restaurante', 'PRUEBA local rubro', 100, 'mensual', '2026-01-01', 'otros');
select 'q1 set_expense_category' as paso,
       public.set_expense_category(jsonb_build_object('expense_id',
         (select id from public.expenses where name = 'PRUEBA local rubro'), 'category', 'servicios'))->>'ok' as ok;
reset role;
insert into t_ids select 'local_rubro', id from public.expenses where name = 'PRUEBA local rubro';
select 'q2 fila en audit_log (postgres)' as paso, action, target_type, public.audit_action_area(action) as area
  from public.audit_log where target_id = (select v::text from t_ids where k = 'local_rubro');
set local role authenticated;
select pg_temp.as_user((select v from t_ids where k = 'acc'));
select 'q3 Contabilidad ve el cambio de rubro' as paso, count(*) as filas
  from jsonb_array_elements(public.audit_log_list('{}'::jsonb)->'rows') r
 where r->>'target_id' = (select v::text from t_ids where k = 'local_rubro');
select 'q3b Contabilidad sí lee el gasto del local (RLS)' as paso, count(*) as filas
  from public.expenses where id = (select v from t_ids where k = 'local_rubro');
reset role;

-- (r) Terminar con un último día pasado.
set local role authenticated;
select pg_temp.as_user((select v from t_ids where k = 'admin'));
insert into public.expenses (scope, name, amount, frequency, start_date, category)
values ('restaurante', 'PRUEBA local termina atrás', 300, 'mensual', '2026-01-01', 'otros');
reset role;
-- expense_amount_between es interna (revocada a authenticated): se lee como postgres.
select 'r1 septiembre antes de terminar' as paso,
       public.expense_amount_between((select id from public.expenses where name = 'PRUEBA local termina atrás'), '2026-09-01', '2026-09-30') as sept;
set local role authenticated;
select pg_temp.as_user((select v from t_ids where k = 'admin'));
select 'r2 end_expense con último día 2026-07-15' as paso,
       public.end_expense((select id from public.expenses where name = 'PRUEBA local termina atrás'), '2026-07-15')->>'ok' as ok;
reset role;
select 'r3 septiembre después' as paso,
       public.expense_amount_between((select id from public.expenses where name = 'PRUEBA local termina atrás'), '2026-09-01', '2026-09-30') as sept,
       public.expense_amount_between((select id from public.expenses where name = 'PRUEBA local termina atrás'), '2026-07-01', '2026-07-31') as julio;

-- (s) Monto 0 por REST con expenses.manage.
set local role authenticated;
select pg_temp.as_user((select v from t_ids where k = 'gas'));
insert into public.expenses (scope, name, amount, frequency, start_date, category)
values ('restaurante', 'PRUEBA monto cero', 0, 'mensual', '2026-01-01', 'otros');
select 's1 gasto con monto 0 guardado' as paso, amount from public.expenses where name = 'PRUEBA monto cero';
reset role;

-- (t) Plato nuevo por REST (primera llamada del alta), sin la segunda.
set local role authenticated;
select pg_temp.as_user((select v from t_ids where k = 'admin'));
insert into public.menu_items (name, category, price, is_active)
values ('PRUEBA plato dos llamadas', 'entradas', 7.5, true);
reset role;
insert into t_ids select 'plato', id from public.menu_items where name = 'PRUEBA plato dos llamadas';
select 't1 plato tras el INSERT' as paso, is_active,
       (select count(*) from public.menu_item_allergens a where a.menu_item_id = m.id) as alergenos
  from public.menu_items m where id = (select v from t_ids where k = 'plato');
set local role anon;
select 't2 anon lo ve en la carta pública' as paso, count(*) as filas
  from public.menu_items where id = (select v from t_ids where k = 'plato');
reset role;
-- El reintento del editor en modo «nuevo»: otro INSERT con el mismo nombre y categoría.
set local role authenticated;
select pg_temp.as_user((select v from t_ids where k = 'admin'));
do $$
begin
  insert into public.menu_items (name, category, price, is_active)
  values ('PRUEBA plato dos llamadas', 'entradas', 7.5, true);
  raise notice 't3 segundo INSERT: entró (sin índice único)';
exception when others then
  raise notice 't3 segundo INSERT: % · %', sqlstate, left(sqlerrm, 90);
end $$;
reset role;
