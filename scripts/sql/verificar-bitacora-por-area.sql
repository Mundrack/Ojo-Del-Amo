-- =====================================================================
-- La bitácora por área (B9.3, auditoría final parte 6; docs/25 §6.2:
-- «Bitácora: toda / la de su área / la de su área») · pruebas como
-- postgres (CI y npm run ci:local). Cada bloque va en una transacción que
-- se deshace.
--
-- Se siembran filas de la bitácora de cada área (con una marca para
-- contarlas) y se lee con audit_log_list como cada rol:
-- 1) El dueño las ve todas.
-- 2) RRHH: las fichas, la nómina y las cuentas del personal.
-- 3) Contabilidad: la contabilidad, los activos, los gastos del local (no
--    los del hogar), la caja, la facturación, los pedidos, el inventario y
--    la nómina (la aprueba); ni las fichas ni las cuentas del personal.
-- 4) Un rol propio con solo audit.view: lo que esa persona hizo, nada más.
-- 5) Sin audit.view: forbidden.
-- 6) D60 (F-315), con las funciones reales: el hogar se decide por el
--    registro. Terminar y cambiar el rubro de un gasto del hogar no se le
--    muestra a Contabilidad ni a quien administra los gastos; los del local
--    sí, y el rubro en el área de finanzas. Tampoco las filas viejas sin
--    scope de un gasto o una compra del hogar.
-- 7) F-323 (D89, D90; migración 20261030040000): registrar una compra y
--    guardar una receta dejan su huella. La compra va al área de finanzas
--    con su scope (Contabilidad ve la del local y no la del hogar) y la
--    receta al área de Inventario, con el plato, sus filas y sus
--    ingredientes. Sin la migración, §7 falla (no quedaba ninguna fila).
-- 8) F-323 (migración 20261030045000): cambiar el precio, la visibilidad
--    (también al archivar), el objetivo, el combo o las variantes de un
--    plato deja una fila por campo con el antes y el después (las
--    variantes que no caben, con sus conteos); dar de alta un gasto deja
--    quién y su scope (Contabilidad no ve el hogar ni la carta, sí el
--    objetivo, que es del inventario); una sesión directa sin claims no
--    deja filas; y un rol guarda qué permisos se agregaron y quitaron (solo
--    los conteos si no caben). Sin la migración, §8 falla.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;
create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'bit-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una persona del personal con un rol: el del sistema (p_system_key) o uno
-- propio con esos permisos (p_keys).
create or replace function pg_temp.mk_member(p_system_key text, p_keys text[] default null)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'bit-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, cedula, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'CI bitácora', '99' || lpad((floor(random() * 100000000))::text, 8, '0'),
          'bit-' || v_id || '@ci.test', 'active', false);
  if p_system_key is not null then
    v_role := (select id from public.roles where system_key = p_system_key limit 1);
  else
    insert into public.roles (name) values ('CI bitácora ' || v_id) returning id into v_role;
    foreach k in array p_keys loop
      insert into public.role_permissions (role_id, permission_key) values (v_role, k);
    end loop;
  end if;
  insert into public.staff_roles (user_id, role_id) values (v_id, v_role);
  return v_id;
end $$;
-- Una fila de cada área, con la marca en target_id. Las del hogar llevan
-- scope en el detalle, como void_purchase y la foto de lo borrado.
create or replace function pg_temp.seed(p_actor uuid) returns void language plpgsql as $$
declare a text;
begin
  foreach a in array array['hr.employee_saved', 'payroll.calculated', 'payroll_runs.deleted',
    'staff.role_assigned', 'profile.role_changed', 'accounting.entry_saved', 'journal_entries.deleted',
    'assets.created', 'cash.session_closed', 'sri.invoice_authorized', 'electronic_invoices.deleted',
    'orders.voided', 'reservation.created', 'inventory_items.deleted', 'menu.model_saved',
    'marketing.label_confirmed', 'customers.record_opened', 'config.setting_changed',
    'integration.secret_set', 'branch.saved', 'zzz.desconocida'] loop
    insert into public.audit_log (actor, action, target_type, target_id, detail)
    values (null, a, 'ci', 'CI-BITACORA', '{}'::jsonb);
  end loop;
  insert into public.audit_log (actor, action, target_type, target_id, detail) values
    (null, 'expenses.voided', 'ci', 'CI-BITACORA', '{"scope": "restaurante"}'),
    (null, 'purchases.voided', 'ci', 'CI-BITACORA', '{"scope": "hogar"}'),
    (null, 'purchases.deleted', 'ci', 'CI-BITACORA', '{"row": {"scope": "hogar"}}'),
    -- Lo que hizo la persona del rol propio (bloque 4).
    (p_actor, 'config.setting_changed', 'ci', 'CI-BITACORA-PROPIA', '{}');
end $$;
-- Las acciones marcadas que esa persona lee, en orden.
create or replace function pg_temp.seen() returns text language sql as $$
  select coalesce(string_agg(r->>'action', ' ' order by r->>'action' collate "C"), '')
    from jsonb_array_elements(public.audit_log_list('{}'::jsonb)->'rows') r
   where r->>'target_id' like 'CI-BITACORA%';
$$;

-- ---------------------------------------------------------------------
-- 1) a 5)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_hr    uuid := pg_temp.mk_member('hr');
  v_acc   uuid := pg_temp.mk_member('accounting');
  v_own   uuid := pg_temp.mk_member(null, array['audit.view']);
  v_emp   uuid := pg_temp.mk_member('employee');
  v       text;
begin
  perform pg_temp.seed(v_own);

  perform pg_temp.as_user(v_admin);
  v := pg_temp.seen();
  if v <> 'accounting.entry_saved assets.created branch.saved cash.session_closed config.setting_changed config.setting_changed customers.record_opened electronic_invoices.deleted expenses.voided hr.employee_saved integration.secret_set inventory_items.deleted journal_entries.deleted marketing.label_confirmed menu.model_saved orders.voided payroll.calculated payroll_runs.deleted profile.role_changed purchases.deleted purchases.voided reservation.created sri.invoice_authorized staff.role_assigned zzz.desconocida' then
    raise exception 'FALLA 1: el dueño debía ver toda la bitácora: %', v;
  end if;
  raise notice 'OK 1: el dueño ve toda la bitácora';

  perform pg_temp.as_user(v_hr);
  v := pg_temp.seen();
  if v <> 'hr.employee_saved payroll.calculated payroll_runs.deleted profile.role_changed staff.role_assigned' then
    raise exception 'FALLA 2: RRHH debía ver solo las fichas, la nómina y las cuentas del personal: %', v;
  end if;
  raise notice 'OK 2: RRHH ve las fichas, la nómina y las cuentas del personal';

  perform pg_temp.as_user(v_acc);
  v := pg_temp.seen();
  if v <> 'accounting.entry_saved assets.created cash.session_closed electronic_invoices.deleted expenses.voided inventory_items.deleted journal_entries.deleted orders.voided payroll.calculated payroll_runs.deleted reservation.created sri.invoice_authorized' then
    raise exception 'FALLA 3: Contabilidad debía ver su área (sin el hogar, las fichas ni las cuentas): %', v;
  end if;
  raise notice 'OK 3: Contabilidad ve la contabilidad, los activos, el local, la caja, la facturación, los pedidos, el inventario y la nómina';

  perform pg_temp.as_user(v_own);
  v := pg_temp.seen();
  if v <> 'config.setting_changed' then
    raise exception 'FALLA 4: con solo audit.view debía ver solo lo que hizo: %', v;
  end if;
  raise notice 'OK 4: un rol propio con solo audit.view ve lo que hizo esa persona';

  perform pg_temp.as_user(v_emp);
  if public.audit_log_list('{}'::jsonb)->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA 5: sin audit.view la bitácora debía responder forbidden';
  end if;
  raise notice 'OK 5: sin audit.view, forbidden';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) D60 (F-315): el hogar se decide por el registro, con las funciones
--    reales. El dueño termina un gasto del hogar y otro del local y les
--    cambia el rubro: las cuatro filas guardan el scope y la del rubro va
--    en plural (área de finanzas). Contabilidad (audit.view + finance.view)
--    y un rol propio con audit.view + expenses.manage ven solo las del
--    local. Las filas viejas, sembradas como las dejaban end_expense v2 y
--    set_expense_category v1 (sin scope; el rubro en singular) y una
--    anulación de una compra del hogar sin scope, tampoco se ven si son del
--    hogar; la vieja en singular del local sí (área de finanzas).
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_acc   uuid := pg_temp.mk_member('accounting');
  v_gas   uuid := pg_temp.mk_member(null, array['audit.view', 'expenses.manage']);
  v_home  uuid;
  v_local uuid;
  v_buy   uuid;
  v_r     jsonb;
  v       text;
begin
  insert into public.expenses (scope, name, amount, frequency, start_date, category)
  values ('hogar', 'CI bitácora hogar', 50, 'mensual', date '2026-01-01', 'otros') returning id into v_home;
  insert into public.expenses (scope, name, amount, frequency, start_date, category)
  values ('restaurante', 'CI bitácora local', 60, 'mensual', date '2026-01-01', 'otros') returning id into v_local;
  insert into public.purchases (item_name, quantity, unit, unit_price, scope)
  values ('CI bitácora compra del hogar', 1, 'kg', 4, 'hogar') returning id into v_buy;

  perform pg_temp.as_user(v_admin);
  foreach v_r in array array[
    public.end_expense(v_home, date '2026-10-31'),
    public.set_expense_category(jsonb_build_object('expense_id', v_home, 'category', 'servicios')),
    public.end_expense(v_local, date '2026-10-31'),
    public.set_expense_category(jsonb_build_object('expense_id', v_local, 'category', 'servicios'))
  ] loop
    if v_r->>'ok' is distinct from 'true' then
      raise exception 'FALLA 6: el dueño debía terminar y cambiar el rubro de los dos gastos: %', v_r;
    end if;
  end loop;
  if (select count(*) from public.audit_log
       where target_type = 'expenses' and action in ('expenses.ended', 'expenses.category_changed')
         and ((target_id = v_home::text and detail->>'scope' = 'hogar')
              or (target_id = v_local::text and detail->>'scope' = 'restaurante'))) <> 4
     or public.audit_action_area('expenses.category_changed') <> 'finance'
     or public.audit_action_area('expense.category_changed') <> 'finance' then
    raise exception 'FALLA 6: end_expense y set_expense_category debían guardar el scope, y el rubro ir en plural al área de finanzas';
  end if;

  -- Las filas de antes de D60 (la bitácora no se corrige: se agregan como eran).
  insert into public.audit_log (actor, action, target_type, target_id, detail) values
    (null, 'expenses.ended', 'expenses', v_home::text, '{"name": "CI bitácora hogar", "amount": 50}'),
    (null, 'expense.category_changed', 'expense', v_home::text, '{"from": "otros", "to": "servicios"}'),
    (null, 'expense.category_changed', 'expense', v_local::text, '{"from": "otros", "to": "servicios"}'),
    (null, 'purchases.voided', 'purchases', v_buy::text, '{"name": "CI bitácora compra del hogar"}');

  create temp table t_bit6 (id text, cual text) on commit drop;
  insert into t_bit6 values (v_home::text, 'hogar'), (v_local::text, 'local'), (v_buy::text, 'compra');

  v := (select coalesce(string_agg((r->>'action') || ':' || t.cual, ' ' order by (r->>'action') collate "C", t.cual collate "C"), '')
          from jsonb_array_elements(public.audit_log_list('{}'::jsonb)->'rows') r
          join t_bit6 t on t.id = r->>'target_id');
  if v <> 'expense.category_changed:hogar expense.category_changed:local expenses.category_changed:hogar expenses.category_changed:local expenses.ended:hogar expenses.ended:hogar expenses.ended:local purchases.voided:compra' then
    raise exception 'FALLA 6: el dueño debía ver todas las filas de los gastos y de la compra: %', v;
  end if;

  perform pg_temp.as_user(v_acc);
  v := (select coalesce(string_agg((r->>'action') || ':' || t.cual, ' ' order by (r->>'action') collate "C", t.cual collate "C"), '')
          from jsonb_array_elements(public.audit_log_list('{}'::jsonb)->'rows') r
          join t_bit6 t on t.id = r->>'target_id');
  if v <> 'expense.category_changed:local expenses.category_changed:local expenses.ended:local' then
    raise exception 'FALLA 6: Contabilidad debía ver solo las del local (ni el hogar ni las viejas del hogar sin scope): %', v;
  end if;

  perform pg_temp.as_user(v_gas);
  v := (select coalesce(string_agg((r->>'action') || ':' || t.cual, ' ' order by (r->>'action') collate "C", t.cual collate "C"), '')
          from jsonb_array_elements(public.audit_log_list('{}'::jsonb)->'rows') r
          join t_bit6 t on t.id = r->>'target_id');
  if v <> 'expense.category_changed:local expenses.category_changed:local expenses.ended:local' then
    raise exception 'FALLA 6: quien administra los gastos debía ver solo las del local: %', v;
  end if;
  raise notice 'OK 6: el hogar se decide por el registro (también en las filas viejas) y el rubro va al área de finanzas';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) F-323: la compra y la receta dejan su huella
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_acc   uuid := pg_temp.mk_member('accounting');
  v_inv   uuid := pg_temp.mk_member(null, array['audit.view', 'inventory.view']);
  v_item  uuid;
  v_dish  uuid;
  v_local uuid;
  v_home  uuid;
  v_r     jsonb;
  v       text;
begin
  insert into public.inventory_items (name, unit, quantity) values ('CI bitácora harina', 'kg', 0)
  returning id into v_item;
  insert into public.menu_items (name, category, price, is_active)
  values ('CI bitácora plato', (select key from public.menu_categories order by sort_order limit 1), 5, true)
  returning id into v_dish;

  perform pg_temp.as_user(v_admin);
  v_local := (public.register_purchase(jsonb_build_object('item_name', 'CI bitácora harina', 'inventory_item_id', v_item,
               'quantity', 2, 'unit', 'kg', 'unit_price', 1.5, 'scope', 'restaurante'), true)->>'purchase_id')::uuid;
  v_home := (public.register_purchase(jsonb_build_object('item_name', 'CI bitácora pan de la casa', 'quantity', 1,
               'unit', 'unidad', 'unit_price', 2, 'scope', 'hogar'), false)->>'purchase_id')::uuid;
  v_r := public.set_recipe(v_dish, 0,
           jsonb_build_array(jsonb_build_object('inventory_item_id', v_item, 'quantity_needed', 0.2)));
  if v_local is null or v_home is null or v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 7: el dueño debía registrar las dos compras y guardar la receta: % %', v_local, v_r;
  end if;
  if (select count(*) from public.audit_log
       where action = 'purchases.registered' and target_type = 'purchases' and actor = v_admin
         and ((target_id = v_local::text and detail->>'scope' = 'restaurante' and detail->>'name' = 'CI bitácora harina'
               and (detail->>'total')::numeric = 3 and detail->>'unit' = 'kg' and (detail->>'stock_applied')::boolean)
              or (target_id = v_home::text and detail->>'scope' = 'hogar'
                  and not (detail->>'stock_applied')::boolean))) <> 2
     or not exists (select 1 from public.audit_log
                     where action = 'inventory_items.recipe_saved' and target_type = 'menu_items'
                       and target_id = v_dish::text and actor = v_admin
                       and detail->>'name' = 'CI bitácora plato' and (detail->>'rows')::int = 1
                       and detail->'ingredients' = '["CI bitácora harina"]'::jsonb)
     or public.audit_action_area('purchases.registered') <> 'finance'
     or public.audit_action_area('inventory_items.recipe_saved') <> 'inventory' then
    raise exception 'FALLA 7: la compra y la receta debían dejar su fila, con su scope y su área';
  end if;

  create temp table t_bit7 (id text, cual text) on commit drop;
  insert into t_bit7 values (v_local::text, 'local'), (v_home::text, 'hogar'), (v_dish::text, 'plato');
  perform pg_temp.as_user(v_acc);
  v := (select coalesce(string_agg((r->>'action') || ':' || t.cual, ' ' order by (r->>'action') collate "C", t.cual collate "C"), '')
          from jsonb_array_elements(public.audit_log_list('{}'::jsonb)->'rows') r
          join t_bit7 t on t.id = r->>'target_id');
  if v <> 'inventory_items.recipe_saved:plato purchases.registered:local' then
    raise exception 'FALLA 7: Contabilidad debía ver la compra del local y la receta, no la compra del hogar: %', v;
  end if;
  perform pg_temp.as_user(v_inv);
  v := (select coalesce(string_agg((r->>'action') || ':' || t.cual, ' ' order by (r->>'action') collate "C", t.cual collate "C"), '')
          from jsonb_array_elements(public.audit_log_list('{}'::jsonb)->'rows') r
          join t_bit7 t on t.id = r->>'target_id');
  if v <> 'inventory_items.recipe_saved:plato' then
    raise exception 'FALLA 7: quien ve el inventario debía ver la receta y no las compras: %', v;
  end if;
  raise notice 'OK 7: la compra (con su scope) y la receta dejan su huella, cada una en su área';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 8) F-323: el plato, el alta de un gasto y los permisos de un rol
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_acc   uuid := pg_temp.mk_member('accounting');
  v_cat   text := (select key from public.menu_categories order by sort_order limit 1);
  -- Solo las filas que deja este bloque.
  v_mark  bigint := (select coalesce(max(id), 0) from public.audit_log);
  v_dish  uuid;
  v_arch  uuid;
  v_var   uuid;
  v_home  uuid;
  v_local uuid;
  v_role  uuid;
  v_r     jsonb;
  v_d     jsonb;
  v_n     bigint;
  v       text;
begin
  insert into public.menu_items (name, category, price, is_active)
  values ('CI bitácora 8 plato', v_cat, 5, true) returning id into v_dish;
  insert into public.menu_items (name, category, price, is_active)
  values ('CI bitácora 8 archivado', v_cat, 4, true) returning id into v_arch;
  insert into public.menu_items (name, category, variants, is_active)
  values ('CI bitácora 8 variantes', v_cat,
          '[{"key": "normal", "label": "Normal", "price": 6}, {"key": "triple", "label": "Triple", "price": 9}]', true)
  returning id into v_var;

  -- 8a) Cada campo que cambia deja su fila, con el antes y el después como texto.
  perform pg_temp.as_user(v_admin);
  update public.menu_items set price = 6.5 where id = v_dish;
  update public.menu_items set price = 6.5 where id = v_dish;
  update public.menu_items set is_active = false where id = v_dish;
  update public.menu_items set target_batch = 12 where id = v_dish;
  update public.menu_items set combo_extra_price = 2.5 where id = v_dish;
  update public.menu_items set archived_at = now() where id = v_arch;
  update public.menu_items
     set variants = '[{"key": "normal", "label": "Normal", "price": 6}, {"key": "doble", "label": "Doble", "price": 9.5}]'
   where id = v_var;
  v := (select string_agg(action || ':' || coalesce(detail->>'from', '-') || '>' || coalesce(detail->>'to', '-'), ' ' order by id)
          from public.audit_log
         where id > v_mark and target_id = v_dish::text and target_type = 'menu_items'
           and actor = v_admin and detail->>'name' = 'CI bitácora 8 plato');
  if v is distinct from 'menu_items.price_changed:5.00>6.50 menu_items.visibility_changed:visible>hidden inventory_items.target_changed:0>12 menu_items.combo_price_changed:0.00>2.50'
     or (select count(*) from public.audit_log where id > v_mark and target_id = v_dish::text) <> 4 then
    raise exception 'FALLA 8a: precio, visibilidad, objetivo y combo debían dejar una fila cada uno (y el precio igual, ninguna): %', v;
  end if;
  if (select string_agg(action || ':' || (detail->>'from') || '>' || (detail->>'to'), ' ')
        from public.audit_log where id > v_mark and target_id = v_arch::text)
       is distinct from 'menu_items.visibility_changed:visible>hidden'
     or (select string_agg((detail->>'from') || '>' || (detail->>'to'), ' ')
           from public.audit_log where id > v_mark and target_id = v_var::text
            and action = 'menu_items.variants_changed')
       is distinct from 'Normal 6.00 · Triple 9.00>Normal 6.00 · Doble 9.50'
     or public.audit_action_area('menu_items.price_changed') <> 'menu'
     or public.audit_action_area('inventory_items.target_changed') <> 'inventory' then
    raise exception 'FALLA 8a: archivar debía dejar que se ocultó y las variantes su antes y después';
  end if;

  -- 8b) Muchas variantes con letras de varios bytes: un lado largo cabe (sus
  -- 600 caracteres); dos lados largos no caben en los 2000 bytes, y el
  -- cambio pasa igual con solo cuántas había y cuántas quedan.
  update public.menu_items
     set variants = (select jsonb_agg(jsonb_build_object('key', 'v' || g, 'label', repeat('中', 28) || lpad(g::text, 2, '0'),
                                                         'price', 10 + g) order by g)
                       from generate_series(1, 70) g)
   where id = v_var;
  select detail into v_d from public.audit_log
   where id > v_mark and target_id = v_var::text and action = 'menu_items.variants_changed'
   order by id desc limit 1;
  if v_d->>'from' is distinct from 'Normal 6.00 · Doble 9.50' or char_length(v_d->>'to') <> 600 then
    raise exception 'FALLA 8b: un lado largo debía caber, cortado a 600 caracteres: %', v_d;
  end if;
  update public.menu_items
     set variants = (select jsonb_agg(jsonb_build_object('key', 'v' || g, 'label', repeat('中', 28) || lpad(g::text, 2, '0'),
                                                         'price', 20 + g) order by g)
                       from generate_series(1, 70) g)
   where id = v_var;
  select detail into v_d from public.audit_log
   where id > v_mark and target_id = v_var::text and action = 'menu_items.variants_changed'
   order by id desc limit 1;
  if (v_d->>'from_count')::int is distinct from 70 or (v_d->>'to_count')::int is distinct from 70 or v_d ? 'to'
     or (select (variants->0->>'price')::numeric from public.menu_items where id = v_var) <> 21 then
    raise exception 'FALLA 8b: con variantes que no caben, la fila debía llevar solo los conteos: %', v_d;
  end if;

  -- 8c) El alta de un gasto, con quién y su scope: Contabilidad ve la del
  -- local y no la del hogar (D60), y el objetivo del plato (Inventario),
  -- pero no los cambios de la carta.
  insert into public.expenses (scope, name, amount, frequency, start_date, bill_day, category)
  values ('hogar', 'CI bitácora 8 hogar', 40, 'mensual', date '2026-01-01', 5, 'servicios') returning id into v_home;
  insert into public.expenses (scope, name, amount, frequency, start_date, category)
  values ('restaurante', 'CI bitácora 8 local', 70, 'anual', date '2026-02-01', 'arriendo') returning id into v_local;
  if (select count(*) from public.audit_log
       where id > v_mark and action = 'expenses.created' and target_type = 'expenses' and actor = v_admin
         and ((target_id = v_home::text and detail->>'scope' = 'hogar' and (detail->>'amount')::numeric = 40
               and detail->>'frequency' = 'mensual' and (detail->>'bill_day')::int = 5 and detail->>'category' = 'servicios')
              or (target_id = v_local::text and detail->>'scope' = 'restaurante' and detail->>'name' = 'CI bitácora 8 local'
                  and detail->>'start_date' = '2026-02-01' and detail->>'frequency' = 'anual'))) <> 2
     or public.audit_action_area('expenses.created') <> 'finance' then
    raise exception 'FALLA 8c: cada gasto dado de alta debía dejar su fila, con quién y su scope';
  end if;
  create temp table t_bit8 (id text, cual text) on commit drop;
  insert into t_bit8 values (v_home::text, 'hogar'), (v_local::text, 'local'), (v_dish::text, 'plato'),
                            (v_arch::text, 'archivado'), (v_var::text, 'variantes');
  perform pg_temp.as_user(v_acc);
  v := (select coalesce(string_agg((r->>'action') || ':' || t.cual, ' ' order by (r->>'action') collate "C", t.cual collate "C"), '')
          from jsonb_array_elements(public.audit_log_list('{}'::jsonb)->'rows') r
          join t_bit8 t on t.id = r->>'target_id');
  if v <> 'expenses.created:local inventory_items.target_changed:plato' then
    raise exception 'FALLA 8c: Contabilidad debía ver el gasto del local y el objetivo, ni el hogar ni la carta: %', v;
  end if;

  -- 8d) Una sesión directa sin claims (migraciones, semilla) no deja fila.
  perform set_config('request.jwt.claims', '', true);
  v_n := (select count(*) from public.audit_log where id > v_mark);
  update public.menu_items set price = 7, is_active = true where id = v_dish;
  insert into public.expenses (scope, name, amount, frequency, start_date, category)
  values ('restaurante', 'CI bitácora 8 directo', 10, 'unico', date '2026-03-01', 'otros');
  if (select count(*) from public.audit_log where id > v_mark) <> v_n then
    raise exception 'FALLA 8d: una sesión directa sin claims no debía dejar filas';
  end if;

  -- 8e) Un rol guarda qué permisos se agregaron y cuáles se quitaron.
  perform pg_temp.as_user(v_admin);
  v_r := public.save_role(jsonb_build_object('name', 'CI bitácora 8 rol',
           'permissions', jsonb_build_array('orders.view', 'menu.manage')));
  v_role := (v_r->>'id')::uuid;
  v_r := public.save_role(jsonb_build_object('id', v_role, 'name', 'CI bitácora 8 rol',
           'permissions', jsonb_build_array('orders.view', 'inventory.view')));
  if v_role is null or v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 8e: el dueño debía crear y cambiar el rol: %', v_r;
  end if;
  v := (select string_agg((detail->>'name') || ' ' || (detail->>'permissions') || ' +' || (detail->'added')::text
                          || ' -' || (detail->'removed')::text, ' | ' order by id)
          from public.audit_log
         where id > v_mark and action = 'staff.role_saved' and target_id = v_role::text and actor = v_admin);
  if v is distinct from 'CI bitácora 8 rol 2 +["menu.manage", "orders.view"] -[] | CI bitácora 8 rol 2 +["inventory.view"] -["menu.manage"]' then
    raise exception 'FALLA 8e: el rol debía guardar lo que se agregó y lo que se quitó: %', v;
  end if;
  -- Con más permisos de los que caben en el detalle, solo los conteos (y el
  -- rol se guarda igual).
  insert into public.permissions (key, area)
  select 'ci_bitacora_' || translate(lpad(g::text, 3, '0'), '0123456789', 'abcdefghij') || '.permiso_de_prueba_largo', 'ci_bitacora'
    from generate_series(1, 60) g;
  v_r := public.save_role(jsonb_build_object('name', 'CI bitácora 8 rol grande',
           'permissions', (select jsonb_agg(key) from public.permissions where key like 'ci\_bitacora\_%')));
  select detail into v_d from public.audit_log
   where id > v_mark and action = 'staff.role_saved' and target_id = v_r->>'id';
  if v_r->>'ok' is distinct from 'true' or (v_d->>'permissions')::int <> 60 or (v_d->>'added_count')::int <> 60
     or (v_d->>'removed_count')::int <> 0 or v_d ? 'added' then
    raise exception 'FALLA 8e: un rol grande debía guardarse con solo los conteos en la bitácora: % %', v_r, v_d;
  end if;
  raise notice 'OK 8: el plato, el alta de un gasto y los permisos de un rol dejan su huella, cada una en su área';
end $$;
rollback;
