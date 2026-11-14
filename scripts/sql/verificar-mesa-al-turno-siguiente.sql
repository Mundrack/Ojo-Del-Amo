-- =====================================================================
-- D93 · La mesa sin cobrar pasa al turno siguiente (F-259; migración
-- 20261030100000, docs/02 y docs/03) · pruebas como postgres (CI y npm run
-- ci:local). Cada bloque va en una transacción que se deshace: el módulo de
-- Caja encendido (y Facturación apagada: el cobro no factura), las cuentas,
-- las cajas, los turnos y los pedidos.
--
-- Respuesta 4 del dueño (30-oct): «lo recomendado»: la mesa pasa al turno
-- siguiente y la cobra quien la cobre.
-- 1) La cajera A deja una mesa sin cobrar, cuenta y cierra: el turno se
--    cierra, el cierre dice cuántos pedidos pasan (open_tabs) y la bitácora
--    los anota (open_tabs y open_tab_ids). La cajera B, en su turno, cobra
--    esa mesa en efectivo: entra en el turno de B y el de A queda como se
--    cerró. Sin la migración, el conteo responde «Tienes pedidos sin
--    cobrar…» y falla.
-- 2) Guardia (pasa con y sin la migración): con el turno de A abierto, la
--    mesa de A que cobra B entra en el turno de B (trg_orders_turno_de_caja)
--    y lo esperado de A no cambia.
-- 3) El cierre forzado de un turno con una mesa abierta dice y anota cuántos
--    pedidos pasan. Sin la migración no los dice.
-- 4) Guardia: un retiro grande esperando autorización sigue sin dejar
--    contar (se quitó solo el bloqueo de las mesas).
-- 5) La regla de los pedidos que pasan (cash_open_tab_ids) es la de
--    cash_open_tabs v2: lo de la persona, en su sucursal, desde que abrió,
--    sin cobrar ni cancelar, y sin las reservas para otro momento ni las
--    cuentas de una reserva (F-138); cash_open_tabs es su cuenta.
-- 6) Los permisos: cash_open_tab_ids es interna, y submit_cash_count,
--    cash_close y cash_open_tabs siguen como estaban.
-- =====================================================================
\set ON_ERROR_STOP on

-- Claims de una sesión del personal (null = sin sesión).
create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
-- Personal con esos permisos en la sucursal principal.
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'd93-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA D93', 'd93-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA D93 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, public.default_branch_id());
  return v_id;
end $$;
-- La caja: registra pedidos, los cobra y opera su turno.
create or replace function pg_temp.mk_cashier() returns uuid language sql as $$
  select pg_temp.mk_staff(array['orders.view', 'orders.create', 'orders.update_status',
                                'payments.confirm', 'cash.operate']);
$$;
-- Una caja nueva en la sucursal principal, con Caja encendida y Facturación
-- apagada (el cobro de la prueba no factura).
create or replace function pg_temp.mk_register() returns uuid language plpgsql as $$
declare v_id uuid;
begin
  update public.module_switches set enabled = true where key = 'module_caja';
  update public.module_switches set enabled = false where key = 'module_facturacion';
  insert into public.cash_registers (branch_id, name, kind, active)
  values (public.default_branch_id(), 'PRUEBA D93 ' || gen_random_uuid(), 'pos', true)
  returning id into v_id;
  return v_id;
end $$;
-- Abre el turno de quien está en sesión, con ese fondo, en una caja nueva.
create or replace function pg_temp.open_shift(p_float numeric) returns uuid language plpgsql as $$
declare v_r jsonb;
begin
  v_r := public.open_cash_session(jsonb_build_object('register_id', pg_temp.mk_register(), 'opening_float', p_float));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'PREPARACIÓN: no se abrió el turno: %', v_r;
  end if;
  return (v_r->>'id')::uuid;
end $$;
-- El plato de la prueba, sin receta (no toca el stock).
create or replace function pg_temp.dish() returns uuid language plpgsql as $$
declare v_id uuid;
begin
  select id into v_id from public.menu_items where name = 'PRUEBA D93 plato';
  if v_id is null then
    insert into public.menu_categories (key, label, sort_order) values ('prueba_mesa_turno', 'PRUEBA D93', 993);
    insert into public.menu_items (name, category, price, is_active, tax_category)
    values ('PRUEBA D93 plato', 'prueba_mesa_turno', 7.00, true, 'general') returning id into v_id;
  end if;
  return v_id;
end $$;
-- Una mesa del panel guardada sin cobrar («Guardar sin cobrar»: a la cocina).
create or replace function pg_temp.open_table(p_name text) returns uuid language plpgsql as $$
declare v_r jsonb;
begin
  v_r := public.create_order(
    jsonb_build_object('client_ref', gen_random_uuid(), 'customer_name', p_name,
      'order_type', 'restaurante', 'status', 'preparando', 'payment_status', 'pendiente',
      'payment_method', 'efectivo', 'billing_type', 'consumidor_final',
      'branch_id', public.default_branch_id(), 'table_number', 1),
    jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.dish(), 'quantity', 1)));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'PREPARACIÓN: no se guardó la mesa: %', v_r;
  end if;
  return (v_r->>'order_id')::uuid;
end $$;
-- La última fila de la bitácora de esa acción sobre ese turno.
create or replace function pg_temp.audit(p_action text, p_session uuid) returns jsonb language sql as $$
  select detail from public.audit_log where action = p_action and target_id = p_session::text
   order by id desc limit 1;
$$;

-- ---------------------------------------------------------------------
-- 1) La mesa pasa al turno siguiente y la cobra quien la cobre
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_a       uuid := pg_temp.mk_cashier();
  v_b       uuid := pg_temp.mk_cashier();
  v_sa      uuid;
  v_sb      uuid;
  v_t       uuid;
  v_total   numeric;
  v_r       jsonb;
  v_d       jsonb;
  v_session record;
begin
  perform pg_temp.as_user(v_a);
  v_sa := pg_temp.open_shift(20);
  v_t := pg_temp.open_table('PRUEBA D93 mesa que pasa');
  v_total := (select total from public.orders where id = v_t);
  -- La pantalla avisa cuántos pedidos pasan antes de contar.
  v_r := public.my_cash_context();
  if (v_r->'session'->>'open_tabs')::int is distinct from 1 then
    raise exception 'FALLA §1: Mi turno debía avisar 1 pedido sin cobrar: %', v_r->'session';
  end if;
  -- A cuenta lo que hay (el fondo) y el turno se cierra con la mesa abierta.
  v_r := public.submit_cash_count(jsonb_build_object('counted', 20));
  if v_r->>'ok' is distinct from 'true' or v_r->>'closed' is distinct from 'true'
     or (v_r->>'open_tabs')::int is distinct from 1 then
    raise exception 'FALLA §1: con una mesa sin cobrar, el conteo debía cerrar el turno y decir open_tabs = 1: %', v_r;
  end if;
  -- El conteo sigue ciego: ni la diferencia ni si va a revisión.
  if v_r ? 'difference' or v_r ? 'needs_review' then
    raise exception 'FALLA §1: al cerrar, la caja vio la diferencia o la revisión: %', v_r;
  end if;
  select status, expected_cash, counted_cash, forced, needs_review into v_session
    from public.cash_sessions where id = v_sa;
  if v_session.status <> 'closed' or v_session.expected_cash <> 20 or v_session.counted_cash <> 20
     or v_session.forced or v_session.needs_review then
    raise exception 'FALLA §1: el turno de A debía quedar cerrado, cuadrado y sin revisión: %', row_to_json(v_session);
  end if;
  -- La bitácora del cierre anota cuántos pasan y cuáles.
  v_d := pg_temp.audit('cash.session_closed', v_sa);
  if (v_d->>'open_tabs')::int is distinct from 1
     or v_d->'open_tab_ids' is distinct from jsonb_build_array(v_t) then
    raise exception 'FALLA §1: la bitácora del cierre debía traer open_tabs = 1 y la mesa en open_tab_ids: %', v_d;
  end if;
  if (select payment_status from public.orders where id = v_t) <> 'pendiente' then
    raise exception 'FALLA §1: la mesa cambió al cerrar el turno';
  end if;

  -- B, en su turno, cobra la mesa: entra en el turno de B.
  perform pg_temp.as_user(v_b);
  v_sb := pg_temp.open_shift(30);
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_t, 'from', 'pendiente',
                                                   'payment_method', 'efectivo'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §1: B no pudo cobrar la mesa que pasó a su turno: %', v_r;
  end if;
  if (select cash_session_id from public.orders where id = v_t) is distinct from v_sb then
    raise exception 'FALLA §1: el cobro de la mesa no entró en el turno de B';
  end if;
  if public.cash_expected(v_sb) <> 30 + v_total then
    raise exception 'FALLA §1: lo esperado de B debía ser 30 + % y es %', v_total, public.cash_expected(v_sb);
  end if;
  if (select expected_cash from public.cash_sessions where id = v_sa) <> 20 then
    raise exception 'FALLA §1: el turno cerrado de A cambió al cobrar B';
  end if;
  -- La mesa era de A: en el turno de B no cuenta como un pedido suyo sin cobrar.
  if public.cash_open_tabs(v_sb) <> 0 then
    raise exception 'FALLA §1: la mesa de A cuenta en el turno de B';
  end if;
  raise notice 'OK §1: con una mesa sin cobrar, A cuenta y cierra (open_tabs = 1, en la bitácora con su id); B la cobra en su turno y entra en lo esperado de B';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Guardia: la cobra quien la cobre (pasa con y sin la migración)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_a     uuid := pg_temp.mk_cashier();
  v_b     uuid := pg_temp.mk_cashier();
  v_sa    uuid;
  v_sb    uuid;
  v_t     uuid;
  v_total numeric;
  v_r     jsonb;
begin
  perform pg_temp.as_user(v_a);
  v_sa := pg_temp.open_shift(20);
  v_t := pg_temp.open_table('PRUEBA D93 mesa de A');
  v_total := (select total from public.orders where id = v_t);
  perform pg_temp.as_user(v_b);
  v_sb := pg_temp.open_shift(30);
  v_r := public.confirm_payment(jsonb_build_object('order_id', v_t, 'from', 'pendiente',
                                                   'payment_method', 'efectivo'));
  if v_r->>'ok' is distinct from 'true'
     or (select cash_session_id from public.orders where id = v_t) is distinct from v_sb
     or public.cash_expected(v_sb) <> 30 + v_total or public.cash_expected(v_sa) <> 20 then
    raise exception 'FALLA §2: la mesa de A cobrada por B debía entrar en el turno de B y no en el de A: % (B %, A %)',
      v_r, public.cash_expected(v_sb), public.cash_expected(v_sa);
  end if;
  raise notice 'OK §2: la mesa de A que cobra B entra en el turno de B; lo esperado de A no cambia';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) El cierre forzado dice y anota los pedidos que pasan
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_a   uuid := pg_temp.mk_cashier();
  v_sup uuid := pg_temp.mk_staff(array['cash.supervise']);
  v_sa  uuid;
  v_t   uuid;
  v_r   jsonb;
  v_d   jsonb;
begin
  perform pg_temp.as_user(v_a);
  v_sa := pg_temp.open_shift(20);
  v_t := pg_temp.open_table('PRUEBA D93 mesa del forzado');
  perform pg_temp.as_user(v_sup);
  v_r := public.close_cash_session(jsonb_build_object('session_id', v_sa, 'counted', 20,
                                                      'note', 'PRUEBA D93 se fue sin cerrar'));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'open_tabs')::int is distinct from 1 then
    raise exception 'FALLA §3: el cierre forzado debía cerrar y decir open_tabs = 1: %', v_r;
  end if;
  v_d := pg_temp.audit('cash.session_forced', v_sa);
  if (v_d->>'open_tabs')::int is distinct from 1
     or v_d->'open_tab_ids' is distinct from jsonb_build_array(v_t) then
    raise exception 'FALLA §3: la bitácora del cierre forzado debía traer la mesa: %', v_d;
  end if;
  if not (select forced and needs_review from public.cash_sessions where id = v_sa) then
    raise exception 'FALLA §3: el cierre forzado debía quedar por revisar';
  end if;
  raise notice 'OK §3: el cierre forzado con una mesa abierta dice open_tabs = 1 y la anota en la bitácora';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Guardia: un movimiento esperando autorización sigue sin dejar contar
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_a  uuid := pg_temp.mk_cashier();
  v_sa uuid;
  v_r  jsonb;
begin
  -- El umbral de fábrica (50), aunque la base tenga otro.
  delete from public.app_settings where key = 'cash_approval_threshold';
  perform pg_temp.as_user(v_a);
  v_sa := pg_temp.open_shift(100);
  v_r := public.register_cash_movement(jsonb_build_object('kind', 'withdrawal', 'amount', 80,
                                                          'reason', 'PRUEBA D93 retiro grande'));
  if not coalesce((v_r->>'needs_approval')::boolean, false) then
    raise exception 'PREPARACIÓN §4: el retiro de 80 debía esperar autorización: %', v_r;
  end if;
  v_r := public.submit_cash_count(jsonb_build_object('counted', 100));
  if v_r->>'error' is distinct from 'invalid_state'
     or v_r->>'message' is distinct from 'Hay un movimiento esperando autorización.' then
    raise exception 'FALLA §4: con un movimiento por autorizar el conteo debía responder invalid_state: %', v_r;
  end if;
  if exists (select 1 from public.cash_counts where session_id = v_sa)
     or (select status from public.cash_sessions where id = v_sa) <> 'open' then
    raise exception 'FALLA §4: el conteo rechazado dejó un intento o cerró el turno';
  end if;
  raise notice 'OK §4: un movimiento esperando autorización sigue sin dejar contar la caja';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) Qué pedidos pasan al turno siguiente
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_a     uuid := pg_temp.mk_cashier();
  v_other uuid := pg_temp.mk_cashier();
  v_sa    uuid;
  v_early uuid;
  v_t1    uuid;
  v_t2    uuid;
  v_ids   uuid[];
  v_r     jsonb;
begin
  perform pg_temp.as_user(v_a);
  v_early := pg_temp.open_table('PRUEBA D93 de antes');
  v_sa := pg_temp.open_shift(20);
  v_t1 := pg_temp.open_table('PRUEBA D93 primera');
  v_t2 := pg_temp.open_table('PRUEBA D93 segunda');
  -- Las horas, a mano y sin disparadores: el turno abrió hace una hora, lo de
  -- antes es de hace dos (no cuenta) y la primera mesa, de hace media.
  perform pg_temp.as_user(null);
  set local session_replication_role = replica;
  update public.cash_sessions set opened_at = now() - interval '1 hour' where id = v_sa;
  update public.orders set created_at = now() - interval '2 hours' where id = v_early;
  update public.orders set created_at = now() - interval '30 minutes' where id = v_t1;
  -- Ni lo cobrado, ni lo cancelado, ni lo de otra persona, ni una reserva para
  -- dentro de 10 días (F-138).
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total,
                             branch_id, created_by, created_at, table_number)
  values ('PRUEBA D93 cobrada', 'restaurante', 'efectivo', 'pagada', 'preparando', 7, 7,
          public.default_branch_id(), v_a, now() - interval '20 minutes', 2),
         ('PRUEBA D93 cancelada', 'restaurante', 'efectivo', 'pendiente', 'cancelada', 7, 7,
          public.default_branch_id(), v_a, now() - interval '20 minutes', 3),
         ('PRUEBA D93 de otra persona', 'restaurante', 'efectivo', 'pendiente', 'preparando', 7, 7,
          public.default_branch_id(), v_other, now() - interval '20 minutes', 4);
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status, subtotal, total,
                             branch_id, created_by, created_at, reservation_at, people_count)
  values ('PRUEBA D93 reserva', 'reserva', 'transferencia', 'pendiente', 'nueva', 30, 30,
          public.default_branch_id(), v_a, now() - interval '20 minutes', now() + interval '10 days', 2);
  set local session_replication_role = origin;
  v_ids := public.cash_open_tab_ids(v_sa);
  if v_ids is distinct from array[v_t1, v_t2] then
    raise exception 'FALLA §5: debían pasar la primera y la segunda mesa, en ese orden, y pasan %', v_ids;
  end if;
  if public.cash_open_tabs(v_sa) <> 2 then
    raise exception 'FALLA §5: cash_open_tabs debía ser la cuenta de cash_open_tab_ids (2) y es %',
      public.cash_open_tabs(v_sa);
  end if;
  -- Sin pedidos que pasen, la lista va vacía y la cuenta en 0.
  perform pg_temp.as_user(v_other);
  if public.cash_open_tab_ids(pg_temp.open_shift(5)) <> '{}'::uuid[] then
    raise exception 'FALLA §5: un turno sin pedidos debía dar la lista vacía';
  end if;
  perform pg_temp.as_user(v_a);
  v_r := public.submit_cash_count(jsonb_build_object('counted', 20));
  if (v_r->>'open_tabs')::int is distinct from 2 then
    raise exception 'FALLA §5: el cierre debía decir open_tabs = 2: %', v_r;
  end if;
  raise notice 'OK §5: pasan los pedidos de la persona desde que abrió, sin cobrar ni cancelar y sin la reserva para otro día; cash_open_tabs es su cuenta';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) Los permisos
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_bad text;
begin
  select string_agg(format('%s/%s=%s', f, r, has_function_privilege(r, f, 'execute')), ', ') into v_bad
    from (values ('public.cash_open_tab_ids(uuid)', 'anon', false),
                 ('public.cash_open_tab_ids(uuid)', 'authenticated', false),
                 ('public.cash_open_tabs(uuid)', 'anon', false),
                 ('public.cash_open_tabs(uuid)', 'authenticated', false),
                 ('public.cash_close(uuid, numeric, boolean)', 'anon', false),
                 ('public.cash_close(uuid, numeric, boolean)', 'authenticated', false),
                 ('public.submit_cash_count(jsonb)', 'anon', false),
                 ('public.submit_cash_count(jsonb)', 'authenticated', true)) as t(f, r, expected)
   where has_function_privilege(r, f, 'execute') is distinct from expected;
  if v_bad is not null then
    raise exception 'FALLA §6: permisos distintos de los esperados: %', v_bad;
  end if;
  if exists (select 1 from pg_proc p
              where p.oid = 'public.cash_open_tab_ids(uuid)'::regprocedure
                and (not p.prosecdef or not ('search_path=public' = any(coalesce(p.proconfig, '{}'))))) then
    raise exception 'FALLA §6: cash_open_tab_ids debía ser security definer con search_path = public';
  end if;
  raise notice 'OK §6: cash_open_tab_ids es interna (sin EXECUTE para anon ni authenticated) y los permisos de la caja siguen iguales';
end $$;
rollback;
