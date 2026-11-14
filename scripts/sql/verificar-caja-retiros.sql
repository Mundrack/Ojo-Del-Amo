-- =====================================================================
-- F-137 · Las salidas y los retiros se suman por turno, y el fondo se
-- compara con el conteo anterior de la caja (migración 20261027230000,
-- docs/02) · pruebas como postgres (CI). Cada bloque va en una transacción
-- que se deshace: la caja, el módulo encendido, las cuentas y los turnos.
--
-- 1) Tres retiros de 20 con el umbral en 50: los dos primeros no piden
--    autorización y el tercero sí (suman 60); una entrada no suma; uno
--    rechazado deja de contar; uno solo de más de 50, como siempre.
-- 2) El fondo: el primer turno de una caja no tiene con qué compararse; el
--    siguiente anota la diferencia con lo contado al cerrar el anterior y,
--    distinta de 0, al cerrarse queda «Por revisar» aunque cuadre. Igual al
--    conteo, no.
-- 3) D118 §2 (lote 6; migración 20261104135000): una salida o un retiro que
--    dejaría lo esperado del turno bajo 0 lo autoriza otra persona, aunque
--    no pase el umbral; mientras espera, lo esperado no lo cuenta y la
--    respuesta no dice cuánto hay. Llevarlo justo a 0 no pide nada, y una
--    entrada tampoco. Autorizado, cuenta. Sin la migración, falla (la salida
--    y, desde la verificación, también el retiro).
-- 4) D118 §2, quien autoriza (verificación; migración 20261104137000): en
--    my_cash_context, cada salida o retiro por autorizar dice si, autorizado
--    ahora, dejaría lo esperado bajo 0 (over_expected; justo 0 no, una
--    entrada no) y se calcula al leer. La caja no recibe el dato. Sin la
--    migración, falla.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1')::text, true);
$$;
-- Personal con permiso de caja en la sucursal principal.
create or replace function pg_temp.mk_cashier() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid;
begin
  insert into auth.users (id, email) values (v_id, 'f137-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA caja', 'f137-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA caja ' || v_id) returning id into v_role;
  insert into public.role_permissions (role_id, permission_key) values (v_role, 'cash.operate');
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, v_role, (select id from public.branches where is_default));
  return v_id;
end $$;
-- Una caja nueva en la sucursal principal, con la Caja encendida.
create or replace function pg_temp.mk_register() returns uuid language plpgsql as $$
declare v_id uuid;
begin
  update public.module_switches set enabled = true where key = 'module_caja';
  insert into public.cash_registers (branch_id, name, kind, active)
  values ((select id from public.branches where is_default), 'PRUEBA F-137 ' || gen_random_uuid(), 'pos', true)
  returning id into v_id;
  return v_id;
end $$;
create or replace function pg_temp.move(p_kind text, p_amount numeric) returns jsonb language sql as $$
  select public.register_cash_movement(jsonb_build_object('kind', p_kind, 'amount', p_amount, 'reason', 'PRUEBA F-137'));
$$;

-- 1) Las salidas y los retiros se suman ------------------------------------------
begin;
do $$
declare
  v_reg  uuid := pg_temp.mk_register();
  v_cash uuid := pg_temp.mk_cashier();
  v_r    jsonb;
  v_id   uuid;
begin
  -- El umbral de fábrica (50), aunque la base local tenga otro.
  delete from public.app_settings where key = 'cash_approval_threshold';
  perform pg_temp.as_user(v_cash);
  v_r := public.open_cash_session(jsonb_build_object('register_id', v_reg, 'opening_float', 50));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §1: no abrió el turno: %', v_r;
  end if;
  if (pg_temp.move('withdrawal', 20)->>'needs_approval')::boolean
     or (pg_temp.move('out', 20)->>'needs_approval')::boolean then
    raise exception 'FALLA §1: 20 y 20 (40) no deben pedir autorización';
  end if;
  v_r := pg_temp.move('withdrawal', 20);
  if not (v_r->>'needs_approval')::boolean or not (v_r->>'summed')::boolean then
    raise exception 'FALLA §1: el tercer retiro (60 en el turno) debe pedir autorización por la suma: %', v_r;
  end if;
  -- Una entrada no es una salida: va por su monto, como antes.
  if (pg_temp.move('in', 30)->>'needs_approval')::boolean then
    raise exception 'FALLA §1: una entrada de 30 no suma con las salidas';
  end if;
  -- Si se rechaza el retiro pendiente, deja de contar.
  v_id := (v_r->>'id')::uuid;
  update public.cash_movements set rejected_at = now() where id = v_id;
  if (pg_temp.move('out', 5)->>'needs_approval')::boolean then
    raise exception 'FALLA §1: con el retiro rechazado el turno suma 45: no debe pedir autorización';
  end if;
  v_r := pg_temp.move('out', 10);
  if not (v_r->>'needs_approval')::boolean then
    raise exception 'FALLA §1: 45 + 10 pasa de 50 y debe pedir autorización';
  end if;
  -- Uno solo de más de 50, por su monto (no por la suma).
  v_r := pg_temp.move('in', 51);
  if not (v_r->>'needs_approval')::boolean or (v_r->>'summed')::boolean then
    raise exception 'FALLA §1: una entrada de 51 pide autorización por su monto: %', v_r;
  end if;
  raise notice 'OK §1: las salidas y los retiros del turno se suman (sin los rechazados): pasado el umbral, piden autorización; las entradas van por su monto';
end $$;
rollback;

-- 2) El fondo frente al conteo anterior de la misma caja ---------------------------
begin;
do $$
declare
  v_reg  uuid := pg_temp.mk_register();
  v_cash uuid := pg_temp.mk_cashier();
  v_r    jsonb;
  v_s    uuid;
begin
  perform pg_temp.as_user(v_cash);
  -- Primer turno de esta caja: no hay con qué comparar.
  v_r := public.open_cash_session(jsonb_build_object('register_id', v_reg, 'opening_float', 50));
  v_s := (v_r->>'id')::uuid;
  if v_r ? 'float_gap' and v_r->'float_gap' <> 'null'::jsonb then
    raise exception 'FALLA §2: el primer turno no tiene turno anterior: %', v_r;
  end if;
  v_r := public.submit_cash_count(jsonb_build_object('counted', 50));
  if (v_r->>'closed')::boolean is not true or (select needs_review from public.cash_sessions where id = v_s) then
    raise exception 'FALLA §2: el primer turno cuadra y no queda por revisar: %', v_r;
  end if;
  -- En una sola transacción los cierres llevan la misma hora (now()) y el
  -- desempate por id es al azar (F-173): este cierre va un minuto antes.
  update public.cash_sessions set closed_at = closed_at - interval '1 minute' where id = v_s;
  -- Se abre con 40 lo que cerró con 50: queda la diferencia y, al cerrar, por revisar.
  v_r := public.open_cash_session(jsonb_build_object('register_id', v_reg, 'opening_float', 40));
  v_s := (v_r->>'id')::uuid;
  if (v_r->>'float_gap')::numeric is distinct from -10 then
    raise exception 'FALLA §2: el fondo de 40 frente a 50 contados debe dejar -10: %', v_r;
  end if;
  v_r := public.submit_cash_count(jsonb_build_object('counted', 40));
  if (v_r->>'closed')::boolean is not true
     or (select needs_review from public.cash_sessions where id = v_s) is not true then
    raise exception 'FALLA §2: con el fondo distinto, el turno queda por revisar aunque cuadre: %', v_r;
  end if;
  -- Igual a lo contado: sin diferencia y sin revisión.
  v_r := public.open_cash_session(jsonb_build_object('register_id', v_reg, 'opening_float', 40));
  v_s := (v_r->>'id')::uuid;
  if (v_r->>'float_gap')::numeric is distinct from 0 then
    raise exception 'FALLA §2: el fondo igual al conteo deja 0: %', v_r;
  end if;
  v_r := public.submit_cash_count(jsonb_build_object('counted', 40));
  if (select needs_review from public.cash_sessions where id = v_s) then
    raise exception 'FALLA §2: con el fondo igual y cuadrado no queda por revisar';
  end if;
  raise notice 'OK §2: el fondo se compara con lo contado al cerrar el turno anterior de la caja; distinto, el turno queda por revisar';
end $$;
rollback;

-- 3) Una salida mayor que lo que el turno debería tener se autoriza ----------------
begin;
do $$
declare
  v_reg   uuid := pg_temp.mk_register();
  v_cash  uuid := pg_temp.mk_cashier();
  v_owner uuid := gen_random_uuid();
  v_s     uuid;
  v_r     jsonb;
begin
  -- El umbral de fábrica (50), aunque la base local tenga otro.
  delete from public.app_settings where key = 'cash_approval_threshold';
  insert into auth.users (id, email) values (v_owner, 'd118-dueno-' || v_owner || '@ci.test');
  update public.profiles set role = 'admin' where id = v_owner;
  perform pg_temp.as_user(v_cash);
  v_r := public.open_cash_session(jsonb_build_object('register_id', v_reg, 'opening_float', 20));
  v_s := (v_r->>'id')::uuid;
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §3: no abrió el turno: %', v_r;
  end if;
  -- 20 de fondo y un retiro de 15: quedan 5, sin autorización (como siempre).
  if (pg_temp.move('withdrawal', 15)->>'needs_approval')::boolean then
    raise exception 'FALLA §3: un retiro de 15 con 20 en el turno no pide autorización';
  end if;
  -- Una salida de 10 (25 en el turno, bajo el umbral) dejaría -5: la autoriza otra persona.
  v_r := pg_temp.move('out', 10);
  if not coalesce((v_r->>'needs_approval')::boolean, false) or (v_r->>'summed')::boolean
     or (select array_agg(k order by k) from jsonb_object_keys(v_r) k) <> array['id', 'needs_approval', 'ok', 'summed'] then
    raise exception 'FALLA §3: una salida que deja lo esperado bajo 0 pide autorización, sin decir cuánto hay: %', v_r;
  end if;
  if public.cash_expected(v_s) <> 5 then
    raise exception 'FALLA §3: mientras espera, lo esperado no la cuenta (5): %', public.cash_expected(v_s);
  end if;
  if (select detail->>'over_expected' from public.audit_log
       where action = 'cash.movement_registered' and target_id = v_r->>'id') is distinct from 'true' then
    raise exception 'FALLA §3: la bitácora anota over_expected para quien revisa';
  end if;
  -- Un retiro también (verificación): con la salida todavía por autorizar y
  -- 5 esperados, uno de 6 (31 en el turno, bajo el umbral) la pide.
  v_r := pg_temp.move('withdrawal', 6);
  if not coalesce((v_r->>'needs_approval')::boolean, false) or (v_r->>'summed')::boolean then
    raise exception 'FALLA §3: un retiro que deja lo esperado bajo 0 pide autorización: %', v_r;
  end if;
  if public.cash_expected(v_s) <> 5 then
    raise exception 'FALLA §3: mientras espera, lo esperado no cuenta el retiro (5): %', public.cash_expected(v_s);
  end if;
  -- Justo hasta 0, no; una entrada, tampoco. (Primero el movimiento y después
  -- la cuenta: en un OR, Postgres no promete el orden.)
  v_r := pg_temp.move('withdrawal', 5);
  if (v_r->>'needs_approval')::boolean or public.cash_expected(v_s) <> 0 then
    raise exception 'FALLA §3: un retiro que deja lo esperado en 0 no pide autorización: % (%)', v_r, public.cash_expected(v_s);
  end if;
  if (pg_temp.move('in', 3)->>'needs_approval')::boolean then
    raise exception 'FALLA §3: una entrada de 3 no pide autorización';
  end if;
  -- Autorizada por el dueño, cuenta (es su decisión).
  perform pg_temp.as_user(v_owner);
  v_r := public.decide_cash_movement(jsonb_build_object('id', (select id from public.cash_movements
                                                               where session_id = v_s and kind = 'out'),
                                                        'approve', true));
  if v_r->>'ok' is distinct from 'true' or public.cash_expected(v_s) <> -7 then
    raise exception 'FALLA §3: autorizada, la salida cuenta (-7): % / %', v_r, public.cash_expected(v_s);
  end if;
  raise notice 'OK §3: una salida o un retiro que deja lo esperado del turno bajo 0 pide autorización aunque no pase el umbral, sin decir cuánto hay; mientras espera no cuenta; hasta 0 y las entradas no piden nada; autorizada, cuenta';
end $$;
rollback;

-- 4) Quien autoriza ve si la salida deja lo esperado bajo 0 ------------------------
begin;
do $$
declare
  v_reg   uuid := pg_temp.mk_register();
  v_cash  uuid := pg_temp.mk_cashier();
  v_owner uuid := gen_random_uuid();
  v_ctx   jsonb;
  v_got   text;
begin
  -- El umbral de fábrica (50), aunque la base local tenga otro.
  delete from public.app_settings where key = 'cash_approval_threshold';
  insert into auth.users (id, email) values (v_owner, 'd118-dueno-' || v_owner || '@ci.test');
  update public.profiles set role = 'admin' where id = v_owner;
  perform pg_temp.as_user(v_cash);
  if public.open_cash_session(jsonb_build_object('register_id', v_reg, 'opening_float', 60))->>'ok'
     is distinct from 'true' then
    raise exception 'FALLA §4: no abrió el turno';
  end if;
  -- Con 60 esperados, cuatro que pasan el umbral por su monto: un retiro de
  -- 55 (quedan 5), una salida de 60 (justo 0), una de 61 (bajo 0) y una
  -- entrada de 70.
  perform pg_temp.move('withdrawal', 55);
  perform pg_temp.move('out', 60);
  perform pg_temp.move('out', 61);
  perform pg_temp.move('in', 70);
  -- La caja no recibe el dato: ni en su turno ni en la lista (no es suya).
  v_ctx := public.my_cash_context();
  if jsonb_array_length(v_ctx->'approvals') <> 0
     or exists (select 1 from jsonb_array_elements(v_ctx->'session'->'movements') m where m ? 'over_expected') then
    raise exception 'FALLA §4: la caja no debía ver over_expected: %', v_ctx;
  end if;
  -- Quien autoriza (el dueño) lo ve en cada fila, sin lo esperado.
  perform pg_temp.as_user(v_owner);
  v_ctx := public.my_cash_context();
  v_got := (select string_agg(format('%s %s %s', a->>'kind', (a->>'amount')::numeric, a->>'over_expected'), ', '
                              order by (a->>'amount')::numeric)
              from jsonb_array_elements(v_ctx->'approvals') a);
  if v_got is distinct from 'withdrawal 55.00 false, out 60.00 false, out 61.00 true, in 70.00 false' then
    raise exception 'FALLA §4: quien autoriza debía ver over_expected en cada fila: %', v_got;
  end if;
  -- Se calcula al leer: autorizado el retiro (quedan 5), la salida de 60 ya
  -- dejaría lo esperado bajo 0.
  if public.decide_cash_movement(jsonb_build_object(
       'id', (select m.id from public.cash_movements m join public.cash_sessions s on s.id = m.session_id
               where s.cash_register_id = v_reg and m.kind = 'withdrawal'),
       'approve', true))->>'ok' is distinct from 'true' then
    raise exception 'FALLA §4: no se autorizó el retiro';
  end if;
  v_ctx := public.my_cash_context();
  v_got := (select string_agg(format('%s %s %s', a->>'kind', (a->>'amount')::numeric, a->>'over_expected'), ', '
                              order by (a->>'amount')::numeric)
              from jsonb_array_elements(v_ctx->'approvals') a);
  if v_got is distinct from 'out 60.00 true, out 61.00 true, in 70.00 false' then
    raise exception 'FALLA §4: con el retiro autorizado, la salida de 60 deja lo esperado bajo 0: %', v_got;
  end if;
  raise notice 'OK §4: quien autoriza ve en cada salida o retiro por autorizar si, autorizado ahora, deja lo esperado del turno bajo 0 (justo 0 no; una entrada no); la caja no lo ve';
end $$;
rollback;
