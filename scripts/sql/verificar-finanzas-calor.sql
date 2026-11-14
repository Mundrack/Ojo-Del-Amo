-- =====================================================================
-- «Cuándo vendo»: el mapa de calor de ventas de Finanzas (D49; pedido 5b
-- del dueño); migración 20261030010000 · pruebas como postgres (CI). Cada
-- bloque va en una transacción que se deshace. Junio y julio de 2025, sin
-- datos de la base (el mismo mes limpio de verificar-finanzas.sql; la
-- suite lo comprueba antes de sembrar):
--
--   o1  restaurante 22,00 con 2,00 de servicio, martes 10-jun 12:30 (en el local)
--   o2  restaurante 22,00 con 2,00 de servicio, martes 10-jun 12:45 (web)
--   o3  domicilio 11,50 (1,50 de envío), viernes 13-jun 23:30 de Quito: en
--       UTC ya es el sábado 14 a las 04:30, y cae fuera del horario 12–22
--   o4  reserva de 30,00 creada el sábado 28-jun para el jueves 3-jul 20:00
--   o5  restaurante 100,00 cancelado, miércoles 11-jun
--
-- 1) Las celdas: martes 12 h = 40,00 en 2 pedidos (ticket 20,00; el martes
--    cae 4 veces en junio: 10,00 por semana); viernes 23 h = 11,50 (2,88 por
--    semana), aunque esté fuera del horario; la reserva solo en julio (jueves
--    20 h); la cancelada nunca. La suma de las celdas es la de daily_points
--    del rango (51,50 y 3 pedidos; en julio, 30,00), y junio tiene 5 domingos
--    y 5 lunes.
-- 2) Los filtros (tipo, canal de orders.channel, sucursal: una segunda del
--    negocio con 15,00 solo sale con su filtro, una planificada no sale en la
--    lista y la de otro negocio no vale) y lo que se rechaza con invalid_input
--    y su mensaje (fechas, orden, 400 días contando los dos extremos, claves y
--    valores desconocidos, filtros que no son un objeto).
-- 3) El eje de horas sale de business_hours: sin los días cerrados, un
--    cierre pasada la medianoche llega a las 23 y sin horario es el día
--    entero.
-- 4) Quién: el dueño y finance.view (Contabilidad) ven la misma cifra; un
--    empleado, quien solo administra gastos (que daily_points sí deja pasar),
--    un cliente y sin sesión reciben forbidden; anon no la ejecuta.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1')::text, true);
$$;
create or replace function pg_temp.no_user() returns void language sql as $$
  select set_config('request.jwt.claims', '', true);
$$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'd49-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una persona del personal con un rol del sistema (como verificar-finanzas.sql).
create or replace function pg_temp.mk_member(p_system_key text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'd49-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, cedula, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'CI calor', '99' || lpad((floor(random() * 100000000))::text, 8, '0'),
          'd49-' || v_id || '@ci.test', 'active', false);
  insert into public.staff_roles (user_id, role_id)
  values (v_id, (select id from public.roles where system_key = p_system_key limit 1));
  return v_id;
end $$;
-- Una persona del personal con esos permisos en todas las sucursales
-- (como verificar-produccion-posible.sql).
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'd49-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'CI calor', 'd49-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('CI calor ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  select v_id, v_role, b.id from public.branches b where b.tenant_id = public.current_tenant_id();
  return v_id;
end $$;
create or replace function pg_temp.mk_client() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'd49-cliente-' || v_id || '@ci.test');
  return v_id;
end $$;
-- Un pedido de prueba (sin cobrar: no pasa por la caja ni por la factura).
create or replace function pg_temp.sale(p_type text, p_total numeric, p_service numeric, p_fee numeric,
                                        p_at timestamptz, p_channel text,
                                        p_status text default 'entregado',
                                        p_reservation timestamptz default null,
                                        p_branch uuid default null)
returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method,
                             subtotal, service_charge, total, delivery_fee, address,
                             created_at, reservation_at, channel, branch_id)
  values ('CI D49', p_type::public.order_type, p_status::public.order_status, 'pendiente', 'efectivo',
          p_total - p_service - p_fee, p_service, p_total, p_fee,
          case when p_type = 'domicilio' then 'CI' end,
          p_at, p_reservation, p_channel, coalesce(p_branch, public.default_branch_id()))
  returning id into v;
  return v;
end $$;
-- El escenario de junio de 2025 (o1 a o5 de la cabecera).
create or replace function pg_temp.seed() returns void language plpgsql as $$
declare v_dp numeric;
begin
  perform pg_temp.as_user(pg_temp.mk_admin());
  select coalesce(sum(revenue), 0) + coalesce(sum(orders_count), 0) into v_dp
    from public.daily_points(date '2025-06-01', date '2025-07-31');
  if v_dp <> 0 then
    raise exception 'PRECONDICIÓN: junio y julio de 2025 deben estar sin ventas en esta base (hay %)', v_dp;
  end if;
  perform pg_temp.sale('restaurante', 22.00, 2.00, 0, '2025-06-10T12:30:00-05:00', 'dine_in');
  perform pg_temp.sale('restaurante', 22.00, 2.00, 0, '2025-06-10T12:45:00-05:00', 'web');
  perform pg_temp.sale('domicilio', 11.50, 0, 1.50, '2025-06-13T23:30:00-05:00', 'delivery');
  perform pg_temp.sale('reserva', 30.00, 0, 0, '2025-06-28T12:00:00-05:00', 'web', 'nueva',
                       '2025-07-03T20:00:00-05:00');
  perform pg_temp.sale('restaurante', 100.00, 0, 0, '2025-06-11T13:00:00-05:00', 'dine_in', 'cancelada');
end $$;
-- El horario del negocio: 12–22 todos los días, el lunes 18–22.
create or replace function pg_temp.hours_12_22() returns void language plpgsql as $$
begin
  delete from public.business_hours where tenant_id = public.current_tenant_id();
  insert into public.business_hours (tenant_id, weekday, opens_at, closes_at, closed)
  select public.current_tenant_id(), d,
         case when d = 1 then time '18:00' else time '12:00' end, time '22:00', false
    from generate_series(0, 6) d;
end $$;
-- La celda de un día de la semana y una hora, o null.
create or replace function pg_temp.cell(r jsonb, p_weekday int, p_hour int) returns jsonb language sql as $$
  select c from jsonb_array_elements(r->'cells') c
   where (c->>'weekday')::int = p_weekday and (c->>'hour')::int = p_hour;
$$;
create or replace function pg_temp.cells_sum(r jsonb) returns numeric language sql as $$
  select coalesce(sum((c->>'revenue')::numeric), 0) from jsonb_array_elements(r->'cells') c;
$$;
create or replace function pg_temp.dp_revenue(p_from date, p_to date) returns numeric language sql as $$
  select coalesce(sum(revenue), 0) from public.daily_points(p_from, p_to);
$$;
create or replace function pg_temp.dp_orders(p_from date, p_to date) returns integer language sql as $$
  select coalesce(sum(orders_count), 0)::int from public.daily_points(p_from, p_to);
$$;
-- El rechazo esperado: invalid_input con ese mensaje.
create or replace function pg_temp.rejects(r jsonb, p_message text) returns boolean language sql as $$
  select r->>'ok' = 'false' and r->>'error' = 'invalid_input' and r->>'message' like p_message
         and not r ? 'cells';
$$;

-- ---------------------------------------------------------------------
-- 1) Las celdas, la hora de Quito, la reserva y la invariante con daily_points
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r  jsonb;
  c  jsonb;
  jl jsonb;
begin
  perform pg_temp.hours_12_22();
  perform pg_temp.seed();
  r := public.finance_sales_heatmap('2025-06-01', '2025-06-30');
  if r->>'ok' <> 'true' or (r->>'days')::int <> 30 or r->>'from' <> '2025-06-01' or r->>'to' <> '2025-06-30' then
    raise exception 'FALLA 1a: la respuesta de junio: %', r;
  end if;
  c := pg_temp.cell(r, 2, 12);
  if c is null or (c->>'revenue')::numeric <> 40.00 or (c->>'orders')::int <> 2
     or (c->>'avg_ticket')::numeric <> 20.00 or (c->>'weeks')::int <> 4
     or (c->>'per_week')::numeric <> 10.00 then
    raise exception 'FALLA 1b: martes 12 h debía ser 40,00 en 2 pedidos (sin el 10 %%), 4 martes, 10,00 por semana: %', c;
  end if;
  -- 23:30 de Quito del viernes; en UTC ya es el sábado 14 a las 04:30.
  c := pg_temp.cell(r, 5, 23);
  if c is null or (c->>'revenue')::numeric <> 11.50 or (c->>'orders')::int <> 1
     or (c->>'avg_ticket')::numeric <> 11.50 or (c->>'weeks')::int <> 4
     or (c->>'per_week')::numeric <> 2.88 or pg_temp.cell(r, 6, 4) is not null then
    raise exception 'FALLA 1c: viernes 23 h de Quito debía ser 11,50 (2,88 por semana), nunca sábado 4 h: %', r->'cells';
  end if;
  -- Solo esas dos celdas: ni la reserva (es de julio) ni la cancelada.
  if jsonb_array_length(r->'cells') <> 2 then
    raise exception 'FALLA 1d: junio debía tener solo dos celdas (sin la reserva ni la cancelada): %', r->'cells';
  end if;
  -- La invariante: la suma de las celdas es la de daily_points (la cifra del Resumen y del Diario).
  if (r->>'total_revenue')::numeric <> pg_temp.dp_revenue('2025-06-01', '2025-06-30')
     or (r->>'total_orders')::int <> pg_temp.dp_orders('2025-06-01', '2025-06-30')
     or pg_temp.cells_sum(r) <> (r->>'total_revenue')::numeric
     or (r->>'total_revenue')::numeric <> 51.50 or (r->>'total_orders')::int <> 3 then
    raise exception 'FALLA 1e: la suma de las celdas (%, %) debía ser la de daily_points (%, %): 51,50 y 3',
      r->>'total_revenue', r->>'total_orders',
      pg_temp.dp_revenue('2025-06-01', '2025-06-30'), pg_temp.dp_orders('2025-06-01', '2025-06-30');
  end if;
  -- Junio de 2025 empieza en domingo: 5 domingos y 5 lunes, los demás 4.
  if r->'weekdays' <> '[{"weekday":0,"weeks":5},{"weekday":1,"weeks":5},{"weekday":2,"weeks":4},{"weekday":3,"weeks":4},{"weekday":4,"weeks":4},{"weekday":5,"weeks":4},{"weekday":6,"weeks":4}]'::jsonb then
    raise exception 'FALLA 1f: los días de la semana de junio: %', r->'weekdays';
  end if;
  -- El eje sugerido es el horario (12–22) y la venta de las 23 h sale igual.
  if r->'hours' <> '{"from":12,"to":22,"source":"business_hours"}'::jsonb then
    raise exception 'FALLA 1g: el eje de horas debía ser el horario 12–22: %', r->'hours';
  end if;
  -- Julio: la reserva cuenta a la hora reservada (F-211), jueves 20 h; julio de 2025 tiene 5 jueves.
  jl := public.finance_sales_heatmap('2025-07-01', '2025-07-31', '{}'::jsonb);
  c := pg_temp.cell(jl, 4, 20);
  if c is null or (c->>'revenue')::numeric <> 30.00 or (c->>'orders')::int <> 1
     or (c->>'weeks')::int <> 5 or (c->>'per_week')::numeric <> 6.00
     or jsonb_array_length(jl->'cells') <> 1
     or (jl->>'total_revenue')::numeric <> pg_temp.dp_revenue('2025-07-01', '2025-07-31')
     or (jl->>'total_orders')::int <> pg_temp.dp_orders('2025-07-01', '2025-07-31') then
    raise exception 'FALLA 1h: la reserva debía contar el jueves 3 de julio a las 20 h (30,00): %', jl;
  end if;
  -- Los dos meses juntos, también con la invariante; p_filters null es «sin filtros».
  r := public.finance_sales_heatmap('2025-06-01', '2025-07-31', null);
  if r->>'ok' <> 'true' or (r->>'total_revenue')::numeric <> 81.50
     or (r->>'total_revenue')::numeric <> pg_temp.dp_revenue('2025-06-01', '2025-07-31')
     or pg_temp.cells_sum(r) <> 81.50 then
    raise exception 'FALLA 1i: junio y julio juntos debían sumar 81,50 como daily_points: %', r;
  end if;
  raise notice 'OK 1: martes 12 h 40,00 (2 pedidos, 10,00 por semana); viernes 23 h de Quito 11,50 fuera del horario; la reserva el jueves 3-jul 20 h; Σ celdas = daily_points (51,50 y 81,50)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Los filtros y lo que se rechaza
-- ---------------------------------------------------------------------
begin;
do $$
declare
  r       jsonb;
  v_north uuid;
  v_other uuid;
  v_le    uuid;
begin
  perform pg_temp.seed();
  -- Tipo de pedido.
  r := public.finance_sales_heatmap('2025-06-01', '2025-06-30', '{"order_type":"domicilio"}');
  if r->>'ok' <> 'true' or (r->>'total_revenue')::numeric <> 11.50 or jsonb_array_length(r->'cells') <> 1
     or pg_temp.cell(r, 5, 23) is null then
    raise exception 'FALLA 2a: a domicilio debía ser solo 11,50: %', r;
  end if;
  -- Canal: la columna orders.channel de G02 (no la regla de Marketing).
  r := public.finance_sales_heatmap('2025-06-01', '2025-06-30', '{"channel":"web"}');
  if (r->>'total_revenue')::numeric <> 20.00 or (pg_temp.cell(r, 2, 12)->>'orders')::int <> 1 then
    raise exception 'FALLA 2b: por la web debía ser 20,00 en un pedido: %', r;
  end if;
  r := public.finance_sales_heatmap('2025-06-01', '2025-06-30', '{"channel":"dine_in"}');
  if (r->>'total_revenue')::numeric <> 20.00 then
    raise exception 'FALLA 2c: en el local debía ser 20,00 (sin la cancelada): %', r;
  end if;
  r := public.finance_sales_heatmap('2025-06-01', '2025-06-30', '{"order_type":"restaurante","channel":"delivery"}');
  if r->>'ok' <> 'true' or jsonb_array_length(r->'cells') <> 0 or (r->>'total_revenue')::numeric <> 0 then
    raise exception 'FALLA 2d: restaurante por el canal de domicilio no tiene ventas: %', r;
  end if;
  -- Sucursal: una segunda del negocio con una venta de 15,00 (martes 17-jun
  -- 13:10); una planificada no sale en la lista; la de otro negocio no vale.
  select legal_entity_id into v_le from public.branches where id = public.default_branch_id();
  insert into public.branches (legal_entity_id, name) values (v_le, 'CI D49 Norte')
  returning id into v_north;
  insert into public.branches (legal_entity_id, name, status) values (v_le, 'CI D49 Plan', 'planned');
  perform pg_temp.sale('restaurante', 15.00, 0, 0, '2025-06-17T13:10:00-05:00', 'dine_in',
                       'entregado', null, v_north);
  r := public.finance_sales_heatmap('2025-06-01', '2025-06-30',
         jsonb_build_object('branch_id', public.default_branch_id()));
  if (r->>'total_revenue')::numeric <> 51.50 or pg_temp.cell(r, 2, 13) is not null then
    raise exception 'FALLA 2e: la sucursal predeterminada debía tener 51,50 (sin la del Norte): %', r;
  end if;
  r := public.finance_sales_heatmap('2025-06-01', '2025-06-30', jsonb_build_object('branch_id', v_north));
  if (r->>'total_revenue')::numeric <> 15.00 or jsonb_array_length(r->'cells') <> 1
     or (pg_temp.cell(r, 2, 13)->>'revenue')::numeric <> 15.00 then
    raise exception 'FALLA 2f: la sucursal del Norte debía tener solo sus 15,00: %', r;
  end if;
  r := public.finance_sales_heatmap('2025-06-01', '2025-06-30');
  if (r->>'total_revenue')::numeric <> 66.50
     or (r->>'total_revenue')::numeric <> pg_temp.dp_revenue('2025-06-01', '2025-06-30')
     or jsonb_array_length(r->'branches') <> 2
     or r->'branches'->0->>'id' <> public.default_branch_id()::text
     or r->'branches'->1->>'id' <> v_north::text then
    raise exception 'FALLA 2g: sin filtro, las dos sucursales (66,50 como daily_points) y la lista sin la planificada: %', r;
  end if;
  insert into public.tenants (slug, name) values ('ci-d49-otro', 'CI D49 otro negocio') returning id into v_other;
  insert into public.branches (tenant_id, legal_entity_id, name) values (v_other, v_le, 'CI D49 ajena')
  returning id into v_other;
  -- Lo que se rechaza, con su mensaje.
  if not pg_temp.rejects(public.finance_sales_heatmap('2025-06-01', '2025-06-30',
           jsonb_build_object('branch_id', v_other)), 'La sucursal no es válida.')
     or not pg_temp.rejects(public.finance_sales_heatmap('2025-06-01', '2025-06-30',
           jsonb_build_object('branch_id', gen_random_uuid())), 'La sucursal no es válida.')
     or not pg_temp.rejects(public.finance_sales_heatmap('2025-06-01', '2025-06-30', '{"branch_id":"x"}'),
           'La sucursal no es válida.')
     or not pg_temp.rejects(public.finance_sales_heatmap('2025-06-01', '2025-06-30', '{"zone":"x"}'),
           'Filtro desconocido: zone')
     or not pg_temp.rejects(public.finance_sales_heatmap('2025-06-01', '2025-06-30', '{"order_type":"x"}'),
           'El tipo de pedido no es válido.')
     or not pg_temp.rejects(public.finance_sales_heatmap('2025-06-01', '2025-06-30', '{"channel":"local"}'),
           'El canal no es válido.')
     or not pg_temp.rejects(public.finance_sales_heatmap('2025-06-01', '2025-06-30', '[]'),
           'Los filtros no tienen el formato esperado.')
     or not pg_temp.rejects(public.finance_sales_heatmap('2025-06-01', '2025-06-30', 'null'),
           'Los filtros no tienen el formato esperado.')
     or not pg_temp.rejects(public.finance_sales_heatmap('2025-13-01', '2025-06-30'),
           'Las fechas deben tener el formato AAAA-MM-DD.')
     or not pg_temp.rejects(public.finance_sales_heatmap('2025-6-1', '2025-06-30'),
           'Las fechas deben tener el formato AAAA-MM-DD.')
     or not pg_temp.rejects(public.finance_sales_heatmap(null, '2025-06-30'),
           'Las fechas deben tener el formato AAAA-MM-DD.')
     or not pg_temp.rejects(public.finance_sales_heatmap('2025-06-30', '2025-06-01'),
           'La fecha final no puede ser anterior a la inicial.')
     or not pg_temp.rejects(public.finance_sales_heatmap('2025-01-01', (date '2025-01-01' + 400)::text),
           'El rango no puede pasar de 400 días.') then
    raise exception 'FALLA 2h: un filtro, una fecha o un rango inválido debía responder invalid_input con su mensaje';
  end if;
  -- 400 días contando los dos extremos sí (como parseDateRange y MAX_RANGE_DAYS).
  r := public.finance_sales_heatmap('2025-01-01', (date '2025-01-01' + 399)::text);
  if r->>'ok' <> 'true' or (r->>'days')::int <> 400
     or (r->>'total_revenue')::numeric <> pg_temp.dp_revenue(date '2025-01-01', date '2025-01-01' + 399)
     or (r->>'total_revenue')::numeric < 81.50 then
    raise exception 'FALLA 2i: 400 días debían pasar (y sumar lo de daily_points, con los 81,50 de junio y julio): %', r - 'cells';
  end if;
  raise notice 'OK 2: tipo 11,50; web 20,00; local 20,00; la sucursal predeterminada 51,50 y la del Norte 15,00 (sin la planificada en la lista); 14 rechazos con su mensaje; 400 días sí, 401 no';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) El eje de horas del horario del negocio
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  h jsonb;
begin
  perform pg_temp.as_user(v_admin);
  perform pg_temp.hours_12_22();
  h := public.finance_sales_heatmap('2025-06-01', '2025-06-30')->'hours';
  if h <> '{"from":12,"to":22,"source":"business_hours"}'::jsonb then
    raise exception 'FALLA 3a: 12–22 (el lunes 18–22): %', h;
  end if;
  -- El viernes cierra pasada la medianoche: el eje llega a las 23.
  update public.business_hours set opens_at = '18:00', closes_at = '01:00'
   where tenant_id = public.current_tenant_id() and weekday = 5;
  h := public.finance_sales_heatmap('2025-06-01', '2025-06-30')->'hours';
  if (h->>'from')::int <> 12 or (h->>'to')::int <> 23 then
    raise exception 'FALLA 3b: un cierre a la 01:00 lleva el eje a las 23: %', h;
  end if;
  -- Un día cerrado no cuenta aunque guarde una hora de apertura.
  update public.business_hours set opens_at = '08:00', closes_at = '23:00', closed = true
   where tenant_id = public.current_tenant_id() and weekday = 3;
  h := public.finance_sales_heatmap('2025-06-01', '2025-06-30')->'hours';
  if (h->>'from')::int <> 12 then
    raise exception 'FALLA 3c: el miércoles cerrado no baja el eje a las 8: %', h;
  end if;
  -- Todos cerrados, o sin horario: el día entero.
  update public.business_hours set closed = true where tenant_id = public.current_tenant_id();
  h := public.finance_sales_heatmap('2025-06-01', '2025-06-30')->'hours';
  if h <> '{"from":0,"to":23,"source":"default"}'::jsonb then
    raise exception 'FALLA 3d: con todo cerrado, 0–23: %', h;
  end if;
  delete from public.business_hours where tenant_id = public.current_tenant_id();
  h := public.finance_sales_heatmap('2025-06-01', '2025-06-30')->'hours';
  if h <> '{"from":0,"to":23,"source":"default"}'::jsonb then
    raise exception 'FALLA 3e: sin horario, 0–23: %', h;
  end if;
  raise notice 'OK 3: el eje 12–22 del horario; 23 si cierra pasada la medianoche; sin días cerrados; sin horario, 0–23';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Quién lo lee
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner jsonb;
  r       jsonb;
begin
  perform pg_temp.seed();
  perform pg_temp.as_user(pg_temp.mk_admin());
  v_owner := public.finance_sales_heatmap('2025-06-01', '2025-06-30');
  if v_owner->>'ok' <> 'true' or (v_owner->>'total_revenue')::numeric <> 51.50 then
    raise exception 'FALLA 4a: el dueño lee el mapa: %', v_owner;
  end if;
  -- Contabilidad tiene finance.view (DR34): la misma cifra que el dueño.
  perform pg_temp.as_user(pg_temp.mk_member('accounting'));
  r := public.finance_sales_heatmap('2025-06-01', '2025-06-30');
  if r is distinct from v_owner then
    raise exception 'FALLA 4b: con finance.view, la misma respuesta que el dueño: % / %', r, v_owner;
  end if;
  perform pg_temp.as_user(pg_temp.mk_staff(array['finance.view']));
  r := public.finance_sales_heatmap('2025-06-01', '2025-06-30');
  if r is distinct from v_owner then
    raise exception 'FALLA 4c: un rol propio con finance.view, la misma respuesta: %', r;
  end if;
  -- Sin finance.view: forbidden y ninguna cifra (también quien administra los
  -- gastos, a quien daily_points sí deja pasar).
  perform pg_temp.as_user(pg_temp.mk_member('employee'));
  r := public.finance_sales_heatmap('2025-06-01', '2025-06-30');
  if r->>'ok' <> 'false' or r->>'error' <> 'forbidden' or r ? 'cells' then
    raise exception 'FALLA 4d: un empleado sin finance.view, forbidden: %', r;
  end if;
  perform pg_temp.as_user(pg_temp.mk_staff(array['expenses.manage']));
  r := public.finance_sales_heatmap('2025-06-01', '2025-06-30');
  if r->>'ok' <> 'false' or r->>'error' <> 'forbidden' or r ? 'cells' then
    raise exception 'FALLA 4e: quien solo administra los gastos, forbidden: %', r;
  end if;
  perform pg_temp.as_user(pg_temp.mk_client());
  r := public.finance_sales_heatmap('2025-06-01', '2025-06-30');
  if r->>'ok' <> 'false' or r->>'error' <> 'forbidden' or r ? 'cells' then
    raise exception 'FALLA 4f: un cliente, forbidden: %', r;
  end if;
  perform pg_temp.no_user();
  r := public.finance_sales_heatmap('2025-06-01', '2025-06-30');
  if r->>'ok' <> 'false' or r->>'error' <> 'forbidden' or r ? 'cells' then
    raise exception 'FALLA 4g: sin sesión, forbidden: %', r;
  end if;
  -- La guardia va antes de validar: un rango inválido sin permiso también es forbidden.
  perform pg_temp.as_user(pg_temp.mk_member('employee'));
  if public.finance_sales_heatmap('x', 'y', '[]')->>'error' <> 'forbidden' then
    raise exception 'FALLA 4h: sin permiso, forbidden antes de validar';
  end if;
  -- Por la API: authenticated sí; anon y public no. SECURITY DEFINER con search_path fijo.
  if not has_function_privilege('authenticated', 'public.finance_sales_heatmap(text,text,jsonb)', 'execute')
     or has_function_privilege('anon', 'public.finance_sales_heatmap(text,text,jsonb)', 'execute')
     or exists (select 1 from pg_proc p, aclexplode(p.proacl) a
                 where p.oid = 'public.finance_sales_heatmap(text,text,jsonb)'::regprocedure
                   and a.grantee = 0 and a.privilege_type = 'EXECUTE')
     or not exists (select 1 from pg_proc p
                     where p.oid = 'public.finance_sales_heatmap(text,text,jsonb)'::regprocedure
                       and p.prosecdef and p.proconfig @> array['search_path=public']) then
    raise exception 'FALLA 4i: los permisos de la función no son los esperados';
  end if;
  raise notice 'OK 4: el dueño y finance.view ven lo mismo; empleado, gastos, cliente y sin sesión, forbidden; anon no la ejecuta';
end $$;
rollback;
