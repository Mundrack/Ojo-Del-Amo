-- =====================================================================
-- D51 · Por la API a un pedido solo se le cambia el estado (F-264, F-265,
-- F-276 y la parte de F-241 que es un PATCH; migración 20261029110000) ·
-- pruebas como postgres (CI y npm run ci:local). Cada bloque va en una
-- transacción que se deshace.
--
-- Las sesiones son claims simulados (request.jwt.claims) bajo
-- `set local role authenticated`, como un PATCH de PostgREST; el público,
-- `set local role anon` sin claims.
--
-- 1) F-264: ni el dueño ni la caja pasan un pedido cobrado a otro turno
--    (tampoco a uno cerrado): 42501 y lo esperado de los dos turnos no
--    cambia.
-- 2) F-241, F-264: ni el dueño ni la caja cambian por la API el cliente,
--    el nombre, el permiso de salud, las alergias, los consentimientos, la
--    marca de anonimizado, el cliente frecuente, la sucursal, el tipo, el
--    canal, la captura y su plazo, la fecha de la reserva, las notas, quién
--    lo registró, `created_at` ni `state_changed_at`, tampoco junto con el
--    estado: 42501 «permission denied for table orders» y la fila no cambia.
-- 3) La cocina sigue: la caja y el dueño cambian el estado con la
--    precondición de la tarjeta (`.eq("status", from)`), el disparador deja
--    su evento con quién lo hizo, y con la precondición vieja no cambia nada.
-- 4) F-265, primer camino: la caja no apaga `stock_deferred` de una reserva
--    (42501) y, al empezarla, el stock baja.
-- 5) F-265, segundo camino: una reserva con insumos por descontar no nace en
--    la cocina desde la API. `create_order` de la caja con «entregado» no la
--    crea ni mueve el stock (responde internal_error: atrapa el error del
--    disparador); el disparador, con claims, rechaza con su mensaje; sin
--    claims (una semilla, la restauración) no la mira. Siguen: la reserva
--    sin insumos por descontar en «entregado», la reserva «nueva» y un
--    pedido para llevar que nace en la cocina.
-- 6) Los privilegios: `anon`, ninguno sobre `orders`; `authenticated` lee y
--    solo cambia `status`; nadie escribe `order_events` por la API (F-276),
--    y el personal la sigue leyendo (su policy).
-- 7) Las RPC SECURITY DEFINER siguen escribiendo: el público crea con
--    `create_order`, liga la captura con `attach_order_receipt` y sigue su
--    pedido con `track_orders_v2`; el dueño cobra con `confirm_payment`.
-- 8) D52 (F-263, migración 20261030110000): por la API la cocina avanza solo
--    al paso siguiente de su tipo. `order_kitchen_next` da la tabla de la
--    tarjeta (24 celdas) y la ejecuta authenticated (no anon). Para la caja y
--    el dueño, los 4 tipos × 5 estados × 4 destinos: el paso siguiente pasa
--    y deja su evento; volver a «Nueva» y volver a la cocina siguen con su
--    42501; lo demás da P0001 con su texto y el pedido no cambia. Un PATCH
--    sin cambio de estado pasa, las RPC (`reopen_order`,
--    `close_not_picked_up`) y deshacer una cancelación siguen; un «No
--    retirado» ya no vuelve a «Lista para retirar» por PATCH (sonda
--    ordenes-estados-concurrencia-1 §2b).
-- 9) D95 (F-267, la misma migración): la caja crea una mesa en la cocina y
--    otra pantalla le agrega un plato; la revisión de los platos sube, y el
--    PATCH a «Entregada» con la revisión que vio la pantalla vieja no cambia
--    nada (con la nueva, sí, y el paso no la sube). Cobrar no la sube. Un
--    rehacer, un cambio de cantidad y pasar una línea a otro pedido la suben
--    (la última, en los dos), sin evento ni cambio de `state_changed_at`; lo
--    que es solo dinero de la línea y una escritura sin cambios, no. Nadie la
--    escribe por la API, el disparador no se ejecuta por la API y borrar un
--    pedido con sus líneas sigue (la cascada no la toca).
--
-- Sin la migración de D51 falla en 1, 2, 4, 5 y 6 (cada bloque por
-- separado); sin la de D52 y D95, en 8 y 9.
-- =====================================================================
\set ON_ERROR_STOP on

-- D123 (docs/09): el público pide solo dentro del horario, y esta suite corre
-- a cualquier hora. Lo que prueba no es el horario (eso es
-- verificar-horario-de-pedidos.sql): cada bloque que crea pedidos o reservas
-- de la web abre el local todo el día (00:00 a 00:00) dentro de su
-- transacción, que se deshace.
create or replace function pg_temp.open_all_day() returns void language sql as $$
  update public.business_hours set opens_at = '00:00', closes_at = '00:00', closed = false
   where tenant_id = public.current_tenant_id();
  delete from public.app_settings where key = 'closed_on_holidays';
  -- D125: ni la decisión de un feriado (la base nueva no trae ninguna).
  delete from public.business_hours_exceptions where tenant_id = public.current_tenant_id();
$$;

-- Claims de una sesión (aal2 por si la base exige MFA al dueño).
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
-- Sin sesión: lo que se siembra no lleva autor y el guardián de nacimiento no lo mira.
create or replace function pg_temp.nobody() returns void language sql as $$
  select set_config('request.jwt.claims', '', true);
$$;
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'columnas-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Personal con solo esos permisos en la sucursal principal.
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'columnas-staff-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal', 'columnas-staff-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, v_role, (select id from public.branches where is_default));
  return v_id;
end $$;
-- La caja de las pruebas: ve, registra, cambia el estado y cobra.
create or replace function pg_temp.mk_cashier() returns uuid language sql as $$
  select pg_temp.mk_staff(array['orders.view', 'orders.create', 'orders.update_status',
                                'payments.confirm', 'cash.operate']);
$$;
-- Un plato activo de una categoría que se vende sola (no «Agrégale» ni solo
-- de reservas), con una receta de prueba: 1 de un insumo con 10 en stock.
create or replace function pg_temp.dish() returns jsonb language plpgsql as $$
declare v_dish uuid; v_item uuid;
begin
  insert into public.menu_items (name, category, price, is_active)
  values ('PRUEBA plato columnas',
          (select key from public.menu_categories where not is_addon and not reservation_only
            order by sort_order, key limit 1),
          6.00, true)
  returning id into v_dish;
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA insumo columnas', 'kg', 10, 2)
  returning id into v_item;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_item, 1);
  return jsonb_build_object('dish', v_dish, 'item', v_item);
end $$;
create or replace function pg_temp.stock(p_item text) returns numeric language sql as $$
  select quantity from public.inventory_items where id = p_item::uuid;
$$;
-- Una reserva del panel para dentro de 10 días, con p_qty del plato, como quien llama.
create or replace function pg_temp.reserve(p_dish text, p_qty int, p_extra jsonb default '{}') returns jsonb
language sql as $$
  select public.create_order(
    jsonb_build_object('customer_name', 'PRUEBA columnas reserva', 'order_type', 'reserva',
      'payment_method', 'transferencia', 'reservation_at', now() + interval '10 days', 'people_count', 2)
      || p_extra,
    case when p_dish is null then '[]'::jsonb
         else jsonb_build_array(jsonb_build_object('menu_item_id', p_dish, 'quantity', p_qty)) end);
$$;
-- Un turno de la caja principal de la sucursal principal (abierto o cerrado).
create or replace function pg_temp.shift(p_user uuid, p_open boolean) returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opening_float, status,
                                    expected_cash, counted_cash, closed_at, closed_by)
  select r.id, b.id, p_user, 10,
         case when p_open then 'open' else 'closed' end,
         case when p_open then null else 0 end, case when p_open then null else 0 end,
         case when p_open then null else now() end, case when p_open then null else p_user end
    from public.branches b join public.cash_registers r on r.branch_id = b.id and r.kind = 'pos'
   where b.is_default
   order by r.created_at limit 1
  returning id into v_id;
  return v_id;
end $$;
-- Un pedido de prueba sembrado sin sesión (sin cobrar, salvo p_shift: cobrado en efectivo en ese turno).
create or replace function pg_temp.seed_order(p_method text, p_shift uuid default null) returns uuid
language plpgsql as $$
declare v_id uuid;
begin
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status,
                             subtotal, total, branch_id, cash_session_id)
  values ('PRUEBA columnas', 'para_llevar', p_method::public.payment_method,
          case when p_shift is null then 'pendiente' else 'pagada' end::public.payment_status, 'nueva',
          7, 7, public.default_branch_id(), p_shift)
  returning id into v_id;
  return v_id;
end $$;
-- Una URL de captura con la forma del bucket, con su archivo recién subido.
create or replace function pg_temp.receipt() returns text language plpgsql as $$
declare v_path text := to_char(now(), 'YYYY-MM-DD') || '/' || replace(gen_random_uuid()::text, '-', '') || '.png';
begin
  insert into storage.objects (bucket_id, name, created_at) values ('payment-receipts', v_path, now());
  return public.app_storage_host() || '/storage/v1/object/public/payment-receipts/' || v_path;
end $$;

-- ---------------------------------------------------------------------
-- 1) F-264: el cobro no cambia de turno por la API
-- ---------------------------------------------------------------------
begin;
create temp table t_s1 (owner uuid, cashier uuid, ord uuid, open_shift uuid, closed_shift uuid);
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_cashier uuid := pg_temp.mk_cashier();
  v_open    uuid;
begin
  perform pg_temp.nobody();
  v_open := pg_temp.shift(v_cashier, true);
  insert into t_s1 values (v_owner, v_cashier, pg_temp.seed_order('efectivo', v_open), v_open,
                           pg_temp.shift(v_owner, false));
end $$;
do $$
declare
  t        record;
  v_who    text;
  v_msg    text;
  v_open   numeric;
  v_closed numeric;
begin
  select * into t from t_s1;
  v_open := public.cash_expected(t.open_shift);
  v_closed := public.cash_expected(t.closed_shift);
  foreach v_who in array array['el dueño', 'la caja'] loop
    perform pg_temp.as_user(case when v_who = 'el dueño' then t.owner else t.cashier end);
    set local role authenticated;
    begin
      update public.orders set cash_session_id = t.closed_shift where id = t.ord;
      raise exception 'FALLA §1: % pasó el cobro a un turno cerrado por la API', v_who;
    exception when insufficient_privilege then
      get stacked diagnostics v_msg = message_text;
      if v_msg not like 'permission denied for table orders%' then
        raise exception 'FALLA §1 (%): lo frenó otra regla: %', v_who, v_msg;
      end if;
    end;
    reset role;
  end loop;
  perform pg_temp.nobody();
  if (select cash_session_id from public.orders where id = t.ord) is distinct from t.open_shift
     or public.cash_expected(t.open_shift) <> v_open
     or public.cash_expected(t.closed_shift) <> v_closed then
    raise exception 'FALLA §1: el cobro cambió de turno o cambió lo esperado (% → %, % → %)',
      v_open, public.cash_expected(t.open_shift), v_closed, public.cash_expected(t.closed_shift);
  end if;
  raise notice 'OK §1: ni el dueño ni la caja pasan un cobro a otro turno por la API (42501); lo esperado de los dos turnos no cambia';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) F-241, F-264: ninguna otra columna cambia por la API
-- ---------------------------------------------------------------------
begin;
create temp table t_s2 (owner uuid, cashier uuid, ord uuid);
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_cashier uuid := pg_temp.mk_cashier();
begin
  perform pg_temp.nobody();
  insert into t_s2 values (v_owner, v_cashier, pg_temp.seed_order('transferencia'));
end $$;
do $$
declare
  t        record;
  v_before jsonb;
  v_who    text;
  v_set    text;
  v_msg    text;
  v_tries  int := 0;
  v_branch uuid := public.default_branch_id();
begin
  select * into t from t_s2;
  v_before := (select to_jsonb(o) from public.orders o where o.id = t.ord);
  foreach v_who in array array['el dueño', 'la caja'] loop
    -- Valores que la base aceptaría (sin la migración, el PATCH pasa y la
    -- prueba lo dice): el privilegio se mira antes que las restricciones.
    foreach v_set in array array[
      format('customer_id = %L', t.owner),
      'customer_name = ''PRUEBA otro nombre''',
      'health_consent_at = now()',
      'allergy_notes = ''maní''',
      'consent_version = ''2000-01-01''',
      'anonymized_at = now()',
      'loyalty_member_id = null',
      format('branch_id = %L', v_branch),
      'order_type = ''domicilio''',
      'channel = ''web''',
      'payment_receipt_url = ''https://ejemplo.invalid/captura.png''',
      'receipt_deadline_at = now() + interval ''1 day''',
      'reservation_at = now() + interval ''1 day''',
      'notes = ''cambio que no le toca''',
      format('created_by = %L', t.owner),
      'created_at = now() - interval ''10 days''',
      'state_changed_at = now() - interval ''1 hour''',
      'status = ''preparando'', created_at = now() - interval ''1 day''']
    loop
      perform pg_temp.as_user(case when v_who = 'el dueño' then t.owner else t.cashier end);
      set local role authenticated;
      begin
        execute format('update public.orders set %s where id = $1', v_set) using t.ord;
        raise exception 'FALLA §2: % cambió por la API: %', v_who, v_set;
      exception when insufficient_privilege then
        get stacked diagnostics v_msg = message_text;
        if v_msg not like 'permission denied for table orders%' then
          raise exception 'FALLA §2 (%, %): lo frenó otra regla: %', v_who, v_set, v_msg;
        end if;
      end;
      reset role;
      v_tries := v_tries + 1;
    end loop;
  end loop;
  perform pg_temp.nobody();
  if (select to_jsonb(o) from public.orders o where o.id = t.ord) is distinct from v_before then
    raise exception 'FALLA §2: un PATCH rechazado dejó cambios en el pedido';
  end if;
  raise notice 'OK §2: % PATCH de otras columnas (también con el estado) dan 42501 al dueño y a la caja; el pedido no cambia', v_tries;
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) La cocina sigue por la API, con la precondición de la tarjeta
-- ---------------------------------------------------------------------
begin;
create temp table t_s3 (owner uuid, cashier uuid, ord uuid);
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_cashier uuid := pg_temp.mk_cashier();
begin
  perform pg_temp.nobody();
  insert into t_s3 values (v_owner, v_cashier, pg_temp.seed_order('efectivo'));
end $$;
do $$
declare
  t       record;
  v_first int;
  v_stale int;
  v_owner int;
begin
  select * into t from t_s3;
  perform pg_temp.as_user(t.cashier);
  set local role authenticated;
  update public.orders set status = 'preparando' where id = t.ord and status = 'nueva';
  get diagnostics v_first = row_count;
  -- Otra pantalla ya lo movió: la precondición vieja no pisa nada.
  update public.orders set status = 'retirada' where id = t.ord and status = 'nueva';
  get diagnostics v_stale = row_count;
  reset role;
  perform pg_temp.as_user(t.owner);
  set local role authenticated;
  update public.orders set status = 'retirada' where id = t.ord and status = 'preparando';
  get diagnostics v_owner = row_count;
  reset role;
  perform pg_temp.nobody();
  if v_first <> 1 or v_stale <> 0 or v_owner <> 1
     or (select status::text from public.orders where id = t.ord) <> 'retirada' then
    raise exception 'FALLA §3: la cocina por la API (% / % / %, %)', v_first, v_stale, v_owner,
      (select status from public.orders where id = t.ord);
  end if;
  if not exists (select 1 from public.order_events where order_id = t.ord and event = 'estado'
                    and to_status = 'preparando' and actor = t.cashier)
     or not exists (select 1 from public.order_events where order_id = t.ord and event = 'estado'
                       and to_status = 'retirada' and actor = t.owner) then
    raise exception 'FALLA §3: cada cambio de estado deja su evento con quién lo hizo';
  end if;
  raise notice 'OK §3: la caja y el dueño cambian el estado con la precondición (1, 0 y 1 filas) y queda el evento de cada uno';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) F-265, primer camino: stock_deferred no se apaga por la API
-- ---------------------------------------------------------------------
begin;
create temp table t_s4 (cashier uuid, item text, res uuid);
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_cashier uuid := pg_temp.mk_cashier();
  v_set     jsonb := pg_temp.dish();
  v_r       jsonb;
begin
  perform pg_temp.as_user(v_owner);
  v_r := pg_temp.reserve(v_set->>'dish', 3);
  if v_r->>'order_id' is null
     or not (select stock_deferred from public.orders where id = (v_r->>'order_id')::uuid)
     or pg_temp.stock(v_set->>'item') <> 10 then
    raise exception 'PREPARACIÓN §4: la reserva debía nacer «nueva» sin descontar: %', v_r;
  end if;
  perform pg_temp.nobody();
  insert into t_s4 values (v_cashier, v_set->>'item', (v_r->>'order_id')::uuid);
end $$;
do $$
declare
  t     record;
  v_msg text;
begin
  select * into t from t_s4;
  perform pg_temp.as_user(t.cashier);
  set local role authenticated;
  begin
    update public.orders set stock_deferred = false where id = t.res;
    raise exception 'FALLA §4: la caja apagó stock_deferred por la API';
  exception when insufficient_privilege then
    get stacked diagnostics v_msg = message_text;
    if v_msg not like 'permission denied for table orders%' then
      raise exception 'FALLA §4: lo frenó otra regla: %', v_msg;
    end if;
  end;
  -- La cocina la empieza: el disparador (SECURITY DEFINER) descuenta y apaga la marca.
  update public.orders set status = 'preparando' where id = t.res and status = 'nueva';
  reset role;
  perform pg_temp.nobody();
  if pg_temp.stock(t.item) <> 10 - 3
     or (select stock_deferred from public.orders where id = t.res)
     or (select (stock_consumed->>t.item)::numeric from public.orders where id = t.res) is distinct from 3 then
    raise exception 'FALLA §4: al empezar la reserva se descuentan sus 3 (stock %)', pg_temp.stock(t.item);
  end if;
  raise notice 'OK §4: la caja no apaga stock_deferred (42501) y, al empezar la reserva, el stock baja';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) F-265, segundo camino: la reserva con insumos nace «Nueva»
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_cashier uuid := pg_temp.mk_cashier();
  v_set     jsonb := pg_temp.dish();
  v_r       jsonb;
  v_msg     text;
  v_n       int;
  v_id      uuid;
begin
  -- a) create_order de la caja con «entregado»: no crea nada ni mueve el stock.
  perform pg_temp.as_user(v_cashier);
  v_n := (select count(*) from public.orders where customer_name = 'PRUEBA columnas reserva');
  v_r := pg_temp.reserve(v_set->>'dish', 2, jsonb_build_object('status', 'entregado'));
  if (v_r->>'ok')::boolean is not false or v_r->>'error' is distinct from 'internal_error'
     or (select count(*) from public.orders where customer_name = 'PRUEBA columnas reserva') <> v_n
     or pg_temp.stock(v_set->>'item') <> 10 then
    raise exception 'FALLA §5a: una reserva con insumos nació en la cocina desde create_order: %', v_r;
  end if;
  -- b) El disparador, con claims, rechaza con su mensaje (lo que create_order
  --    deja en su WARNING).
  begin
    insert into public.orders (customer_name, order_type, status, payment_method, subtotal, total,
                               reservation_at, people_count, stock_deferred, branch_id)
    values ('PRUEBA columnas directo', 'reserva', 'preparando', 'transferencia', 6, 6,
            now() + interval '10 days', 2, true, public.default_branch_id());
    raise exception 'FALLA §5b: con claims, una reserva con insumos nació en la cocina';
  exception when raise_exception then
    get stacked diagnostics v_msg = message_text;
    if v_msg not like 'Una reserva nace «Nueva»%' then
      raise exception 'FALLA §5b: lo frenó otra regla: %', v_msg;
    end if;
  end;
  -- c) Sin claims (una semilla, la restauración) no la mira.
  perform pg_temp.nobody();
  insert into public.orders (customer_name, order_type, status, payment_method, subtotal, total,
                             reservation_at, people_count, stock_deferred, branch_id)
  values ('PRUEBA columnas semilla', 'reserva', 'entregado', 'transferencia', 6, 6,
          now() + interval '10 days', 2, true, public.default_branch_id())
  returning id into v_id;
  -- d) Lo que sigue igual: la reserva sin insumos por descontar en
  --    «entregado» (las pruebas del historial la usan), la reserva «nueva» y
  --    un pedido para llevar que nace en la cocina (descuenta al crearse).
  perform pg_temp.as_user(v_cashier);
  v_r := pg_temp.reserve(null, 0, jsonb_build_object('status', 'entregado'));
  if (v_r->>'ok')::boolean is not true
     or (select status::text from public.orders where id = (v_r->>'order_id')::uuid) <> 'entregado' then
    raise exception 'FALLA §5d: la reserva sin platos en «entregado»: %', v_r;
  end if;
  v_r := pg_temp.reserve(v_set->>'dish', 2);
  if (v_r->>'ok')::boolean is not true
     or (select status::text || '/' || stock_deferred::text from public.orders where id = (v_r->>'order_id')::uuid)
        <> 'nueva/true' then
    raise exception 'FALLA §5d: la reserva «nueva» con platos: %', v_r;
  end if;
  v_r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA columnas llevar', 'order_type', 'para_llevar',
           'payment_method', 'efectivo', 'status', 'preparando'),
         jsonb_build_array(jsonb_build_object('menu_item_id', v_set->>'dish', 'quantity', 1)));
  if (v_r->>'ok')::boolean is not true or pg_temp.stock(v_set->>'item') <> 9 then
    raise exception 'FALLA §5d: el pedido para llevar en la cocina: % (stock %)', v_r, pg_temp.stock(v_set->>'item');
  end if;
  perform pg_temp.nobody();
  raise notice 'OK §5: la reserva con insumos no nace en la cocina desde la API (create_order: internal_error, sin pedido ni stock; el disparador, con su mensaje); sin claims sí; lo demás sigue';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) Los privilegios y la pista de auditoría (F-276)
-- ---------------------------------------------------------------------
begin;
create temp table t_s6 (owner uuid, viewer uuid, ord uuid);
do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_viewer uuid := pg_temp.mk_staff(array['orders.view']);
  v_ord    uuid;
  v_extra  text;
begin
  perform pg_temp.nobody();
  v_ord := pg_temp.seed_order('transferencia');
  insert into t_s6 values (v_owner, v_viewer, v_ord);
  if has_any_column_privilege('anon', 'public.orders', 'SELECT, INSERT, UPDATE, REFERENCES')
     or has_table_privilege('anon', 'public.orders', 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE') then
    raise exception 'FALLA §6a: anon tiene algún privilegio sobre orders';
  end if;
  if not has_table_privilege('authenticated', 'public.orders', 'SELECT')
     or has_table_privilege('authenticated', 'public.orders', 'INSERT, UPDATE, DELETE, TRUNCATE')
     or not has_column_privilege('authenticated', 'public.orders', 'status', 'UPDATE') then
    raise exception 'FALLA §6b: authenticated debía leer orders y cambiar solo status';
  end if;
  select string_agg(a.attname, ', ' order by a.attnum) into v_extra
    from pg_attribute a
   where a.attrelid = 'public.orders'::regclass and a.attnum > 0 and not a.attisdropped
     and a.attname <> 'status'
     and has_column_privilege('authenticated', 'public.orders', a.attname, 'UPDATE');
  if v_extra is not null then
    raise exception 'FALLA §6b: authenticated cambia por la API otras columnas: %', v_extra;
  end if;
  if has_table_privilege('anon', 'public.order_events', 'INSERT, UPDATE, DELETE, TRUNCATE')
     or has_table_privilege('authenticated', 'public.order_events', 'INSERT, UPDATE, DELETE, TRUNCATE')
     or not has_table_privilege('authenticated', 'public.order_events', 'SELECT') then
    raise exception 'FALLA §6c: order_events debía quedar sin escritura por la API (y legible por su policy)';
  end if;
end $$;
grant select on t_s6 to authenticated;
do $$
declare
  t     record;
  v_n   int := 0;
  v_k   text;
  v_saw int;
begin
  select * into t from t_s6;
  -- Como el dueño: ni insertar, ni cambiar, ni borrar la pista de auditoría.
  perform pg_temp.as_user(t.owner);
  set local role authenticated;
  foreach v_k in array array[
    format('insert into public.order_events (order_id, event, note) values (%L, %L, %L)', t.ord, 'ajuste', 'a mano'),
    'update public.order_events set note = ''a mano'' where id < 0',
    'delete from public.order_events where id < 0']
  loop
    begin
      execute v_k;
      raise exception 'FALLA §6d: el dueño escribió order_events por la API: %', v_k;
    exception when insufficient_privilege then
      v_n := v_n + 1;
    end;
  end loop;
  reset role;
  -- El público no lee pedidos.
  perform pg_temp.nobody();
  set local role anon;
  begin
    perform count(*) from public.orders;
    raise exception 'FALLA §6e: anon leyó orders';
  exception when insufficient_privilege then
    v_n := v_n + 1;
  end;
  reset role;
  -- El personal con orders.view sigue leyendo la pista de un pedido de hoy.
  perform pg_temp.as_user(t.viewer);
  set local role authenticated;
  select count(*) into v_saw from public.order_events where order_id = t.ord;
  reset role;
  perform pg_temp.nobody();
  if v_n <> 4 or v_saw < 1 then
    raise exception 'FALLA §6: escrituras negadas % de 4, eventos leídos por el personal %', v_n, v_saw;
  end if;
  raise notice 'OK §6: anon sin privilegios sobre orders; authenticated lee y solo cambia status; order_events sin escritura por la API y legible para el personal';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) Las RPC SECURITY DEFINER siguen escribiendo
-- ---------------------------------------------------------------------
begin;
select pg_temp.open_all_day();
create temp table t_s7 (url text, transfer uuid, owner uuid, to_charge uuid, dish uuid);
do $$
declare v_set jsonb := pg_temp.dish();
begin
  perform pg_temp.nobody();
  delete from public.rate_limits;
  insert into t_s7 values (pg_temp.receipt(), pg_temp.seed_order('transferencia'), pg_temp.mk_owner(),
                           pg_temp.seed_order('efectivo'), (v_set->>'dish')::uuid);
end $$;
grant select on t_s7 to anon;
do $$
declare
  t       record;
  v_new   jsonb;
  v_att   jsonb;
  v_track jsonb;
  v_pay   jsonb;
  -- La versión vigente de la política se lee antes: anon no lee app_settings.
  v_consent text := (select value #>> '{}' from public.app_settings where key = 'privacy_version');
begin
  select * into t from t_s7;
  -- El público, sin privilegios sobre orders: crea, liga la captura y sigue su pedido.
  perform pg_temp.nobody();
  set local role anon;
  v_new := public.create_order(jsonb_build_object('customer_name', 'PRUEBA columnas invitado',
             'order_type', 'restaurante', 'payment_method', 'efectivo', 'consent_version', v_consent),
           jsonb_build_array(jsonb_build_object('menu_item_id', t.dish, 'quantity', 1)));
  v_att := public.attach_order_receipt(jsonb_build_object('order_id', t.transfer, 'receipt_url', t.url));
  v_track := public.track_orders_v2(array[(v_new->>'order_id')::uuid]);
  reset role;
  if (v_new->>'ok')::boolean is not true or (v_att->>'ok')::boolean is not true
     or (select payment_receipt_url from public.orders where id = t.transfer) is distinct from t.url
     or jsonb_array_length(coalesce(v_track->'orders', '[]'::jsonb)) <> 1 then
    raise exception 'FALLA §7a: el público con las RPC: % · % · %', v_new, v_att, v_track;
  end if;
  -- El dueño cobra con «Cobrar» (con tarjeta: sin turno de caja).
  perform pg_temp.as_user(t.owner);
  v_pay := public.confirm_payment(jsonb_build_object('order_id', t.to_charge, 'payment_method', 'tarjeta'));
  perform pg_temp.nobody();
  if (v_pay->>'ok')::boolean is not true
     or (select payment_status::text || '/' || payment_method::text from public.orders where id = t.to_charge)
        <> 'pagada/tarjeta' then
    raise exception 'FALLA §7b: confirm_payment no cobró: %', v_pay;
  end if;
  raise notice 'OK §7: create_order, attach_order_receipt y track_orders_v2 (el público) y confirm_payment (el dueño) siguen escribiendo y leyendo';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 8) D52 (F-263): por la API la cocina avanza solo al paso siguiente
-- ---------------------------------------------------------------------
-- Un pedido de p_type en p_status, sembrado sin sesión: en efectivo (cobrado,
-- salvo p_paid) y sin canal (no le aplica «sin captura no hay cocina»), con
-- una línea sin plato de la carta (no mueve stock), dirección si es a
-- domicilio, fecha y personas si es una reserva, y cancelado recién (se puede
-- deshacer) si es «cancelada».
create or replace function pg_temp.seed_in(p_type text, p_status text, p_paid boolean default true)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method,
                             subtotal, total, paid_at, address, reservation_at, people_count, branch_id,
                             state_changed_at, cancel_kind, cancel_reason_code)
  values ('PRUEBA columnas cocina', p_type::public.order_type, p_status::public.order_status,
          case when p_paid then 'pagada' else 'pendiente' end::public.payment_status, 'efectivo',
          7, 7, case when p_paid then now() end,
          case when p_type = 'domicilio' then 'PRUEBA calle de la cocina' end,
          case when p_type = 'reserva' then now() + interval '2 days' end,
          case when p_type = 'reserva' then 2 end, public.default_branch_id(), now(),
          case when p_status = 'cancelada' then 'cancel' end,
          case when p_status = 'cancelada' then 'customer_request' end)
  returning id into v_id;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_id, 'PRUEBA plato de la cocina', 1, 7, 7);
  return v_id;
end $$;

begin;
create temp table t_s8 (owner uuid, cashier uuid);
do $$
begin
  perform pg_temp.nobody();
  insert into t_s8 values (pg_temp.mk_owner(), pg_temp.mk_cashier());
  -- D118 (lote 6): esta tabla es la de Envíos apagado. Encendido, el paso de
  -- un domicilio a «En camino» lo da solo dispatch_order (lo prueba
  -- verificar-envio-por-el-despacho.sql); la base del dueño lo tiene
  -- encendido. Dentro de la transacción, que se deshace.
  update public.module_switches set enabled = false where key = 'module_envios';
end $$;
do $$
declare
  c_fn     constant text := 'public.order_kitchen_next(public.order_status, public.order_type)';
  t        record;
  c        record;
  v_who    text;
  v_uid    uuid;
  v_o      uuid;
  v_next   text;
  v_n      int;
  v_state  text;
  v_msg    text;
  v_want   text;
  v_now    text;
  v_cells  int;
  v_steps  int := 0;
  v_jumps  int := 0;
  v_old    int := 0;
begin
  select * into t from t_s8;
  -- a) La tabla de la base, celda por celda (la de nextKitchen; la unitaria
  --    orden-de-la-cocina.test.ts compara las dos), y quién la ejecuta.
  select count(*) into v_cells
    from (values
      ('nueva', 'restaurante', 'preparando'), ('nueva', 'para_llevar', 'preparando'),
      ('nueva', 'domicilio', 'preparando'), ('nueva', 'reserva', 'preparando'),
      ('preparando', 'restaurante', 'entregado'), ('preparando', 'para_llevar', 'retirada'),
      ('preparando', 'domicilio', 'motorizado'), ('preparando', 'reserva', 'entregado'),
      ('motorizado', 'restaurante', 'entregado'), ('motorizado', 'para_llevar', 'entregado'),
      ('motorizado', 'domicilio', 'entregado'), ('motorizado', 'reserva', 'entregado'),
      ('retirada', 'restaurante', 'entregado'), ('retirada', 'para_llevar', 'entregado'),
      ('retirada', 'domicilio', 'entregado'), ('retirada', 'reserva', 'entregado'),
      ('entregado', 'restaurante', null), ('entregado', 'para_llevar', null),
      ('entregado', 'domicilio', null), ('entregado', 'reserva', null),
      ('cancelada', 'restaurante', null), ('cancelada', 'para_llevar', null),
      ('cancelada', 'domicilio', null), ('cancelada', 'reserva', null)
    ) as e(st, kind, next)
   where public.order_kitchen_next(e.st::public.order_status, e.kind::public.order_type)::text
         is not distinct from e.next;
  if v_cells <> 24 then
    raise exception 'FALLA §8a: order_kitchen_next acierta % de las 24 celdas de la tarjeta', v_cells;
  end if;
  if has_function_privilege('anon', c_fn, 'EXECUTE')
     or not has_function_privilege('authenticated', c_fn, 'EXECUTE') then
    raise exception 'FALLA §8a: order_kitchen_next la ejecuta authenticated (la llama el guardián, SECURITY INVOKER) y anon no';
  end if;

  -- b) Los 4 tipos × 5 estados de partida × 4 destinos, para la caja y el dueño.
  foreach v_who in array array['la caja', 'el dueño'] loop
    v_uid := case when v_who = 'la caja' then t.cashier else t.owner end;
    for c in
      select k.kind, s.st, d.target
        from unnest(array['restaurante', 'para_llevar', 'domicilio', 'reserva']) k(kind)
       cross join unnest(array['nueva', 'preparando', 'motorizado', 'retirada', 'entregado']) s(st)
       cross join unnest(array['nueva', 'preparando', 'motorizado', 'retirada', 'entregado']) d(target)
       where d.target <> s.st
       order by 1, 2, 3
    loop
      perform pg_temp.nobody();
      v_o := pg_temp.seed_in(c.kind, c.st);
      v_next := public.order_kitchen_next(c.st::public.order_status, c.kind::public.order_type)::text;
      v_msg := null;
      v_n := null;
      perform pg_temp.as_user(v_uid);
      set local role authenticated;
      begin
        update public.orders set status = c.target::public.order_status where id = v_o;
        get diagnostics v_n = row_count;
        v_state := 'pasa';
      exception
        when insufficient_privilege then
          get stacked diagnostics v_msg = message_text;
          v_state := '42501';
        when raise_exception then
          get stacked diagnostics v_msg = message_text;
          v_state := 'P0001';
      end;
      reset role;
      perform pg_temp.nobody();
      v_now := (select status::text from public.orders where id = v_o);
      if c.target = v_next then
        if v_state <> 'pasa' or v_n <> 1 or v_now <> c.target
           or not exists (select 1 from public.order_events
                           where order_id = v_o and event = 'estado'
                             and to_status = c.target::public.order_status and actor = v_uid) then
          raise exception 'FALLA §8b (%): % de % → % es el paso siguiente y no pasó (%, % fila, queda %): %',
            v_who, c.kind, c.st, c.target, v_state, v_n, v_now, v_msg;
        end if;
        v_steps := v_steps + 1;
        continue;
      end if;
      v_want := case
        when c.target = 'nueva' then 'Un pedido que la cocina ya empezó no vuelve a «Nueva».'
        when c.target = 'preparando' and c.st in ('entregado', 'retirada', 'motorizado')
          then 'Volver un pedido a la cocina pide el motivo%'
        when c.st = 'entregado' then 'Un pedido entregado ya no cambia de estado desde aquí.%'
        else 'La cocina va en orden: un pedido %' end;
      -- Entre paréntesis: sin ellos, el IF de plpgsql corta en el THEN del CASE.
      if v_state is distinct from
           (case when c.target = 'nueva' or (c.target = 'preparando' and c.st <> 'nueva')
                 then '42501' else 'P0001' end)
         or v_msg not like v_want or v_now <> c.st then
        raise exception 'FALLA §8b (%): % de % → % debía rechazarse con «%» (%, queda %): %',
          v_who, c.kind, c.st, c.target, v_want, v_state, v_now, v_msg;
      end if;
      if v_state = 'P0001' then
        v_jumps := v_jumps + 1;
      else
        v_old := v_old + 1;
      end if;
    end loop;
  end loop;
  -- Por tipo y por persona: 4 pasos siguientes, 7 con la regla de antes
  -- (4 a «Nueva» y 3 de vuelta a la cocina) y 9 saltos; 20 casos.
  if v_steps <> 32 or v_jumps <> 72 or v_old <> 56 then
    raise exception 'FALLA §8b: cuentas raras (pasos %, saltos %, reglas de antes %)', v_steps, v_jumps, v_old;
  end if;

  -- c) El texto que ve el personal, completo, en un caso.
  v_o := pg_temp.seed_in('para_llevar', 'preparando');
  perform pg_temp.as_user(t.cashier);
  set local role authenticated;
  begin
    update public.orders set status = 'entregado' where id = v_o;
    v_msg := null;
  exception when raise_exception then
    get stacked diagnostics v_msg = message_text;
  end;
  reset role;
  if v_msg is distinct from 'La cocina va en orden: un pedido para llevar pasa de «Preparando» a «Lista para retirar», no a «Entregada». Para lo demás (cancelar, volver a la cocina, despachar o «No lo retiraron») usa «Más».' then
    raise exception 'FALLA §8c: el texto para el personal: %', v_msg;
  end if;
  raise notice 'OK §8a-c: order_kitchen_next es la tabla de la tarjeta (24 celdas; authenticated sí, anon no); la caja y el dueño: % pasos siguientes pasan con su evento, % saltos dan P0001 con su texto y % siguen con el 42501 de antes; el pedido rechazado no cambia',
    v_steps, v_jumps, v_old;
end $$;
do $$
declare
  t         record;
  v_o       uuid;
  v_n       int;
  v_msg     text;
  v_r       jsonb;
  v_back    jsonb;
  v_kitchen uuid;
  v_wrong   uuid;
  v_n2      int;
begin
  select * into t from t_s8;
  -- d) Un PATCH sin cambio de estado pasa (la precondición de la tarjeta).
  perform pg_temp.nobody();
  v_o := pg_temp.seed_in('restaurante', 'preparando');
  perform pg_temp.as_user(t.cashier);
  set local role authenticated;
  update public.orders set status = 'preparando' where id = v_o and status = 'preparando';
  get diagnostics v_n = row_count;
  reset role;
  if v_n <> 1 then
    raise exception 'FALLA §8d: un PATCH sin cambio de estado no pasó (% fila)', v_n;
  end if;

  -- e) Las RPC siguen con su motivo, llamadas como por la API: «Volver a la
  --    cocina» de un entregado y «No lo retiraron» de un para llevar cobrado
  --    en preparación (SECURITY DEFINER: el guardián no las mira).
  perform pg_temp.nobody();
  v_o := pg_temp.seed_in('para_llevar', 'entregado');
  perform pg_temp.as_user(t.cashier);
  set local role authenticated;
  v_r := public.reopen_order(jsonb_build_object('order_id', v_o, 'reason_code', 'status_by_mistake'));
  reset role;
  if (v_r->>'ok')::boolean is not true
     or (select status::text from public.orders where id = v_o) <> 'preparando' then
    raise exception 'FALLA §8e: reopen_order no volvió a la cocina un entregado: %', v_r;
  end if;
  perform pg_temp.nobody();
  v_o := pg_temp.seed_in('para_llevar', 'preparando');
  perform pg_temp.as_user(t.cashier);
  set local role authenticated;
  v_r := public.close_not_picked_up(jsonb_build_object('order_id', v_o));
  reset role;
  if (v_r->>'ok')::boolean is not true
     or (select status::text || '/' || (not_picked_up_at is not null)::text
           from public.orders where id = v_o) <> 'entregado/true' then
    raise exception 'FALLA §8e: close_not_picked_up no cerró el para llevar cobrado: %', v_r;
  end if;

  -- f) F-263 (sonda 1 §2b): el «No retirado» ya no vuelve a «Lista para
  --    retirar» por PATCH, así close_not_picked_up no corre dos veces.
  set local role authenticated;
  begin
    update public.orders set status = 'retirada' where id = v_o;
    v_msg := null;
  exception when raise_exception then
    get stacked diagnostics v_msg = message_text;
  end;
  v_back := public.close_not_picked_up(jsonb_build_object('order_id', v_o));
  reset role;
  perform pg_temp.nobody();
  if coalesce(v_msg, '') not like 'Un pedido entregado ya no cambia de estado desde aquí.%'
     or v_back->>'error' is distinct from 'invalid_state'
     or (select count(*) from public.audit_log
          where action = 'orders.not_picked_up' and target_id = v_o::text) <> 1 then
    raise exception 'FALLA §8f: el «No retirado» volvió por PATCH (%) o se cerró dos veces: %', v_msg, v_back;
  end if;

  -- g) «Deshacer cancelación» sigue por PATCH (la decide order_status_guard):
  --    a «Nueva» y a «Preparando» pasa; a otro estado lo rechaza ese guardián.
  perform pg_temp.nobody();
  v_o := pg_temp.seed_in('para_llevar', 'cancelada', false);
  v_kitchen := pg_temp.seed_in('restaurante', 'cancelada', false);
  v_wrong := pg_temp.seed_in('restaurante', 'cancelada', false);
  perform pg_temp.as_user(t.cashier);
  set local role authenticated;
  update public.orders set status = 'nueva' where id = v_o and status = 'cancelada';
  get diagnostics v_n = row_count;
  update public.orders set status = 'preparando' where id = v_kitchen and status = 'cancelada';
  get diagnostics v_n2 = row_count;
  begin
    update public.orders set status = 'entregado' where id = v_wrong;
    v_msg := null;
  exception when raise_exception then
    get stacked diagnostics v_msg = message_text;
  end;
  reset role;
  perform pg_temp.nobody();
  if v_n <> 1 or v_n2 <> 1
     or coalesce(v_msg, '') <> 'Un pedido cancelado solo puede reactivarse como nuevo o en preparación.'
     or (select status::text from public.orders where id = v_wrong) <> 'cancelada' then
    raise exception 'FALLA §8g: deshacer la cancelación (a nueva %, a preparando %; a entregado: %)', v_n, v_n2, v_msg;
  end if;
  raise notice 'OK §8d-g: un PATCH sin cambio de estado pasa; reopen_order y close_not_picked_up siguen; un «No retirado» no vuelve a «Lista para retirar» por PATCH y no se cierra dos veces; deshacer una cancelación sigue (a «Nueva» o a «Preparando»)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 9) D95 (F-267): la cocina marca el paso con la revisión de los platos
-- ---------------------------------------------------------------------
begin;
create temp table t_s9 (owner uuid, cashier uuid, dish uuid, ord uuid, other uuid);
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_cashier uuid := pg_temp.mk_cashier();
  v_set     jsonb := pg_temp.dish();
  v_r       jsonb;
begin
  perform pg_temp.nobody();
  -- Esta prueba mira la cocina: sin turno de caja ni factura, como nacen en
  -- una base nueva (F-365).
  update public.module_switches set enabled = false
   where key in ('module_caja', 'module_facturacion') and tenant_id = public.current_tenant_id();
  -- La mesa de «Nueva orden» guardada sin cobrar: en la cocina, con un plato.
  perform pg_temp.as_user(v_cashier);
  v_r := public.create_order(jsonb_build_object('customer_name', 'PRUEBA columnas mesa', 'order_type', 'restaurante',
           'table_number', 1, 'payment_method', 'efectivo', 'status', 'preparando'),
         jsonb_build_array(jsonb_build_object('menu_item_id', v_set->>'dish', 'quantity', 1)));
  perform pg_temp.nobody();
  if (v_r->>'ok')::boolean is not true then
    raise exception 'PREPARACIÓN §9: la mesa no se creó: %', v_r;
  end if;
  insert into t_s9 values (v_owner, v_cashier, (v_set->>'dish')::uuid, (v_r->>'order_id')::uuid,
                           pg_temp.seed_in('para_llevar', 'preparando'));
end $$;
do $$
declare
  t        record;
  v_r      jsonb;
  v_n      int;
  v_r0     int;
  v_r1     int;
  v_r2     int;
  v_other  int;
  v_line   uuid;
  v_seen   timestamptz;
  v_events int;
  v_msg    text;
  v_who    uuid;
begin
  select * into t from t_s9;
  -- a) Crear la mesa con un plato ya la sube.
  v_r0 := (select items_revision from public.orders where id = t.ord);
  if v_r0 < 1 then
    raise exception 'FALLA §9a: la línea de create_order no subió la revisión (queda %)', v_r0;
  end if;

  -- b) Otra pantalla le agrega un plato (F-247): la mesa sigue «preparando» y
  --    la revisión sube.
  perform pg_temp.as_user(t.cashier);
  v_r := public.append_order_items(jsonb_build_object('order_id', t.ord,
           'items', jsonb_build_array(jsonb_build_object('menu_item_id', t.dish, 'quantity', 1))));
  perform pg_temp.nobody();
  v_r1 := (select items_revision from public.orders where id = t.ord);
  if (v_r->>'ok')::boolean is not true or v_r1 <= v_r0
     or (select status::text from public.orders where id = t.ord) <> 'preparando' then
    raise exception 'FALLA §9b: agregar un plato sube la revisión y la mesa sigue en la cocina (% → %): %',
      v_r0, v_r1, v_r;
  end if;

  -- c) La pantalla vieja marca «Entregada» con la revisión que vio: no cambia
  --    nada (0 filas, el aviso «cambió en otra pantalla»). Con la nueva, sí, y
  --    el paso de la cocina no sube la revisión.
  perform pg_temp.as_user(t.cashier);
  set local role authenticated;
  update public.orders set status = 'entregado'
   where id = t.ord and status = 'preparando' and items_revision = v_r0;
  get diagnostics v_n = row_count;
  reset role;
  perform pg_temp.nobody();
  if v_n <> 0 or (select status::text from public.orders where id = t.ord) <> 'preparando' then
    raise exception 'FALLA §9c: con la revisión vieja la mesa pasó a «Entregada» (% fila)', v_n;
  end if;
  perform pg_temp.as_user(t.cashier);
  set local role authenticated;
  update public.orders set status = 'entregado'
   where id = t.ord and status = 'preparando' and items_revision = v_r1;
  get diagnostics v_n = row_count;
  reset role;
  perform pg_temp.nobody();
  if v_n <> 1 or (select status::text || '/' || items_revision from public.orders where id = t.ord)
                 <> 'entregado/' || v_r1 then
    raise exception 'FALLA §9c: con la revisión nueva la mesa pasa a «Entregada» y el paso no la sube (% fila, %)',
      v_n, (select status::text || '/' || items_revision from public.orders where id = t.ord);
  end if;

  -- d) Cobrar no la sube: un cobro no obliga a la cocina a recargar.
  perform pg_temp.as_user(t.owner);
  v_r := public.confirm_payment(jsonb_build_object('order_id', t.ord, 'payment_method', 'tarjeta'));
  perform pg_temp.nobody();
  if (v_r->>'ok')::boolean is not true
     or (select items_revision from public.orders where id = t.ord) <> v_r1 then
    raise exception 'FALLA §9d: cobrar cambió la revisión de los platos (% → %): %', v_r1,
      (select items_revision from public.orders where id = t.ord), v_r;
  end if;

  -- e) Como las RPC por dentro: un rehacer (order_adjustments) y un cambio de
  --    cantidad la suben, sin evento ni cambio de state_changed_at; lo que es
  --    solo dinero de la línea y una escritura sin cambios, no.
  select id into v_line from public.order_items where order_id = t.ord order by created_at, id limit 1;
  select state_changed_at into v_seen from public.orders where id = t.ord;
  v_events := (select count(*) from public.order_events where order_id = t.ord);
  insert into public.order_adjustments (order_id, order_item_id, kind, item_snapshot, quantity,
                                        reason_code, authorized_by)
  values (t.ord, v_line, 'remake', '{}'::jsonb, 1, 'wrong_dish', t.owner);
  if (select items_revision from public.orders where id = t.ord) <> v_r1 + 1 then
    raise exception 'FALLA §9e: un rehacer no subió la revisión';
  end if;
  update public.order_items set quantity = quantity + 1 where id = v_line;
  if (select items_revision from public.orders where id = t.ord) <> v_r1 + 2 then
    raise exception 'FALLA §9e: un cambio de cantidad no subió la revisión';
  end if;
  update public.order_items set prepaid = 1, subtotal = subtotal, unit_price = unit_price where id = v_line;
  update public.order_items set notes = notes where id = v_line;
  v_r2 := (select items_revision from public.orders where id = t.ord);
  if v_r2 <> v_r1 + 2
     or (select state_changed_at from public.orders where id = t.ord) is distinct from v_seen
     or (select count(*) from public.order_events where order_id = t.ord) <> v_events then
    raise exception 'FALLA §9e: lo que es solo dinero o nada no sube la revisión, y subirla no deja evento ni cambia state_changed_at (revisión %)', v_r2;
  end if;

  -- f) Pasar una línea a otro pedido (las cuentas de una reserva) sube los dos.
  v_other := (select items_revision from public.orders where id = t.other);
  update public.order_items set order_id = t.other where id = v_line;
  if (select items_revision from public.orders where id = t.ord) <> v_r2 + 1
     or (select items_revision from public.orders where id = t.other) <> v_other + 1 then
    raise exception 'FALLA §9f: pasar una línea de pedido no subió los dos';
  end if;

  -- g) Nadie la escribe por la API (el dueño tampoco), y el disparador no se
  --    ejecuta por la API.
  foreach v_who in array array[t.cashier, t.owner] loop
    perform pg_temp.as_user(v_who);
    set local role authenticated;
    begin
      update public.orders set items_revision = 0 where id = t.ord;
      raise exception 'FALLA §9g: alguien escribió items_revision por la API';
    exception when insufficient_privilege then
      get stacked diagnostics v_msg = message_text;
      if v_msg not like 'permission denied for table orders%' then
        raise exception 'FALLA §9g: lo frenó otra regla: %', v_msg;
      end if;
    end;
    reset role;
  end loop;
  perform pg_temp.nobody();
  if has_function_privilege('authenticated', 'public.orders_items_revision_bump()', 'EXECUTE')
     or has_function_privilege('anon', 'public.orders_items_revision_bump()', 'EXECUTE') then
    raise exception 'FALLA §9g: el disparador de la revisión se ejecuta por la API';
  end if;

  -- h) Borrar un pedido con sus líneas (la limpieza con service_role o SQL)
  --    sigue: el disparador no corre en DELETE y la cascada no toca la orden.
  delete from public.orders where id = t.other;
  if exists (select 1 from public.order_items where order_id = t.other) then
    raise exception 'FALLA §9h: el pedido se borró sin sus líneas';
  end if;
  raise notice 'OK §9: la revisión de los platos sube al crear (%), al agregar (%), al rehacer, al cambiar una cantidad y al pasar una línea (en los dos pedidos), sin evento; con la vieja la cocina no marca «Entregada» (0 filas), con la nueva sí y el paso no la sube; cobrar, lo que es solo dinero y una escritura sin cambios no la suben; nadie la escribe por la API y borrar un pedido sigue',
    v_r0, v_r1;
end $$;
rollback;
