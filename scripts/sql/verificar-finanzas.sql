-- =====================================================================
-- Finanzas avanzadas · pruebas como postgres (CI, docs/17 y docs/05).
-- Cada bloque va en una transacción que se deshace. Junio de 2025, sin
-- datos de la base: un plato de 10,00 con receta de 1 kg de un insumo que
-- cuesta 2,50 en promedio (10 a 2,00 y 10 a 3,00), dos pedidos en el local
-- de 2 unidades y uno a domicilio de 1 unidad con 1,50 de envío, una merma
-- de 0,5 kg, el arriendo de 300 al mes, el gas de 25 sin inventariar, un
-- motorizado de 2,00, y el hogar (200 de casa y una compra de 15).
--
-- 1) El estado de resultados cuadra línea por línea (el IVA con la misma
--    regla que la factura). 2) El margen por plato. 3) El flujo de caja.
-- 4) Presupuesto vs real y el punto de equilibrio (con las pérdidas, F-213).
-- 5) La proyección. 6) El hogar, solo del dueño (F-149). 7) Quién lee qué.
-- 8) F-209: con IVA general, los platos necesarios van al precio sin IVA.
-- 9) F-210: la proyección no suma el 10 % de servicio.
-- 10) F-211: una reserva cuenta el día de la reserva en todas las pantallas.
-- 11) F-212: la nómina, la depreciación y lo retenido en Resultados.
-- 12) F-214: el rubro de los gastos.
-- 13) F-260 (D50): la cabecera de Órdenes (orders_kpis) con la definición
--     de Finanzas: «Ventas de hoy» = daily_points y «Cobrado hoy» menos el
--     10 % = finance_cashflow; los conteos, de lo que la lista deja ver.
-- 14) D71 (F-310): lo cobrado de daily_points cuenta lo que ya pagó el
--     anticipo de una cuenta sin cobrar: «Pendiente» sube lo mismo que el
--     por cobrar del flujo.
-- 15) D72 (F-304): daily_points trae el IVA con la regla de la factura.
-- 16) D72 (F-305): daily_points trae la nómina aprobada o cerrada del mes,
--     prorrateada por día, solo para quien ve Finanzas.
-- 17) D73 (F-258): devolver un pedido no borra su entrada: lo devuelto sale
--     el día que sale, sin el 10 %; «Cobrado hoy» − el 10 % sigue siendo el
--     flujo.
-- 18) D73 (F-283): la nómina cerrada en el flujo y «Salidas y utilidades»
--     en Resultados.
-- 19) D111 (lote 4, p3; migración 20261103124000): la proyección también
--     sin IVA, la de la meta del Resumen.
-- 20) Lote 4 (p3; misma migración): Resultados avisa la depreciación de un
--     mes terminado que Activos no cerró.
-- 21) D119 (lote 6, r2; migración 20261104140000): cada cifra cuadra con la
--     base. a) El IVA del envío con turismo es el de la factura. b) El costo
--     de una venta devuelta después sale del mes de la venta, no del de la
--     devolución. c) Los gastos del mes en el flujo son los de Resultados.
--     d) El saldo proyectado no resta dos veces los gastos. e) Platos sin
--     IVA (migración 20261104145000). f) Un pedido anulado con merma
--     después de un cambio del promedio deja en el mes de la venta el costo
--     de lo que sigue vendido, y la diferencia en el de la anulación.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;
create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'fin-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.mk_member(p_system_key text)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'fin-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, cedula, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'CI finanzas', '99' || lpad((floor(random() * 100000000))::text, 8, '0'),
          'fin-' || v_id || '@ci.test', 'active', false);
  insert into public.staff_roles (user_id, role_id)
  values (v_id, (select id from public.roles where system_key = p_system_key limit 1));
  return v_id;
end $$;
-- Como mk_member, con el rol solo en una sucursal (§13).
create or replace function pg_temp.mk_member_at(p_system_key text, p_branch uuid)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'fin-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, cedula, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'CI finanzas', '99' || lpad((floor(random() * 100000000))::text, 8, '0'),
          'fin-' || v_id || '@ci.test', 'active', false);
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, (select id from public.roles where system_key = p_system_key limit 1), p_branch);
  return v_id;
end $$;
-- Una persona con un rol propio con estos permisos en todas las sucursales
-- (has_tenant_permission), como en verificar-permisos-carta-gastos.sql (§16).
create or replace function pg_temp.mk_staff_keys(p_keys text[])
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'fin-keys-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'CI finanzas permisos', 'fin-keys-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('CI finanzas ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  select v_id, v_role, b.id from public.branches b where b.tenant_id = public.current_tenant_id();
  return v_id;
end $$;
-- La sesión con la contraseña recién puesta que piden las devoluciones
-- (recent_password_auth), como en verificar-quitar.sql (§17).
create or replace function pg_temp.as_fresh(p_uid uuid) returns void language plpgsql as $$
declare v_session uuid := gen_random_uuid();
begin
  insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_session, p_uid, now(), now(), 'aal1');
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1', 'session_id', v_session,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())))))::text,
    true);
end $$;
-- El escenario de junio de 2025: devuelve {dish, item, orders:[…]}.
create or replace function pg_temp.seed_june()
returns jsonb language plpgsql as $$
declare
  v_item uuid;
  v_dish uuid;
  v_r    jsonb;
  v_o1   uuid; v_o2 uuid; v_o3 uuid;
  v_at   timestamptz;
begin
  insert into public.inventory_items (name, unit, quantity, category) values ('CI-H35 cordero', 'kg', 0, 'ci')
  returning id into v_item;
  -- D89 (F-317): las compras de junio de 2025 quedan fuera de la ventana de
  -- la fecha; este escenario las siembra a propósito, como una sesión de
  -- mantenimiento (la bandera solo vale fuera de la API).
  perform set_config('ojo.purchase_backfill', 'on', true);
  v_r := public.register_purchase(jsonb_build_object('item_name', 'CI-H35 cordero', 'inventory_item_id', v_item,
           'quantity', 10, 'unit_price', 2.00, 'unit', 'kg', 'purchased_at', '2025-06-02T12:00:00-05:00'), true);
  v_r := public.register_purchase(jsonb_build_object('item_name', 'CI-H35 cordero', 'inventory_item_id', v_item,
           'quantity', 10, 'unit_price', 3.00, 'unit', 'kg', 'purchased_at', '2025-06-03T12:00:00-05:00'), true);
  -- El gas: compra del restaurante que no entra al inventario.
  v_r := public.register_purchase(jsonb_build_object('item_name', 'CI-H35 gas', 'quantity', 1, 'unit_price', 25.00,
           'purchased_at', '2025-06-05T12:00:00-05:00'), false);
  -- Una compra del hogar.
  v_r := public.register_purchase(jsonb_build_object('item_name', 'CI-H35 casa', 'quantity', 1, 'unit_price', 15.00,
           'scope', 'hogar', 'purchased_at', '2025-06-06T12:00:00-05:00'), false);
  perform set_config('ojo.purchase_backfill', '', true);
  insert into public.menu_items (name, category, price, is_active, sort_order)
  values ('CI-H35 plato', (select key from public.menu_categories order by key limit 1), 10.00, true, 999)
  returning id into v_dish;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_item, 1);
  insert into public.expenses (scope, name, amount, frequency, start_date) values
    ('restaurante', 'CI-H35 arriendo', 300, 'mensual', date '2025-01-01'),
    ('hogar', 'CI-H35 casa', 200, 'mensual', date '2025-01-01');
  -- Dos pedidos en el local de 2 unidades (efectivo) y uno a domicilio (transferencia, envío 1,50).
  v_at := '2025-06-10T12:00:00-05:00';
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             delivery_fee, paid_at, created_at, stock_consumed)
  values ('CI H35', 'restaurante', 'entregado', 'pagada', 'efectivo', 20, 20, 0, v_at, v_at, jsonb_build_object(v_item::text, 2))
  returning id into v_o1;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal) values (v_o1, v_dish, 'CI-H35 plato', 2, 10, 20);
  v_r := public.inventory_apply(v_item, 'venta', -2, null, v_o1, null, null, v_at);
  v_at := '2025-06-11T12:00:00-05:00';
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             delivery_fee, paid_at, created_at, stock_consumed)
  values ('CI H35', 'restaurante', 'entregado', 'pagada', 'efectivo', 20, 20, 0, v_at, v_at, jsonb_build_object(v_item::text, 2))
  returning id into v_o2;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal) values (v_o2, v_dish, 'CI-H35 plato', 2, 10, 20);
  v_r := public.inventory_apply(v_item, 'venta', -2, null, v_o2, null, null, v_at);
  v_at := '2025-06-12T12:00:00-05:00';
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             delivery_fee, address, paid_at, created_at, stock_consumed)
  values ('CI H35', 'domicilio', 'entregado', 'pagada', 'transferencia', 10, 11.50, 1.50, 'CI', v_at, v_at, jsonb_build_object(v_item::text, 1))
  returning id into v_o3;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal) values (v_o3, v_dish, 'CI-H35 plato', 1, 10, 10);
  v_r := public.inventory_apply(v_item, 'venta', -1, null, v_o3, null, null, v_at);
  insert into public.order_delivery (order_id, driver_cost, dispatched_at, driver_paid_at)
  values (v_o3, 2.00, v_at, '2025-06-12T18:00:00-05:00');
  -- La merma.
  v_r := public.inventory_apply(v_item, 'merma', -0.5, null, null, null, 'se dañó', '2025-06-15T12:00:00-05:00');
  return jsonb_build_object('item', v_item, 'dish', v_dish, 'o3', v_o3);
end $$;
-- El IVA esperado de una línea, con la regla de la factura.
create or replace function pg_temp.vat_of(p_subtotal numeric, p_qty numeric, p_day date)
returns numeric language plpgsql as $$
declare v_rate numeric; v_regime text;
begin
  select le.regime into v_regime from public.branches b join public.legal_entities le on le.id = b.legal_entity_id
   where b.id = public.default_branch_id();
  -- El régimen puede faltar (entidad sin RUC cargado): la regla es la misma que en la factura.
  select rate into v_rate from public.sri_tax_rate('general', p_day, v_regime, false);
  return round(round(p_qty * round(p_subtotal / p_qty / (1 + v_rate / 100), 6), 2) * v_rate / 100, 2);
end $$;

-- ---------------------------------------------------------------------
-- 1) El estado de resultados de junio de 2025
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_s     jsonb;
  v_r     jsonb;
  m       jsonb;
  v_vat   numeric;
begin
  perform pg_temp.as_user(v_admin);
  v_s := pg_temp.seed_june();
  v_r := public.finance_pnl(date '2025-06-01', date '2025-06-30');
  if v_r->>'ok' is distinct from 'true' or jsonb_array_length(v_r->'months') <> 1 then
    raise exception 'finance_pnl: %', v_r;
  end if;
  m := v_r->'months'->0;
  v_vat := pg_temp.vat_of(20, 2, date '2025-06-10') + pg_temp.vat_of(20, 2, date '2025-06-11')
         + pg_temp.vat_of(10, 1, date '2025-06-12') + pg_temp.vat_of(1.50, 1, date '2025-06-12');
  if (m->>'orders')::int <> 3 or (m->>'gross_sales')::numeric <> 51.50
     or (m->'by_channel'->>'restaurante')::numeric <> 40 or (m->'by_channel'->>'domicilio')::numeric <> 10
     or (m->>'delivery_income')::numeric <> 1.50 then
    raise exception 'ventas: %', m;
  end if;
  if (m->>'vat')::numeric <> v_vat or (m->>'net_sales')::numeric <> 51.50 - v_vat then
    raise exception 'IVA esperado % y vino %', v_vat, m->>'vat';
  end if;
  -- 5 unidades a 2,50 = 12,50 de costo; la merma 0,5 × 2,50 = 1,25.
  if (m->>'cogs')::numeric <> 12.50 or (m->>'waste')::numeric <> 1.25 or (m->>'adjustments')::numeric <> 0
     or (m->>'gross_margin')::numeric <> round(51.50 - v_vat - 12.50, 2) then
    raise exception 'costo de ventas: %', m;
  end if;
  if (m->>'expenses_total')::numeric <> 300 or (m->>'purchases_expensed')::numeric <> 25
     or (m->>'delivery_cost')::numeric <> 2
     or not exists (select 1 from jsonb_array_elements(m->'expenses') e where e->>'name' = 'CI-H35 arriendo' and (e->>'amount')::numeric = 300) then
    raise exception 'gastos: %', m;
  end if;
  if (m->>'operating_total')::numeric <> 328.25
     or (m->>'operating_result')::numeric <> round(51.50 - v_vat - 12.50 - 328.25, 2) then
    raise exception 'resultado: %', m;
  end if;
  -- El hogar no aparece en el restaurante.
  if exists (select 1 from jsonb_array_elements(m->'expenses') e where e->>'name' = 'CI-H35 casa') then
    raise exception 'el hogar no debe restar del restaurante';
  end if;
  if public.finance_pnl(date '2025-06-01', date '2026-07-01')->>'error' is distinct from 'invalid_input' then
    raise exception 'más de 13 meses debió rechazarse';
  end if;
  raise notice '✓ 1) el estado de resultados de junio cuadra (IVA %, resultado %)', v_vat, m->>'operating_result';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Margen por plato
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_s      jsonb;
  v_r      jsonb;
  d        jsonb;
  v_regime text;
  v_rate   numeric;
  v_px     numeric;
  v_rev    numeric;
begin
  perform pg_temp.as_user(v_admin);
  v_s := pg_temp.seed_june();
  v_r := public.finance_dish_margin(date '2025-06-01', date '2025-06-30');
  -- D119 (docs/09): el margen y la contribución van sin IVA (D72). Sin IVA
  -- (régimen RIMPE) es el caso de docs/38 §3: 10,00 − 2,50 = 7,50 (75 %) y
  -- 50,00 − 12,50 = 37,50; con IVA general, 8,70 − 2,50 = 6,20 y 43,47 −
  -- 12,50 = 30,97 (§21e). Antes se esperaba 7,50 y 37,50 con cualquier IVA.
  select le.regime into v_regime from public.branches b join public.legal_entities le on le.id = b.legal_entity_id
   where b.id = public.default_branch_id();
  v_rate := coalesce((select rate from public.sri_tax_rate('general', (now() at time zone 'America/Guayaquil')::date,
                                                             v_regime, false)), 0);
  v_px := round(10 / (1 + v_rate / 100), 2);
  v_rev := 50 - pg_temp.vat_of(20, 2, date '2025-06-10') - pg_temp.vat_of(20, 2, date '2025-06-11')
         - pg_temp.vat_of(10, 1, date '2025-06-12');
  select x into d from jsonb_array_elements(v_r->'data') x where x->>'id' = v_s->>'dish';
  if v_r->>'ok' is distinct from 'true' or d is null then
    raise exception 'finance_dish_margin: %', v_r;
  end if;
  if (d->>'price')::numeric <> 10 or (d->>'recipe_cost')::numeric <> 2.5
     or (d->>'price_ex_vat')::numeric is distinct from v_px or (d->>'margin')::numeric is distinct from v_px - 2.5
     or (d->>'margin_pct')::numeric is distinct from round((v_px - 2.5) / v_px * 100, 1)
     or (d->>'units')::int <> 5 or (d->>'revenue')::numeric <> 50
     or (d->>'revenue_ex_vat')::numeric is distinct from v_rev
     or (d->>'cogs')::numeric <> 12.5 or (d->>'contribution')::numeric is distinct from v_rev - 12.5
     or (d->>'has_recipe')::boolean is not true or (d->>'cost_incomplete')::boolean is not false then
    raise exception 'el plato (sin IVA % y %): %', v_px, v_rev, d;
  end if;
  raise notice '✓ 2) margen por plato sin IVA: % − 2,50 = % , 5 unidades, contribución %', v_px, v_px - 2.5, v_rev - 12.5;
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Flujo de caja de junio
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_s     jsonb;
  v_r     jsonb;
  d10     jsonb;
  d12     jsonb;
begin
  perform pg_temp.as_user(v_admin);
  v_s := pg_temp.seed_june();
  v_r := public.finance_cashflow(date '2025-06-01', date '2025-06-30');
  if v_r->>'ok' is distinct from 'true' or jsonb_array_length(v_r->'data') <> 30 then
    raise exception 'finance_cashflow: %', left(v_r::text, 300);
  end if;
  select x into d10 from jsonb_array_elements(v_r->'data') x where x->>'day' = '2025-06-10';
  select x into d12 from jsonb_array_elements(v_r->'data') x where x->>'day' = '2025-06-12';
  -- El 10: cobro de 20 en efectivo y el arriendo prorrateado (10,00); el 12: 11,50 por transferencia y el motorizado pagado.
  if (d10->>'inflow')::numeric <> 20 or (d10->'by_method'->>'efectivo')::numeric <> 20
     or (d10->>'expenses')::numeric <> 10 or (d10->>'net')::numeric <> 10 then
    raise exception 'el día 10: %', d10;
  end if;
  if (d12->>'inflow')::numeric <> 11.5 or (d12->'by_method'->>'transferencia')::numeric <> 11.5
     or (d12->>'drivers')::numeric <> 2 or (d12->>'net')::numeric <> -0.5 then
    raise exception 'el día 12: %', d12;
  end if;
  -- Totales: entradas 51,50; salidas 75 de compras + 300 de arriendo + 2 del motorizado.
  if (v_r->>'inflow')::numeric <> 51.50 or (v_r->>'outflow')::numeric <> 377 or (v_r->>'net')::numeric <> -325.50
     or (v_r->>'receivable')::numeric < 0 or (v_r->>'payable_30')::numeric < 0 or v_r->'projected_30' is null then
    raise exception 'totales: % % %', v_r->>'inflow', v_r->>'outflow', v_r->>'net';
  end if;
  raise notice '✓ 3) flujo de caja: entradas 51,50 · salidas 377,00 · por cobrar y por pagar';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Presupuesto vs real y punto de equilibrio
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_s     jsonb;
  v_r     jsonb;
  v_net   numeric;
  v_margin numeric;
  v_ratio numeric;
  l       jsonb;
begin
  perform pg_temp.as_user(v_admin);
  v_s := pg_temp.seed_june();
  v_r := public.save_budget(jsonb_build_object('month', '2025-06-15', 'kind', 'sales', 'amount', 1000));
  if v_r->>'ok' is distinct from 'true' then raise exception 'save_budget: %', v_r; end if;
  v_r := public.save_budget(jsonb_build_object('month', '2025-06-01', 'kind', 'sales', 'amount', 900));
  if (select count(*) from public.finance_budgets where month = date '2025-06-01' and kind = 'sales') <> 1
     or (select amount from public.finance_budgets where month = date '2025-06-01' and kind = 'sales') <> 900 then
    raise exception 'el presupuesto del mes y rubro es uno solo y se reemplaza';
  end if;
  if public.save_budget(jsonb_build_object('month', '2025-06-01', 'kind', 'otro', 'amount', 1))->>'error' is distinct from 'invalid_input'
     or public.save_budget(jsonb_build_object('month', '2025-06-01', 'kind', 'cogs', 'amount', -1))->>'error' is distinct from 'invalid_input' then
    raise exception 'un rubro o un monto inválidos debieron rechazarse';
  end if;
  v_r := public.finance_budget_report(date '2025-06-20');
  if v_r->>'ok' is distinct from 'true' or v_r->>'month' <> '2025-06' then
    raise exception 'finance_budget_report: %', left(v_r::text, 300);
  end if;
  select x into l from jsonb_array_elements(v_r->'lines') x where x->>'kind' = 'sales';
  v_net := (v_r->'actual'->>'sales')::numeric;
  if (l->>'budget')::numeric <> 900 or (l->>'actual')::numeric <> v_net
     or (l->>'diff')::numeric <> round(v_net - 900, 2) then
    raise exception 'ventas presupuesto vs real: %', l;
  end if;
  -- Equilibrio: los costos del mes 328,25 (300 + 25 + 2 + la merma de 1,25,
  -- F-213) ÷ margen bruto %; en platos a 10,00 la unidad, sin su IVA (F-209).
  v_margin := (v_net - 12.5) / v_net;
  v_ratio := v_net / 51.50;
  if (v_r->'break_even'->>'fixed_costs')::numeric <> 328.25
     or (v_r->'break_even'->>'losses')::numeric <> 1.25
     or (v_r->'break_even'->>'sales_needed')::numeric <> round(328.25 / v_margin, 2)
     or (v_r->'break_even'->>'avg_unit_price')::numeric <> 10
     or (v_r->'break_even'->>'dishes_needed')::numeric <> ceil(328.25 / v_margin / (50 * v_ratio / 5))
     or (v_r->'break_even'->>'reached')::boolean is not false then
    raise exception 'punto de equilibrio: %', v_r->'break_even';
  end if;
  raise notice '✓ 4) presupuesto vs real y punto de equilibrio: % de venta, % platos',
    v_r->'break_even'->>'sales_needed', v_r->'break_even'->>'dishes_needed';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) La proyección: un mes pasado se proyecta a sí mismo; uno futuro
--    parte de 0 con el patrón de 8 semanas (7 días, 8 muestras cada uno)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_s     jsonb;
  v_r     jsonb;
begin
  perform pg_temp.as_user(v_admin);
  v_s := pg_temp.seed_june();
  v_r := public.finance_projection(date '2025-06-01');
  if v_r->>'ok' is distinct from 'true' or (v_r->>'days_left')::int <> 0 or (v_r->>'actual')::numeric < 51.50
     or (v_r->>'projected')::numeric <> (v_r->>'actual')::numeric then
    raise exception 'proyección de un mes cerrado: %', v_r;
  end if;
  v_r := public.finance_projection(date '2031-01-01');
  if (v_r->>'days_left')::int <> 31 or (v_r->>'actual')::numeric <> 0
     or (select count(*) from jsonb_object_keys(v_r->'by_weekday')) <> 7
     or (select bool_and((v.value->>'n')::int = 8) from jsonb_each(v_r->'by_weekday') v) is not true
     or (v_r->>'high')::numeric < (v_r->>'projected')::numeric or (v_r->>'low')::numeric > (v_r->>'projected')::numeric then
    raise exception 'proyección de un mes futuro: %', v_r;
  end if;
  raise notice '✓ 5) proyección: el mes cerrado se proyecta a sí mismo; el futuro, con 7 días × 8 semanas';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) El hogar y 7) quién lee qué
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_emp   uuid := pg_temp.mk_member('employee');
  v_acc   uuid := pg_temp.mk_member('accounting');
  v_s     jsonb;
  v_r     jsonb;
  m       jsonb;
begin
  perform pg_temp.as_user(v_admin);
  v_s := pg_temp.seed_june();
  v_r := public.finance_household(date '2025-06-01', date '2025-06-30');
  m := v_r->'months'->0;
  if v_r->>'ok' is distinct from 'true' or (m->>'household_expenses')::numeric <> 200
     or (m->>'household_purchases')::numeric <> 15 or (m->>'household_total')::numeric <> 215
     or (m->>'after_household')::numeric <> round((m->>'operating_result')::numeric - 215, 2) then
    raise exception 'hogar: %', m;
  end if;
  -- F-149: Contabilidad ve Finanzas (finance.view), pero el hogar es solo
  -- del dueño (DR34).
  perform pg_temp.as_user(v_acc);
  if public.finance_pnl(date '2025-06-01', date '2025-06-30')->>'ok' is distinct from 'true' then
    raise exception 'contabilidad no lee el estado de resultados';
  end if;
  v_r := public.finance_household(date '2025-06-01', date '2025-06-30');
  if v_r->>'error' is distinct from 'forbidden' or v_r ? 'months' then
    raise exception 'contabilidad leyó el hogar del dueño: %', v_r;
  end if;
  perform pg_temp.as_user(v_emp);
  if public.finance_pnl(date '2025-06-01', date '2025-06-30')->>'error' is distinct from 'forbidden'
     or public.finance_dish_margin(date '2025-06-01', date '2025-06-30')->>'error' is distinct from 'forbidden'
     or public.finance_cashflow(date '2025-06-01', date '2025-06-30')->>'error' is distinct from 'forbidden'
     or public.finance_budget_report(date '2025-06-01')->>'error' is distinct from 'forbidden'
     or public.finance_projection(null)->>'error' is distinct from 'forbidden'
     or public.finance_household(date '2025-06-01', date '2025-06-30')->>'error' is distinct from 'forbidden'
     or public.save_budget(jsonb_build_object('month', '2025-06-01', 'kind', 'sales', 'amount', 1))->>'error' is distinct from 'forbidden' then
    raise exception 'un empleado sin finance.view no debería leer ni guardar';
  end if;
  raise notice '✓ 6) el hogar (215) frente al resultado, solo para el dueño; 7) un empleado no lee ni guarda';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 8) F-209: con IVA general, los platos necesarios al precio sin IVA
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_s     jsonb;
  b       jsonb;
begin
  perform pg_temp.as_user(v_admin);
  update public.legal_entities set regime = 'general'
   where id = (select legal_entity_id from public.branches where id = public.default_branch_id());
  v_s := pg_temp.seed_june();
  b := public.finance_budget_report(date '2025-06-01')->'break_even';
  -- Ventas netas 44,77 (51,50 − 6,73 de IVA); margen 72,08 %; costos 328,25;
  -- venta necesaria 455,40; a 10,00 con IVA = 8,69 sin IVA → 53 platos (antes, 46).
  if (b->>'net_sales')::numeric <> 44.77 or (b->>'avg_unit_price')::numeric <> 10
     or (b->>'avg_unit_price_net')::numeric <> 8.69 or (b->>'dishes_needed')::numeric <> 53 then
    raise exception 'FALLA 8: el equilibrio en platos con IVA general: %', b;
  end if;
  raise notice '✓ 8) con IVA general hacen falta 53 platos (al precio sin IVA), no 46';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 9) F-210: la proyección sin el 10 % de servicio
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_s     jsonb;
  v_pnl   jsonb;
  v_proj  jsonb;
begin
  perform pg_temp.as_user(v_admin);
  v_s := pg_temp.seed_june();
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal,
                             service_charge, total, delivery_fee, paid_at, created_at)
  values ('CI F-210', 'restaurante', 'entregado', 'pagada', 'efectivo', 20, 2, 22, 0,
          '2025-06-20T12:00:00-05:00', '2025-06-20T12:00:00-05:00');
  v_pnl := public.finance_pnl(date '2025-06-01', date '2025-06-30')->'months'->0;
  v_proj := public.finance_projection(date '2025-06-01');
  if (v_proj->>'actual')::numeric is distinct from (v_pnl->>'gross_sales')::numeric then
    raise exception 'FALLA 9: la proyección (%) debía ser lo vendido sin el servicio (%)',
      v_proj->>'actual', v_pnl->>'gross_sales';
  end if;
  raise notice '✓ 9) la proyección cuenta lo vendido sin el 10 %% de servicio (%)', v_proj->>'actual';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 10) F-211: una reserva cuenta el día de la reserva en todas las pantallas
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_id    uuid;
  v_day   jsonb;
  v_dp_r  numeric;
  v_dp_c  numeric;
begin
  perform pg_temp.as_user(v_admin);
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             delivery_fee, created_at, reservation_at)
  values ('CI F-211', 'reserva', 'nueva', 'pendiente', 'transferencia', 30, 30, 0,
          '2025-06-28T12:00:00-05:00', '2025-07-03T20:00:00-05:00')
  returning id into v_id;
  select revenue into v_dp_r from public.daily_points(date '2025-07-03', date '2025-07-03');
  select revenue into v_dp_c from public.daily_points(date '2025-06-28', date '2025-06-28');
  v_day := public.finance_day_detail(date '2025-07-03');
  if v_dp_r < 30 or v_dp_c <> 0
     or not exists (select 1 from jsonb_array_elements(v_day->'orders') x where x->>'id' = v_id::text)
     or (public.finance_range_breakdown(date '2025-07-01', date '2025-07-31')->>'revenue')::numeric < 30
     or (public.finance_range_breakdown(date '2025-06-01', date '2025-06-30')->>'revenue')::numeric <> 0 then
    raise exception 'FALLA 10: la reserva debía contar el 3 de julio (día %, el 28 de junio %)', v_dp_r, v_dp_c;
  end if;
  raise notice '✓ 10) la reserva cuenta el día de la reserva en el resumen, el diario y su detalle';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 11) F-212: la nómina, la depreciación y los anticipos retenidos en
--     Resultados y en el punto de equilibrio
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_s     jsonb;
  v_run   uuid := gen_random_uuid();
  v_res   uuid;
  m       jsonb;
  b       jsonb;
  v_est   jsonb;
  v_jun   uuid;
  v_jul   uuid;
begin
  perform pg_temp.as_user(v_admin);
  v_s := pg_temp.seed_june();
  -- Una nómina cerrada de junio (costo del empleador 1 000) y 50 de depreciación,
  -- sembradas sin sus dependencias (empleado, bien, periodo).
  set local session_replication_role = replica;
  -- D69 (F-291; docs/09): Finanzas fecha la depreciación por el periodo de
  -- Activos en que se reconoció, como Contabilidad: la línea va con su
  -- periodo de junio. Antes, un period_id inventado (Finanzas leía el mes
  -- programado, schedule_period).
  insert into public.depreciation_periods (tenant_id, legal_entity_id, period, closed_at)
  values (public.current_tenant_id(),
          (select b.legal_entity_id from public.branches b where b.id = public.default_branch_id()),
          date '2025-06-01', now())
  returning id into v_jun;
  insert into public.payroll_runs (id, tenant_id, period, status, params, warnings, blockers)
  values (v_run, public.current_tenant_id(), date '2025-06-01', 'closed', '{}'::jsonb, '[]'::jsonb, '[]'::jsonb);
  insert into public.payroll_slips (tenant_id, run_id, employee_id, branch_id, snapshot, paid_days, gross, taxable,
                                    income_tax, income_total, deduction_total, net, employer_cost, warnings, blockers)
  values (public.current_tenant_id(), v_run, gen_random_uuid(), public.default_branch_id(), '{}'::jsonb, 30, 800, 800,
          0, 800, 75.6, 724.4, 1000, '[]'::jsonb, '[]'::jsonb);
  insert into public.asset_depreciation_lines (tenant_id, period_id, asset_id, branch_id, month_index, schedule_period,
                                               book_amount, deductible_amount, permanent_difference,
                                               temporary_difference, book_accumulated, deductible_accumulated)
  values (public.current_tenant_id(), v_jun, gen_random_uuid(), public.default_branch_id(), 1,
          date '2025-06-01', 50, 50, 0, 0, 50, 50);
  set local session_replication_role = origin;
  -- Un anticipo retenido en junio («No llegó»): 20 de otros ingresos.
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, advance_plan, status, channel,
                                   advance_retained, advance_retained_at)
  values (public.default_branch_id(), '2025-06-20T20:00:00-05:00', 2, 'CI F-212', 'total', 'cancelada', 'panel',
          20, '2025-06-20T23:00:00-05:00')
  returning id into v_res;
  m := public.finance_pnl(date '2025-06-01', date '2025-06-30')->'months'->0;
  if (m->>'payroll')::numeric is distinct from 1000 or (m->>'depreciation')::numeric is distinct from 50
     or (m->>'other_income')::numeric is distinct from 20
     or (m->>'operating_total')::numeric is distinct from 1378.25
     or (m->>'result')::numeric is distinct from (m->>'operating_result')::numeric + 20 then
    raise exception 'FALLA 11: Resultados sin la nómina, la depreciación o lo retenido: %', m;
  end if;
  b := public.finance_budget_report(date '2025-06-01')->'break_even';
  if (b->>'fixed_costs')::numeric is distinct from 1378.25 then
    raise exception 'FALLA 11: el punto de equilibrio sin la nómina ni la depreciación: %', b;
  end if;
  v_est := public.finance_payroll_estimate();
  if (v_est->>'employer_cost')::numeric is distinct from 1000 or v_est->>'period' is distinct from '2025-06' then
    raise exception 'FALLA 11: la nómina de la meta: %', v_est;
  end if;
  -- D69 (F-291): una línea programada para junio que se reconoció en el
  -- periodo de julio (el de junio ya estaba cerrado) va en julio, como en los
  -- libros: junio sigue en 50 y julio suma 10. Sin el arreglo, junio 60 y
  -- julio 0.
  set local session_replication_role = replica;
  insert into public.depreciation_periods (tenant_id, legal_entity_id, period, closed_at)
  values (public.current_tenant_id(),
          (select b.legal_entity_id from public.branches b where b.id = public.default_branch_id()),
          date '2025-07-01', now())
  returning id into v_jul;
  insert into public.asset_depreciation_lines (tenant_id, period_id, asset_id, branch_id, month_index, schedule_period,
                                               book_amount, deductible_amount, permanent_difference,
                                               temporary_difference, book_accumulated, deductible_accumulated)
  values (public.current_tenant_id(), v_jul, gen_random_uuid(), public.default_branch_id(), 1,
          date '2025-06-01', 10, 10, 0, 0, 10, 10);
  set local session_replication_role = origin;
  if (public.finance_pnl(date '2025-06-01', date '2025-06-30')->'months'->0->>'depreciation')::numeric
       is distinct from 50
     or (public.finance_pnl(date '2025-07-01', date '2025-07-31')->'months'->0->>'depreciation')::numeric
       is distinct from 10 then
    raise exception 'FALLA 11: la depreciación no va por su periodo de Activos: junio %, julio %',
      public.finance_pnl(date '2025-06-01', date '2025-06-30')->'months'->0->>'depreciation',
      public.finance_pnl(date '2025-07-01', date '2025-07-31')->'months'->0->>'depreciation';
  end if;
  raise notice '✓ 11) Resultados y el equilibrio suman la nómina (1 000) y la depreciación (50, por su periodo de Activos, D69); lo retenido (20) aparte';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 12) F-214: el rubro de los gastos
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_emp   uuid := pg_temp.mk_member('employee');
  v_id    uuid;
  v_r     jsonb;
  v_bad   boolean := false;
begin
  insert into public.expenses (scope, name, amount, frequency, start_date)
  values ('restaurante', 'CI F-214 gasto', 10, 'mensual', date '2025-01-01') returning id into v_id;
  if (select category from public.expenses where id = v_id) <> 'otros' then
    raise exception 'FALLA 12: un gasto nuevo debía nacer en «otros»';
  end if;
  begin
    update public.expenses set category = 'sueldos' where id = v_id;
  exception when check_violation then v_bad := true;
  end;
  if not v_bad then raise exception 'FALLA 12: «sueldos» no es un rubro (van en RRHH)'; end if;
  perform pg_temp.as_user(v_emp);
  if public.set_expense_category(jsonb_build_object('expense_id', v_id, 'category', 'arriendo'))->>'error'
     is distinct from 'forbidden' then
    raise exception 'FALLA 12: un empleado sin permiso cambió el rubro';
  end if;
  perform pg_temp.as_user(v_admin);
  v_r := public.set_expense_category(jsonb_build_object('expense_id', v_id, 'category', 'arriendo'));
  if v_r->>'ok' is distinct from 'true' or (select category from public.expenses where id = v_id) <> 'arriendo'
     or public.set_expense_category(jsonb_build_object('expense_id', v_id, 'category', 'sueldos'))->>'error'
        is distinct from 'invalid_input' then
    raise exception 'FALLA 12: el dueño cambia el rubro solo a uno de la lista: %', v_r;
  end if;
  raise notice '✓ 12) los gastos tienen rubro de la lista y solo quien los administra lo cambia';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 13) F-260 (D50): la cabecera de Órdenes con la definición de Finanzas.
--     Hoy (día de Quito, como orders_kpis): se cuenta lo que ya hay antes
--     y después de sembrar, y la diferencia tiene que ser la de lo sembrado;
--     después, la cifra entera tiene que ser la de Finanzas.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_acc    uuid := pg_temp.mk_member('accounting');
  v_hr     uuid := pg_temp.mk_member('hr');
  v_client uuid := gen_random_uuid();
  v_main   uuid := public.default_branch_id();
  v_day    date := (now() at time zone 'America/Guayaquil')::date;
  v_from   timestamptz := (now() at time zone 'America/Guayaquil')::date::timestamp at time zone 'America/Guayaquil';
  v_other  uuid;
  v_cash   uuid;
  v_res    uuid;
  v_o      uuid;
  k0       jsonb;
  k1       jsonb;
  c0       jsonb;
  c1       jsonb;
  a1       jsonb;
  v_dp     numeric;
  v_inflow numeric;
begin
  insert into public.branches (legal_entity_id, name, address, city)
  values ((select legal_entity_id from public.branches where id = v_main), 'CI F-260 otra', 'Calle 260', 'Quito')
  returning id into v_other;
  -- La caja, solo en la principal y sin finance.view.
  v_cash := pg_temp.mk_member_at('cashier', v_main);
  insert into auth.users (id, email) values (v_client, 'fin-cli-' || v_client || '@ci.test');
  perform pg_temp.as_user(v_admin);
  k0 := public.orders_kpis();
  perform pg_temp.as_user(v_cash);
  c0 := public.orders_kpis();
  perform pg_temp.as_user(v_admin);
  -- a) En el local, cobrado hoy: 20 + 2 de servicio.
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal,
                             service_charge, total, delivery_fee, paid_at, created_at, state_changed_at)
  values ('CI F-260 a', 'restaurante', 'entregado', 'pagada', 'efectivo', 20, 2, 22, 0, now(), now(), now());
  -- b) En la cocina, sin cobrar: 10 + 1.
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal,
                             service_charge, total, delivery_fee, created_at)
  values ('CI F-260 b', 'restaurante', 'preparando', 'pendiente', 'efectivo', 10, 1, 11, 0, now());
  -- c) Vendido ayer y cobrado hoy: cuenta en lo cobrado, no en lo vendido.
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal,
                             total, delivery_fee, paid_at, created_at, state_changed_at)
  values ('CI F-260 c', 'para_llevar', 'entregado', 'pagada', 'transferencia', 30, 30, 0, now(),
          v_from - interval '12 hours', now());
  -- d) Cancelado hoy: no cuenta.
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal,
                             total, delivery_fee, created_at)
  values ('CI F-260 d', 'restaurante', 'cancelada', 'pendiente', 'efectivo', 40, 40, 0, now());
  -- e) Una reserva hecha hace tres días para hoy: se vende hoy (order_sale_at), sin cobrar.
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal,
                             total, delivery_fee, created_at, reservation_at)
  values ('CI F-260 e', 'reserva', 'nueva', 'pendiente', 'transferencia', 50, 50, 0,
          v_from - interval '3 days', v_from + interval '1 minute');
  -- f) Una reserva hecha hoy para mañana: hoy no se vende.
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal,
                             total, delivery_fee, created_at, reservation_at)
  values ('CI F-260 f', 'reserva', 'nueva', 'pendiente', 'transferencia', 25, 25, 0,
          now(), v_from + interval '1 day 1 hour');
  -- g) Una cuenta cobrada hoy a la que el anticipo ya le había pagado 5 de 12: entran 7.
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal,
                             total, delivery_fee, paid_at, created_at, state_changed_at)
  values ('CI F-260 g', 'restaurante', 'entregado', 'pagada', 'efectivo', 12, 12, 0, now(), now(), now())
  returning id into v_o;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal, prepaid)
  values (v_o, 'CI F-260 plato', 1, 12, 12, 5);
  -- h) En la otra sucursal, sin cobrar: 8 (la caja de la principal no la cuenta).
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal,
                             total, delivery_fee, created_at, branch_id)
  values ('CI F-260 h', 'restaurante', 'nueva', 'pendiente', 'efectivo', 8, 8, 0, now(), v_other);
  -- Los anticipos: el verificado hoy (15) entra; el por verificar (7) y el de ayer (9), no.
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, advance_plan, status, channel)
  values (v_main, v_from + interval '2 days', 2, 'CI F-260', 'total', 'abierta', 'panel')
  returning id into v_res;
  insert into public.reservation_payments (reservation_id, amount, method, status, verified_at, created_at)
  values (v_res, 15, 'efectivo', 'verificado', now(), now()),
         (v_res, 7, 'transferencia', 'por_verificar', null, now()),
         (v_res, 9, 'efectivo', 'verificado', v_from - interval '1 hour', v_from - interval '2 hours');

  k1 := public.orders_kpis();
  if k1->>'ok' is distinct from 'true' or k1->>'day' is distinct from v_day::text then
    raise exception 'FALLA 13: orders_kpis del dueño: %', k1;
  end if;
  -- Lo sembrado, cifra por cifra (vendido a+b+e+g+h; cobrado a+c+g−5+15; servicio a).
  if (k1->>'sales_today')::numeric - (k0->>'sales_today')::numeric is distinct from 100
     or (k1->>'collected_today')::numeric - (k0->>'collected_today')::numeric is distinct from 74
     or (k1->>'service_collected_today')::numeric - (k0->>'service_collected_today')::numeric is distinct from 2
     or (k1->>'paid_count_today')::int - (k0->>'paid_count_today')::int is distinct from 3
     or (k1->>'active')::int - (k0->>'active')::int is distinct from 4
     or (k1->>'unpaid')::int - (k0->>'unpaid')::int is distinct from 4 then
    raise exception 'FALLA 13: lo sembrado no da 100 vendido, 74 cobrado, 2 de servicio, 3 cobros, 4 activas y 4 sin pagar: antes %, después %', k0, k1;
  end if;
  -- La cifra entera es la de Finanzas: el dueño y Contabilidad (finance.view) ven lo mismo.
  foreach v_o in array array[v_admin, v_acc] loop
    perform pg_temp.as_user(v_o);
    a1 := public.orders_kpis();
    select revenue into v_dp from public.daily_points(v_day, v_day);
    v_inflow := (public.finance_cashflow(v_day, v_day)->>'inflow')::numeric;
    if a1->>'ok' is distinct from 'true'
       or (a1->>'sales_today')::numeric is distinct from v_dp
       or (a1->>'collected_today')::numeric - (a1->>'service_collected_today')::numeric is distinct from v_inflow
       or a1->'sales_today' is distinct from k1->'sales_today'
       or a1->'collected_today' is distinct from k1->'collected_today' then
      raise exception 'FALLA 13: «Ventas de hoy» % frente a daily_points %, «Cobrado hoy» % − % frente al flujo %: %',
        a1->>'sales_today', v_dp, a1->>'collected_today', a1->>'service_collected_today', v_inflow, a1;
    end if;
  end loop;
  -- La caja de la principal: sin el dinero (no ve Finanzas) y sin lo de la otra sucursal.
  perform pg_temp.as_user(v_cash);
  c1 := public.orders_kpis();
  if c1->>'ok' is distinct from 'true'
     or jsonb_typeof(c1->'sales_today') is distinct from 'null'
     or jsonb_typeof(c1->'collected_today') is distinct from 'null'
     or jsonb_typeof(c1->'service_collected_today') is distinct from 'null'
     or (c1->>'active')::int - (c0->>'active')::int is distinct from 3
     or (c1->>'unpaid')::int - (c0->>'unpaid')::int is distinct from 3
     or (c1->>'paid_count_today')::int - (c0->>'paid_count_today')::int is distinct from 3 then
    raise exception 'FALLA 13: la caja de la principal: antes %, después %', c0, c1;
  end if;
  -- Sin orders.view (RRHH) o un cliente: forbidden.
  perform pg_temp.as_user(v_hr);
  if public.orders_kpis()->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA 13: RRHH (sin orders.view) leyó la cabecera de Órdenes';
  end if;
  perform pg_temp.as_user(v_client);
  if public.orders_kpis()->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA 13: un cliente leyó la cabecera de Órdenes';
  end if;
  raise notice '✓ 13) la cabecera de Órdenes: «Ventas de hoy» = daily_points (%), «Cobrado hoy» − el 10 %% = el flujo; la caja sin dinero y solo su sucursal',
    k1->>'sales_today';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 14) D71 (F-310): lo cobrado de daily_points cuenta lo que ya pagó el
--     anticipo de una cuenta sin cobrar. «Pendiente» del Inicio (ventas −
--     cobrado) sube lo mismo que el por cobrar de finance_cashflow.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_day   date := (now() at time zone 'America/Guayaquil')::date;
  v_o     uuid;
  d0      record;
  d1      record;
  r0      numeric;
  r1      numeric;
begin
  perform pg_temp.as_user(v_admin);
  select revenue, collected into d0 from public.daily_points(v_day, v_day);
  r0 := (public.finance_cashflow(v_day, v_day)->>'receivable')::numeric;
  -- Una cuenta de 20 sin cobrar a la que el anticipo de su reserva ya le pagó 10.
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal,
                             total, delivery_fee, created_at)
  values ('CI D71 a', 'restaurante', 'preparando', 'pendiente', 'efectivo', 20, 20, 0, now())
  returning id into v_o;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal, prepaid)
  values (v_o, 'CI D71 plato', 1, 20, 20, 10);
  -- Y una cobrada entera de 5: entra completa en lo cobrado.
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal,
                             total, delivery_fee, paid_at, created_at, state_changed_at)
  values ('CI D71 b', 'restaurante', 'entregado', 'pagada', 'efectivo', 5, 5, 0, now(), now(), now());
  select revenue, collected into d1 from public.daily_points(v_day, v_day);
  r1 := (public.finance_cashflow(v_day, v_day)->>'receivable')::numeric;
  if d1.revenue - d0.revenue is distinct from 25 or d1.collected - d0.collected is distinct from 15 then
    raise exception 'FALLA 14: lo cobrado debía subir 15 (5 cobrados y 10 del anticipo) y las ventas 25: ventas % → %, cobrado % → %',
      d0.revenue, d1.revenue, d0.collected, d1.collected;
  end if;
  if (d1.revenue - d1.collected) - (d0.revenue - d0.collected) is distinct from 10
     or r1 - r0 is distinct from 10 then
    raise exception 'FALLA 14: «Pendiente» (ventas − cobrado) y el por cobrar del flujo debían subir 10: % y %',
      (d1.revenue - d1.collected) - (d0.revenue - d0.collected), r1 - r0;
  end if;
  raise notice '✓ 14) lo cobrado cuenta lo que ya pagó el anticipo: «Pendiente» sube 10, igual que el por cobrar del flujo';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 15) D72 (F-304): daily_points trae el IVA incluido en las ventas del día
--     con la regla de la factura, el mismo de Resultados. Con IVA general,
--     como §8, para que el caso no dé cero con un régimen sin IVA.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_s     jsonb;
  v_vat   numeric;
  v_rev   numeric;
  v_d10   numeric;
  m       jsonb;
begin
  perform pg_temp.as_user(v_admin);
  update public.legal_entities set regime = 'general'
   where id = (select legal_entity_id from public.branches where id = public.default_branch_id());
  v_s := pg_temp.seed_june();
  select sum(vat), sum(revenue) into v_vat, v_rev from public.daily_points(date '2025-06-01', date '2025-06-30');
  select vat into v_d10 from public.daily_points(date '2025-06-10', date '2025-06-10');
  m := public.finance_pnl(date '2025-06-01', date '2025-06-30')->'months'->0;
  -- 2,61 + 2,61 + 1,31 + 0,20 del envío (docs/38 §2): 6,73.
  if v_vat is distinct from 6.73 or v_vat is distinct from (m->>'vat')::numeric
     or v_d10 is distinct from pg_temp.vat_of(20, 2, date '2025-06-10') or v_d10 is distinct from 2.61
     or v_rev is distinct from 51.50 then
    raise exception 'FALLA 15: el IVA de daily_points (% en el mes, % el 10, ventas %) debía ser el de Resultados (%): 6,73 y 2,61',
      v_vat, v_d10, v_rev, m->>'vat';
  end if;
  raise notice '✓ 15) daily_points trae el IVA con la regla de la factura (6,73 en junio, igual que Resultados); las ventas siguen con IVA';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 16) D72 (F-305): daily_points trae la nómina aprobada o cerrada cuyo
--     periodo es el mes (la regla de finance_pnl), prorrateada por día; un
--     borrador no cuenta, y quien solo administra los gastos no la ve.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_exp   uuid := pg_temp.mk_staff_keys(array['expenses.manage']);
  v_s     jsonb;
  v_run   uuid := gen_random_uuid();
  v_draft uuid := gen_random_uuid();
  v_sum   numeric;
  v_d10   numeric;
  v_three numeric;
  v_jul   numeric;
  v_n     int;
  v_seen  numeric;
  v_pur   numeric;
begin
  perform pg_temp.as_user(v_admin);
  v_s := pg_temp.seed_june();
  -- La nómina cerrada de junio de §11 (costo del empleador 1 000) y un
  -- borrador de julio (500), sembrados sin sus dependencias.
  set local session_replication_role = replica;
  insert into public.payroll_runs (id, tenant_id, period, status, params, warnings, blockers)
  values (v_run, public.current_tenant_id(), date '2025-06-01', 'closed', '{}'::jsonb, '[]'::jsonb, '[]'::jsonb),
         (v_draft, public.current_tenant_id(), date '2025-07-01', 'draft', '{}'::jsonb, '[]'::jsonb, '[]'::jsonb);
  insert into public.payroll_slips (tenant_id, run_id, employee_id, branch_id, snapshot, paid_days, gross, taxable,
                                    income_tax, income_total, deduction_total, net, employer_cost, warnings, blockers)
  values (public.current_tenant_id(), v_run, gen_random_uuid(), public.default_branch_id(), '{}'::jsonb, 30, 800, 800,
          0, 800, 75.6, 724.4, 1000, '[]'::jsonb, '[]'::jsonb),
         (public.current_tenant_id(), v_draft, gen_random_uuid(), public.default_branch_id(), '{}'::jsonb, 30, 400, 400,
          0, 400, 37.8, 362.2, 500, '[]'::jsonb, '[]'::jsonb);
  set local session_replication_role = origin;
  select sum(payroll) into v_sum from public.daily_points(date '2025-06-01', date '2025-06-30');
  select payroll into v_d10 from public.daily_points(date '2025-06-10', date '2025-06-10');
  -- Un rango corto prorratea con los días del mes, no con los del rango.
  select sum(payroll) into v_three from public.daily_points(date '2025-06-10', date '2025-06-12');
  select sum(payroll) into v_jul from public.daily_points(date '2025-07-01', date '2025-07-31');
  if abs(v_sum - 1000) > 0.01 or round(v_d10, 2) is distinct from round(1000 / 30.0, 2)
     or round(v_three, 2) is distinct from 100.00 or v_jul is distinct from 0 then
    raise exception 'FALLA 16: la nómina por día (junio %, el 10 %, del 10 al 12 %, julio en borrador %)',
      v_sum, v_d10, v_three, v_jul;
  end if;
  -- Quien solo administra los gastos lee las compras del mes, no la nómina.
  perform pg_temp.as_user(v_exp);
  select count(*), coalesce(sum(payroll), 0), coalesce(sum(purchases), 0) into v_n, v_seen, v_pur
    from public.daily_points(date '2025-06-01', date '2025-06-30');
  if v_n <> 30 or v_seen <> 0 or v_pur <> 75 then
    raise exception 'FALLA 16: con expenses.manage, los 30 días con las compras (75) y sin la nómina: % días, nómina %, compras %',
      v_n, v_seen, v_pur;
  end if;
  raise notice '✓ 16) daily_points trae la nómina cerrada del mes por día (1 000 en junio); el borrador no; expenses.manage no la ve';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 17) D73 (F-258): devolver un pedido no borra su entrada. A (15 + 1,50 de
--     servicio) y B (2 × 15 + 3 de servicio) se cobran ayer; hoy A se
--     devuelve entero, a B se le quita un plato, C (15 + 1,50), cobrado
--     hoy, también se devuelve, y a D (2 × 15 + 3), cobrado hoy, se le
--     quita un plato hoy. Ayer sigue entrando lo que entró; hoy salen las
--     cuatro devoluciones sin el 10 %; «Cobrado hoy» − el 10 % sigue siendo
--     el flujo (D50), también con el servicio del plato quitado de D.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_yday  date := (now() at time zone 'America/Guayaquil')::date - 1;
  v_dish  uuid;
  v_a     uuid;
  v_b     uuid;
  v_c     uuid;
  v_d     uuid;
  v_o     uuid;
  v_req   jsonb;
  r       jsonb;
  y0      numeric;
  y1      numeric;
  y2      numeric;
  t0      jsonb;
  t1      jsonb;
  t2      jsonb;
  k0      jsonb;
  k2      jsonb;
begin
  perform pg_temp.as_fresh(v_admin);
  insert into public.menu_items (name, category, price, is_active, sort_order)
  values ('CI F-258 plato', (select key from public.menu_categories order by key limit 1), 15.00, true, 999)
  returning id into v_dish;
  y0 := (public.finance_cashflow(v_yday, v_yday)->>'inflow')::numeric;
  t0 := public.finance_cashflow(v_today, v_today);
  k0 := public.orders_kpis();
  -- Cobrados ayer, todavía en la cocina (no entregados: se pueden devolver).
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal,
                             service_charge, total, delivery_fee, paid_at, created_at)
  values ('CI F-258 A', 'restaurante', 'preparando', 'pagada', 'efectivo', 15, 1.50, 16.50, 0,
          now() - interval '1 day', now() - interval '1 day')
  returning id into v_a;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal)
  values (v_a, v_dish, 'CI F-258 plato', 1, 15, 15);
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal,
                             service_charge, total, delivery_fee, paid_at, created_at)
  values ('CI F-258 B', 'restaurante', 'preparando', 'pagada', 'efectivo', 30, 3.00, 33.00, 0,
          now() - interval '1 day', now() - interval '1 day')
  returning id into v_b;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal)
  values (v_b, v_dish, 'CI F-258 plato', 2, 15, 30);
  -- Cobrados hoy.
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal,
                             service_charge, total, delivery_fee, paid_at, created_at)
  values ('CI F-258 C', 'restaurante', 'preparando', 'pagada', 'efectivo', 15, 1.50, 16.50, 0, now(), now())
  returning id into v_c;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal)
  values (v_c, v_dish, 'CI F-258 plato', 1, 15, 15);
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal,
                             service_charge, total, delivery_fee, paid_at, created_at)
  values ('CI F-258 D', 'restaurante', 'preparando', 'pagada', 'efectivo', 30, 3.00, 33.00, 0, now(), now())
  returning id into v_d;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal)
  values (v_d, v_dish, 'CI F-258 plato', 2, 15, 30);
  y1 := (public.finance_cashflow(v_yday, v_yday)->>'inflow')::numeric;
  t1 := public.finance_cashflow(v_today, v_today);
  if y1 - y0 is distinct from 45 or (t1->>'inflow')::numeric - (t0->>'inflow')::numeric is distinct from 45 then
    raise exception 'FALLA 17: cobrados, ayer entran 45 (15 + 30, sin el 10 %%) y hoy 45 (15 + 30): ayer %, hoy %',
      y1 - y0, (t1->>'inflow')::numeric - (t0->>'inflow')::numeric;
  end if;

  -- Hoy: A y C se devuelven enteros (duplicados) y a B y a D se les quita un plato.
  foreach v_o in array array[v_a, v_c] loop
    v_req := public.request_refund(jsonb_build_object('order_id', v_o, 'reason_code', 'duplicate'));
    r := public.decide_refund(jsonb_build_object('request_id', v_req->>'request_id', 'approve', true));
    if r->>'ok' is distinct from 'true' then
      raise exception 'FALLA 17: no se devolvió el pedido: % / %', v_req, r;
    end if;
  end loop;
  foreach v_o in array array[v_b, v_d] loop
    v_req := public.request_item_removal(jsonb_build_object('order_id', v_o,
               'item_id', (select id from public.order_items where order_id = v_o),
               'quantity', 1, 'reason_code', 'defective_not_replaceable'));
    r := public.decide_refund(jsonb_build_object('request_id', v_req->>'request_id', 'approve', true));
    if r->>'ok' is distinct from 'true' or (v_req->>'amount')::numeric is distinct from 16.50
       or (select service_charge from public.orders where id = v_o) is distinct from 1.50 then
      raise exception 'FALLA 17: quitar un plato devuelve 15 + 1,50 de servicio: % / %', v_req, r;
    end if;
  end loop;
  if (select count(*) from public.order_refunds where order_id in (v_a, v_b, v_c, v_d)) <> 4
     or (select payment_status from public.orders where id = v_a) <> 'reembolsada' then
    raise exception 'FALLA 17: las cuatro devoluciones debían quedar registradas';
  end if;

  y2 := (public.finance_cashflow(v_yday, v_yday)->>'inflow')::numeric;
  t2 := public.finance_cashflow(v_today, v_today);
  -- Lo que entró ayer no cambia.
  if y2 is distinct from y1 then
    raise exception 'FALLA 17: devolver hoy borró hacia atrás la entrada de ayer: % → %', y1, y2;
  end if;
  -- Hoy: C y D siguen entrando y salen 15 + 15 + 15 + 15, sin el 10 % (66,00
  -- con él).
  if (t2->>'inflow')::numeric is distinct from (t1->>'inflow')::numeric
     or (t2->>'refunds')::numeric - (t0->>'refunds')::numeric is distinct from 60
     or (t2->>'outflow')::numeric - (t1->>'outflow')::numeric is distinct from 60
     or (t2->>'net')::numeric - (t1->>'net')::numeric is distinct from -60 then
    raise exception 'FALLA 17: hoy debían salir 60 (sin el 10 %%) y seguir entrando C y D: entradas % → %, devoluciones % → %',
      t1->>'inflow', t2->>'inflow', t0->>'refunds', t2->>'refunds';
  end if;
  -- D50: «Cobrado hoy» (C y D con su 10 %, también el del plato que se le
  -- quitó a D después) − el 10 % = las entradas de hoy.
  k2 := public.orders_kpis();
  if (k2->>'collected_today')::numeric - (k0->>'collected_today')::numeric is distinct from 49.50
     or (k2->>'service_collected_today')::numeric - (k0->>'service_collected_today')::numeric is distinct from 4.50
     or (k2->>'collected_today')::numeric - (k2->>'service_collected_today')::numeric
        is distinct from (t2->>'inflow')::numeric then
    raise exception 'FALLA 17: «Cobrado hoy» % − % debía ser el flujo de hoy (%), con C y D dentro',
      k2->>'collected_today', k2->>'service_collected_today', t2->>'inflow';
  end if;
  raise notice '✓ 17) devolver hoy no borra lo que entró ayer (45); hoy salen 60 sin el 10 %%; «Cobrado hoy» − el 10 %% = el flujo';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 18) D73 (F-283): la nómina cerrada de junio sale del flujo por su neto el
--     30 (la aprobada sin cerrar de julio, no); Resultados resta «Salidas y
--     utilidades»: el desahucio de una liquidación aprobada (no sus décimos
--     ni sus vacaciones, ni una en borrador) y las utilidades y el salario
--     digno aprobados, al 31-dic de su ejercicio.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_s     jsonb;
  v_run   uuid := gen_random_uuid();
  v_open  uuid := gen_random_uuid();
  v_term  uuid := gen_random_uuid();
  v_draft uuid := gen_random_uuid();
  v_cf    jsonb;
  d30     jsonb;
  m       jsonb;
  dec     jsonb;
begin
  perform pg_temp.as_user(v_admin);
  v_s := pg_temp.seed_june();
  set local session_replication_role = replica;
  insert into public.payroll_runs (id, tenant_id, period, status, params, warnings, blockers)
  values (v_run, public.current_tenant_id(), date '2025-06-01', 'closed', '{}'::jsonb, '[]'::jsonb, '[]'::jsonb),
         (v_open, public.current_tenant_id(), date '2025-07-01', 'approved', '{}'::jsonb, '[]'::jsonb, '[]'::jsonb);
  insert into public.payroll_slips (tenant_id, run_id, employee_id, branch_id, snapshot, paid_days, gross, taxable,
                                    income_tax, income_total, deduction_total, net, employer_cost, warnings, blockers)
  values (public.current_tenant_id(), v_run, gen_random_uuid(), public.default_branch_id(), '{}'::jsonb, 30, 800, 800,
          0, 800, 75.6, 724.4, 1000, '[]'::jsonb, '[]'::jsonb),
         (public.current_tenant_id(), v_open, gen_random_uuid(), public.default_branch_id(), '{}'::jsonb, 30, 600, 600,
          0, 600, 56.7, 543.3, 750, '[]'::jsonb, '[]'::jsonb);
  -- Una salida aprobada el 20-jun (desahucio 100, décimo y vacaciones 50) y
  -- otra en borrador (999 de desahucio).
  insert into public.employee_terminations (id, tenant_id, employee_id, terminated_on, cause, status,
                                            income_total, net)
  values (v_term, public.current_tenant_id(), gen_random_uuid(), date '2025-06-20', 'unjustified_dismissal',
          'approved', 150, 150),
         (v_draft, public.current_tenant_id(), gen_random_uuid(), date '2025-06-25', 'unjustified_dismissal',
          'draft', 999, 999);
  insert into public.employee_termination_lines (tenant_id, termination_id, position, concept, side, amount, formula)
  values (public.current_tenant_id(), v_term, 1, 'desahucio', 'income', 100, 'CI'),
         (public.current_tenant_id(), v_term, 2, 'd13_proportional', 'income', 30, 'CI'),
         (public.current_tenant_id(), v_term, 3, 'vacation_proportional', 'income', 20, 'CI'),
         (public.current_tenant_id(), v_draft, 1, 'desahucio', 'income', 999, 'CI');
  -- Las utilidades de 2024, aprobadas (200 de participación y 50 de salario
  -- digno), y las de 2023 en borrador.
  insert into public.profit_sharing_runs (tenant_id, legal_entity_id, fiscal_year, profit_base, profit_source_note,
                                          status, participation_total, dignified_total)
  values (public.current_tenant_id(), gen_random_uuid(), 2024, 1500, 'CI F-283', 'approved', 200, 50),
         (public.current_tenant_id(), gen_random_uuid(), 2023, 900, 'CI F-283', 'draft', 135, 10);
  set local session_replication_role = origin;

  v_cf := public.finance_cashflow(date '2025-06-01', date '2025-06-30');
  select x into d30 from jsonb_array_elements(v_cf->'data') x where x->>'day' = '2025-06-30';
  -- §3 más la nómina: salidas 377,00 + 724,40; neto 51,50 − 1 101,40.
  if (d30->>'payroll')::numeric is distinct from 724.40 or (v_cf->>'payroll')::numeric is distinct from 724.40
     or (v_cf->>'outflow')::numeric is distinct from 1101.40 or (v_cf->>'net')::numeric is distinct from -1049.90
     or (public.finance_cashflow(date '2025-07-01', date '2025-07-31')->>'payroll')::numeric is distinct from 0 then
    raise exception 'FALLA 18: la nómina cerrada de junio sale el 30 por su neto (724,40) y la aprobada de julio no: % / %',
      d30, v_cf - 'data';
  end if;
  m := public.finance_pnl(date '2025-06-01', date '2025-06-30')->'months'->0;
  dec := public.finance_pnl(date '2024-12-01', date '2024-12-31')->'months'->0;
  -- §1 más la nómina (1 000) y el desahucio (100): 328,25 + 1 100.
  if (m->>'settlements')::numeric is distinct from 100 or (m->>'payroll')::numeric is distinct from 1000
     or (m->>'operating_total')::numeric is distinct from 1428.25
     or (m->>'result')::numeric is distinct from round((m->>'net_sales')::numeric - (m->>'cogs')::numeric - 1428.25, 2)
     or (dec->>'settlements')::numeric is distinct from 250
     or (dec->>'operating_total')::numeric - (dec->>'expenses_total')::numeric - (dec->>'purchases_expensed')::numeric
        - (dec->>'waste')::numeric - (dec->>'adjustments')::numeric - (dec->>'courtesies')::numeric
        - (dec->>'delivery_cost')::numeric - (dec->>'payroll')::numeric - (dec->>'depreciation')::numeric
        is distinct from 250 then
    raise exception 'FALLA 18: «Salidas y utilidades» = el desahucio aprobado (100) en junio y las utilidades (250) en diciembre: % / %',
      m, dec;
  end if;
  raise notice '✓ 18) la nómina cerrada sale del flujo (724,40 el 30-jun); Resultados resta el desahucio (100) y las utilidades (250 al 31-dic)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 19) D111 (lote 4, p3; migración 20261103124000): una sola proyección al
--     cierre. finance_projection trae también la cifra sin IVA, la que usa
--     la meta del Resumen (D72): con IVA general, junio de 2025 (cerrado)
--     da 44,77 = 51,50 − 6,73, las ventas netas de Resultados y lo mismo
--     que suma daily_points sin IVA; en el mes en curso, lo que se resta en
--     cada día de la semana es el IVA promedio de ese día según
--     daily_points, y lo proyectado sin IVA es lo real sin IVA más el
--     promedio sin IVA de cada día que falta. Las cifras con IVA no cambian.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_s     jsonb;
  v_r     jsonb;
  v_cut   date;
  v_rest  numeric;
  v_dp    numeric;
  v_bad   text;
begin
  perform pg_temp.as_user(v_admin);
  update public.legal_entities set regime = 'general'
   where id = (select legal_entity_id from public.branches where id = public.default_branch_id());
  v_s := pg_temp.seed_june();
  -- 19a) El mes cerrado, sin IVA: las ventas netas de Resultados.
  v_r := public.finance_projection(date '2025-06-01');
  select sum(revenue - vat) into v_dp from public.daily_points(date '2025-06-01', date '2025-06-30');
  if (v_r->>'actual')::numeric is distinct from 51.50 or (v_r->>'projected')::numeric is distinct from 51.50
     or (v_r->>'actual_ex_vat')::numeric is distinct from 44.77
     or (v_r->>'projected_ex_vat')::numeric is distinct from 44.77
     or (v_r->>'actual_ex_vat')::numeric is distinct from
          (public.finance_pnl(date '2025-06-01', date '2025-06-30')->'months'->0->>'net_sales')::numeric
     or (v_r->>'actual_ex_vat')::numeric is distinct from v_dp then
    raise exception 'FALLA 19a: la proyección sin IVA de junio (% · %) debía ser 44,77, como Resultados y daily_points (%)',
      v_r->>'actual_ex_vat', v_r->>'projected_ex_vat', v_dp;
  end if;
  -- 19b) El mes en curso: el IVA de cada día de la semana, el de daily_points.
  v_r := public.finance_projection(null);
  v_cut := (v_r->>'cut')::date;
  select string_agg(format('%s: %s - %s <> %s', x.dow, w.value->>'avg', w.value->>'avg_ex_vat', round(x.vat, 2)), '; ')
    into v_bad
    from (select extract(dow from d.day)::int as dow, avg(d.vat) as vat
            from public.daily_points(v_cut - 55, v_cut) d group by 1) x
    join jsonb_each(v_r->'by_weekday') w on w.key = x.dow::text
   where abs((w.value->>'avg')::numeric - (w.value->>'avg_ex_vat')::numeric - x.vat) > 0.01;
  if v_bad is not null or (select count(*) from jsonb_each(v_r->'by_weekday') w where w.value ? 'avg_ex_vat') <> 7 then
    raise exception 'FALLA 19b: el promedio sin IVA de cada día no resta el IVA de daily_points: %', coalesce(v_bad, v_r::text);
  end if;
  select coalesce(sum((v_r->'by_weekday'->(extract(dow from g)::int)::text->>'avg_ex_vat')::numeric), 0) into v_rest
    from generate_series((v_cut + 1)::timestamp, date_trunc('month', v_cut::timestamp) + interval '1 month - 1 day',
                         interval '1 day') g;
  if (v_r->>'projected_ex_vat')::numeric is distinct from round((v_r->>'actual_ex_vat')::numeric + v_rest, 2) then
    raise exception 'FALLA 19b: lo proyectado sin IVA (%) debía ser lo real sin IVA (%) más %',
      v_r->>'projected_ex_vat', v_r->>'actual_ex_vat', v_rest;
  end if;
  raise notice '✓ 19) D111: la proyección sin IVA de junio es 44,77 (Resultados y daily_points); en el mes en curso resta el IVA de cada día';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 20) Lote 4 (p3; migración 20261103124000): Resultados avisa la
--     depreciación sin cerrar. Con el primer mes de Activos en junio de
--     2025 y una cocina en uso: junio (cerrado) no avisa, julio (terminó y
--     no se cerró) sí, mayo (antes del primer mes) no y el mes en curso
--     (no terminó) no. Un terreno solo no avisa. Ninguna cifra cambia.
--     Los bienes y los periodos de la base se dejan fuera en la transacción.
-- ---------------------------------------------------------------------
begin;
set local session_replication_role = replica;
delete from public.deferred_tax_ledger;
delete from public.asset_year_closes;
delete from public.asset_count_items;
delete from public.asset_counts;
delete from public.asset_documents;
delete from public.asset_disposals;
delete from public.asset_depreciation_lines;
delete from public.depreciation_periods;
delete from public.asset_events;
delete from public.fixed_assets;
set local session_replication_role = origin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_r     jsonb;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_pend  jsonb;
begin
  perform pg_temp.as_user(v_admin);
  update public.module_switches set enabled = true where key = 'module_activos';
  update public.asset_settings set start_period = date '2025-06-01' where tenant_id = public.current_tenant_id();
  -- Un terreno solo: ningún mes avisa.
  v_r := public.asset_save(jsonb_build_object('name', 'Terreno CI', 'branch_id', public.default_branch_id(), 'cost', 1000,
           'residual_value', 0, 'available_for_use_on', '2025-01-01',
           'category_id', (select id from public.asset_categories where tenant_id = public.current_tenant_id()
                            and fiscal_class = 'land' and system limit 1)));
  if v_r->>'ok' is distinct from 'true' then raise exception 'FALLA 20: el terreno: %', v_r; end if;
  if (public.finance_pnl(date '2025-07-01', date '2025-07-31')->'months'->0->>'depreciation_pending')::boolean
       is distinct from false then
    raise exception 'FALLA 20: con solo un terreno, julio avisó la depreciación';
  end if;
  v_r := public.asset_save(jsonb_build_object('name', 'Cocina CI', 'branch_id', public.default_branch_id(), 'cost', 5700,
           'residual_value', 300, 'useful_life_months', 96, 'available_for_use_on', '2025-01-01',
           'category_id', (select id from public.asset_categories where tenant_id = public.current_tenant_id()
                            and fiscal_class = 'machinery' and system limit 1)));
  if v_r->>'ok' is distinct from 'true' then raise exception 'FALLA 20: la cocina: %', v_r; end if;
  v_r := public.asset_close_month(jsonb_build_object('period', '2025-06-01'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'FALLA 20: cerrar junio: %', v_r; end if;
  select jsonb_object_agg(m->>'month', m->'depreciation_pending') into v_pend
    from jsonb_array_elements(public.finance_pnl(date '2025-05-01', date '2025-07-31')->'months') m;
  if v_pend is distinct from '{"2025-05": false, "2025-06": false, "2025-07": true}'::jsonb then
    raise exception 'FALLA 20: el aviso de la depreciación sin cerrar: %', v_pend;
  end if;
  if (public.finance_pnl(date_trunc('month', v_today::timestamp)::date, v_today)->'months'->0->>'depreciation_pending')::boolean
       is distinct from false then
    raise exception 'FALLA 20: el mes en curso avisó la depreciación sin cerrar';
  end if;
  raise notice '✓ 20) Resultados avisa la depreciación sin cerrar de julio; junio cerrado, mayo antes del primer mes, el mes en curso y un terreno solo no';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 21a) D119: con el registro de turismo y una tarifa de turismo del 8 %
--      el 12-jun, el envío de O3 (1,50) sigue con la tarifa general, como
--      en la factura: el IVA de Finanzas de ese día es el de
--      order_tax_lines (0,74 del plato + 0,20 del envío = 0,94). Antes
--      Finanzas le cobraba al envío la de turismo (0,74 + 0,11 = 0,85).
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_s      jsonb;
  v_entity uuid;
  v_fin    numeric;
  v_inv    numeric;
begin
  perform pg_temp.as_user(v_admin);
  select legal_entity_id into v_entity from public.branches where id = public.default_branch_id();
  update public.legal_entities set regime = 'general' where id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, tourism_registry, luaf_until)
  values (v_entity, true, null)
  on conflict (legal_entity_id) do update set tourism_registry = true, luaf_until = null;
  insert into public.tax_rate_periods (rate, sri_code, starts_on, ends_on, tourism_only)
  values (8.00, '8', date '2025-06-12', date '2025-06-12', true);
  v_s := pg_temp.seed_june();
  select sum(tax) into v_fin from public.finance_vat_between(date '2025-06-12', date '2025-06-12');
  select sum(tax) into v_inv from public.order_tax_lines((v_s->>'o3')::uuid, date '2025-06-12');
  if v_fin is distinct from v_inv or v_inv is distinct from 0.94 then
    raise exception 'FALLA 21a: con turismo, el IVA de Finanzas del 12-jun (%) debía ser el de la factura de O3 (%), 0,94',
      v_fin, v_inv;
  end if;
  if (public.finance_pnl(date '2025-06-01', date '2025-06-30')->'months'->0->>'vat')::numeric
       is distinct from (select sum(tax) from public.finance_vat_between(date '2025-06-01', date '2025-06-30')) then
    raise exception 'FALLA 21a: el IVA de Resultados de junio debía ser el de finance_vat_between';
  end if;
  raise notice '✓ 21a) D119: con turismo, el envío lleva la tarifa general y el IVA de Finanzas es el de la factura (0,94)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 21b) D119: un pedido de 1 plato (costo 2,50) vendido y cobrado el
--      30-jun-2025 se devuelve entero hoy. Sale de las ventas de junio y
--      su costo también: junio vuelve a 51,50 de ventas y 12,50 de costo de
--      ventas, y el costo de ventas del mes en curso no baja por esa
--      devolución. Antes junio se quedaba con 15,00 de costo (el de una
--      venta que ya no aparece) y el mes en curso bajaba 2,50.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_month date := date_trunc('month', (now() at time zone 'America/Guayaquil'))::date;
  v_s     jsonb;
  v_o     uuid;
  v_at    timestamptz := '2025-06-30T12:00:00-05:00';
  v_req   jsonb;
  r       jsonb;
  m       jsonb;
  v_cur0  numeric;
  v_cur1  numeric;
begin
  perform pg_temp.as_fresh(v_admin);
  v_s := pg_temp.seed_june();
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             delivery_fee, paid_at, created_at, stock_consumed)
  values ('CI D119 devuelto', 'restaurante', 'nueva', 'pagada', 'transferencia', 10, 10, 0, v_at, v_at,
          jsonb_build_object(v_s->>'item', 1))
  returning id into v_o;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal)
  values (v_o, (v_s->>'dish')::uuid, 'CI-H35 plato', 1, 10, 10);
  r := public.inventory_apply((v_s->>'item')::uuid, 'venta', -1, null, v_o, null, null, v_at);
  m := public.finance_pnl(date '2025-06-01', date '2025-06-30')->'months'->0;
  if (m->>'gross_sales')::numeric is distinct from 61.50 or (m->>'cogs')::numeric is distinct from 15.00 then
    raise exception 'FALLA 21b: vendido, junio debía tener 61,50 de ventas y 15,00 de costo: %', m;
  end if;
  v_cur0 := (public.finance_pnl(v_month, v_today)->'months'->0->>'cogs')::numeric;
  v_req := public.request_refund(jsonb_build_object('order_id', v_o, 'reason_code', 'customer_request'));
  r := public.decide_refund(jsonb_build_object('request_id', v_req->>'request_id', 'approve', true));
  if r->>'ok' is distinct from 'true' or (select status from public.orders where id = v_o) <> 'cancelada'
     or not exists (select 1 from public.inventory_movements
                     where order_id = v_o and kind = 'devolucion' and total_cost = 2.50) then
    raise exception 'FALLA 21b: la devolución debía cancelar el pedido y devolver su insumo a 2,50: % / %', v_req, r;
  end if;
  m := public.finance_pnl(date '2025-06-01', date '2025-06-30')->'months'->0;
  v_cur1 := (public.finance_pnl(v_month, v_today)->'months'->0->>'cogs')::numeric;
  if (m->>'gross_sales')::numeric is distinct from 51.50 or (m->>'cogs')::numeric is distinct from 12.50 then
    raise exception 'FALLA 21b: devuelto, junio debía volver a 51,50 de ventas y 12,50 de costo (sin el costo de lo devuelto): %', m;
  end if;
  if v_cur1 is distinct from v_cur0 then
    raise exception 'FALLA 21b: la devolución de una venta de junio cambió el costo de ventas del mes en curso: % → %',
      v_cur0, v_cur1;
  end if;
  raise notice '✓ 21b) D119: el costo de una venta devuelta sale del mes de la venta (junio 12,50) y no del mes de la devolución';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 21c) D119: un gasto de 100 al mes sin día de cobro. En el flujo, junio
--      (30 días) y julio (31) de 2025 suman lo mismo que Resultados
--      (100,00 de ese gasto), y la segunda quincena de junio, lo de
--      expense_amount_between (50,00). Antes cada día se redondeaba por su
--      lado: 3,33 × 30 = 99,90 en junio y 3,23 × 31 = 100,13 en julio.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_e     uuid;
  v_two   jsonb;
  v_flow  numeric;
  v_want  numeric;
  v_m     record;
begin
  perform pg_temp.as_user(v_admin);
  insert into public.expenses (scope, name, amount, frequency, start_date)
  values ('restaurante', 'CI D119 internet', 100, 'mensual', date '2025-01-01')
  returning id into v_e;
  if public.expense_amount_between(v_e, date '2025-06-01', date '2025-06-30') <> 100
     or public.expense_amount_between(v_e, date '2025-07-01', date '2025-07-31') <> 100
     or public.expense_amount_between(v_e, date '2025-06-16', date '2025-06-30') <> 50 then
    raise exception 'FALLA 21c: el gasto de prueba debía dar 100,00 en junio y en julio, y 50,00 en la quincena';
  end if;
  -- Junio y julio en un solo rango; la quincena, en el suyo.
  v_two := public.finance_cashflow(date '2025-06-01', date '2025-07-31');
  for v_m in select * from (values (date '2025-06-01', date '2025-06-30', true),
                                   (date '2025-07-01', date '2025-07-31', true),
                                   (date '2025-06-16', date '2025-06-30', false)) x(f, t, in_two) loop
    select sum((d->>'expenses')::numeric) into v_flow
      from jsonb_array_elements(case when v_m.in_two then v_two->'data'
                                     else public.finance_cashflow(v_m.f, v_m.t)->'data' end) d
     where (d->>'day')::date between v_m.f and v_m.t;
    select coalesce(sum(public.expense_amount_between(e.id, v_m.f, v_m.t)), 0) into v_want
      from public.expenses e where e.scope = 'restaurante';
    if v_flow is distinct from v_want then
      raise exception 'FALLA 21c: los gastos del flujo del % al % (%) debían ser los de expense_amount_between (%)',
        v_m.f, v_m.t, v_flow, v_want;
    end if;
  end loop;
  if (select sum((d->>'expenses')::numeric)
        from jsonb_array_elements(v_two->'data') d where (d->>'day')::date <= date '2025-06-30')
     is distinct from (public.finance_pnl(date '2025-06-01', date '2025-06-30')->'months'->0->>'expenses_total')::numeric then
    raise exception 'FALLA 21c: los gastos de junio del flujo debían ser los de Resultados';
  end if;
  raise notice '✓ 21c) D119: los gastos del mes en el flujo son los de Resultados (100,00 en junio y en julio, sin perder centavos)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 21d) D119: el saldo proyectado no resta dos veces los gastos. Junio de
--      2025: el ritmo es el neto sin los gastos del restaurante de los
--      últimos 28 días (3 al 30-jun: 51,50 cobrados − 55,00 de compras −
--      2,00 del motorizado = −5,50 → −0,20 al día; antes −10,20 con el
--      arriendo, que «Por pagar» vuelve a restar), y el saldo proyectado =
--      ritmo × 30 + por cobrar − por pagar. Con tres días, el ritmo
--      promedia tres (trend_days).
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_s     jsonb;
  v_r     jsonb;
  v_avg   numeric;
begin
  perform pg_temp.as_user(v_admin);
  v_s := pg_temp.seed_june();
  v_r := public.finance_cashflow(date '2025-06-01', date '2025-06-30');
  select avg((d->>'inflow')::numeric - (d->>'purchases')::numeric - (d->>'drivers')::numeric
             - (d->>'refunds')::numeric - (d->>'payroll')::numeric)
    into v_avg
    from jsonb_array_elements(v_r->'data') d where (d->>'day')::date >= date '2025-06-03';
  if (v_r->>'daily_trend')::numeric is distinct from -0.20 or round(v_avg, 2) is distinct from -0.20
     or (v_r->>'trend_days')::int is distinct from 28 then
    raise exception 'FALLA 21d: el ritmo de junio debía ser −0,20 sin el arriendo, en 28 días: % (% días)',
      v_r->>'daily_trend', v_r->>'trend_days';
  end if;
  if (v_r->>'projected_30')::numeric is distinct from
       round(v_avg * 30 + (v_r->>'receivable')::numeric - (v_r->>'payable_30')::numeric, 2) then
    raise exception 'FALLA 21d: el saldo proyectado (%) debía ser ritmo × 30 + por cobrar − por pagar (% × 30 + % − %)',
      v_r->>'projected_30', v_avg, v_r->>'receivable', v_r->>'payable_30';
  end if;
  v_r := public.finance_cashflow(date '2025-06-10', date '2025-06-12');
  if (v_r->>'trend_days')::int is distinct from 3
     or (v_r->>'daily_trend')::numeric is distinct from round((20 + 20 + 11.50 - 2) / 3.0, 2) then
    raise exception 'FALLA 21d: con tres días el ritmo promedia tres (16,50): % (% días)', v_r->>'daily_trend', v_r->>'trend_days';
  end if;
  raise notice '✓ 21d) D119: el ritmo no lleva los gastos que ya resta «Por pagar» (−0,20 en 28 días; 16,50 en 3)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 21e) D119 (segunda parte; migración 20261104145000): Platos sin IVA, como
--      toda utilidad y todo margen (D72). Con IVA general, el plato de 10,00
--      (receta 2,50) vale 8,70 sin IVA: margen 6,20 (71,3 %), no 7,50. Lo
--      vendido en junio sin IVA es lo de cada línea menos su IVA (17,39 +
--      17,39 + 8,69 = 43,47), y eso más el envío sin su IVA (1,30) son las
--      ventas netas de Resultados (44,77); la contribución, 43,47 − 12,50 =
--      30,97. El precio y el ingreso con IVA siguen en price y revenue.
--      Además, finance_vat_between es la suma por día de
--      finance_sale_tax_lines.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_s     jsonb;
  v_r     jsonb;
  d       jsonb;
  v_net   numeric;
  v_bad   int;
begin
  perform pg_temp.as_user(v_admin);
  update public.legal_entities set regime = 'general'
   where id = (select legal_entity_id from public.branches where id = public.default_branch_id());
  v_s := pg_temp.seed_june();
  v_r := public.finance_dish_margin(date '2025-06-01', date '2025-06-30');
  select x into d from jsonb_array_elements(v_r->'data') x where x->>'id' = v_s->>'dish';
  v_net := (public.finance_pnl(date '2025-06-01', date '2025-06-30')->'months'->0->>'net_sales')::numeric;
  if (d->>'price')::numeric is distinct from 10.00 or (d->>'price_ex_vat')::numeric is distinct from 8.70
     or (d->>'margin')::numeric is distinct from 6.20 or (d->>'margin_pct')::numeric is distinct from 71.3
     or (d->>'revenue')::numeric is distinct from 50.00 or (d->>'revenue_ex_vat')::numeric is distinct from 43.47
     or (d->>'cogs')::numeric is distinct from 12.50 or (d->>'contribution')::numeric is distinct from 30.97 then
    raise exception 'FALLA 21e: el plato sin IVA (8,70; margen 6,20; 71,3 %%; 43,47 vendidos; contribución 30,97): %', d;
  end if;
  if (d->>'revenue_ex_vat')::numeric + (1.50 - pg_temp.vat_of(1.50, 1, date '2025-06-12')) is distinct from v_net
     or v_net is distinct from 44.77 then
    raise exception 'FALLA 21e: lo vendido sin IVA más el envío sin IVA debía ser la venta neta de Resultados (%): %',
      v_net, d->>'revenue_ex_vat';
  end if;
  if (v_r->>'revenue_ex_vat')::numeric is distinct from 43.47 or (v_r->>'revenue')::numeric is distinct from 50.00 then
    raise exception 'FALLA 21e: los totales sin IVA (43,47) y con IVA (50,00): %', v_r - 'data';
  end if;
  select count(*) into v_bad
    from (select day, sum(tax) as tax from public.finance_sale_tax_lines(date '2025-06-01', date '2025-06-30')
           group by day) l
    full join public.finance_vat_between(date '2025-06-01', date '2025-06-30') v on v.day = l.day
   where l.tax is distinct from v.tax;
  if v_bad <> 0 then
    raise exception 'FALLA 21e: finance_vat_between debía ser la suma por día de las líneas (% días distintos)', v_bad;
  end if;
  raise notice '✓ 21e) D119: Platos sin IVA (8,70; margen 6,20; 71,3 %%; contribución 30,97) y lo vendido sin IVA cuadra con Resultados';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 21f) D119 (la verificación del frente, 4-nov): un pedido de 1 plato
--      (costo 2,50) vendido el 30-jun-2025 y sin cobrar se anula hoy con
--      merma, después de una compra que sube el promedio del insumo a 4,00
--      (13,5 kg a 2,50 + 13,5 kg a 5,50). Anular devuelve el insumo al
--      promedio del día y lo saca a merma a ese promedio (order_void_waste).
--      Junio vuelve a 51,50 de ventas y 12,50 de costo, el de lo que sigue
--      vendido; lo que la devolución volvió por encima del costo de la
--      venta (4,00 − 2,50 = 1,50) baja el costo de ventas del mes en curso,
--      que suma la merma de 4,00: el pedido anulado cuesta 2,50 en total, lo
--      que salió del inventario al venderlo. Con la devolución entera en
--      junio, junio quedaba en 11,00; por la fecha del movimiento, en 15,00.
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_month date := date_trunc('month', (now() at time zone 'America/Guayaquil'))::date;
  v_s     jsonb;
  v_o     uuid;
  v_at    timestamptz := '2025-06-30T12:00:00-05:00';
  r       jsonb;
  m       jsonb;
  v_cur0  jsonb;
  v_cur1  jsonb;
begin
  perform pg_temp.as_fresh(v_admin);
  v_s := pg_temp.seed_june();
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             delivery_fee, created_at, stock_consumed)
  values ('CI D119 anulado', 'restaurante', 'preparando', 'pendiente', 'efectivo', 10, 10, 0, v_at,
          jsonb_build_object(v_s->>'item', 1))
  returning id into v_o;
  insert into public.order_items (order_id, menu_item_id, name, quantity, unit_price, subtotal)
  values (v_o, (v_s->>'dish')::uuid, 'CI-H35 plato', 1, 10, 10);
  r := public.inventory_apply((v_s->>'item')::uuid, 'venta', -1, null, v_o, null, null, v_at);
  -- Quedan 13,5 kg a 2,50; la compra de hoy de 13,5 kg a 5,50 sube el promedio a 4,00.
  r := public.register_purchase(jsonb_build_object('item_name', 'CI-H35 cordero', 'inventory_item_id', v_s->>'item',
         'quantity', 13.5, 'unit_price', 5.50, 'unit', 'kg', 'purchased_at', now()), true);
  if r->>'ok' is distinct from 'true'
     or (select avg_cost from public.inventory_items where id = (v_s->>'item')::uuid) is distinct from 4.0000 then
    raise exception 'FALLA 21f (preparación): la compra debía subir el promedio a 4,00: %', r;
  end if;
  m := public.finance_pnl(date '2025-06-01', date '2025-06-30')->'months'->0;
  if (m->>'gross_sales')::numeric is distinct from 61.50 or (m->>'cogs')::numeric is distinct from 15.00 then
    raise exception 'FALLA 21f: vendido, junio debía tener 61,50 de ventas y 15,00 de costo: %', m;
  end if;
  v_cur0 := public.finance_pnl(v_month, v_today)->'months'->0;
  r := public.void_order(jsonb_build_object('order_id', v_o, 'reason_code', 'customer_left'));
  if r->>'ok' is distinct from 'true' or r->>'waste' is distinct from 'true'
     or not exists (select 1 from public.inventory_movements
                     where order_id = v_o and kind = 'devolucion' and unit_cost = 4.0000 and total_cost = 4.0000)
     or not exists (select 1 from public.inventory_movements
                     where order_id = v_o and kind = 'merma' and total_cost = -4.0000) then
    raise exception 'FALLA 21f: anular debía devolver el insumo al promedio del día (4,00) y sacarlo a merma: %', r;
  end if;
  m := public.finance_pnl(date '2025-06-01', date '2025-06-30')->'months'->0;
  v_cur1 := public.finance_pnl(v_month, v_today)->'months'->0;
  if (m->>'gross_sales')::numeric is distinct from 51.50 or (m->>'cogs')::numeric is distinct from 12.50 then
    raise exception 'FALLA 21f: anulado, junio debía quedar con 51,50 de ventas y 12,50 de costo (el de lo que sigue vendido): %', m;
  end if;
  if (v_cur1->>'cogs')::numeric - (v_cur0->>'cogs')::numeric is distinct from -1.50
     or (v_cur1->>'waste')::numeric - (v_cur0->>'waste')::numeric is distinct from 4.00 then
    raise exception 'FALLA 21f: el mes en curso debía bajar 1,50 de costo de ventas y sumar 4,00 de merma: costo % → %, merma % → %',
      v_cur0->>'cogs', v_cur1->>'cogs', v_cur0->>'waste', v_cur1->>'waste';
  end if;
  raise notice '✓ 21f) D119: anulado con merma tras subir el promedio, junio queda con el costo de lo vendido (12,50) y la diferencia (1,50) va al mes de la anulación';
end $$;
rollback;
