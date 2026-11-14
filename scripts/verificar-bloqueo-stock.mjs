#!/usr/bin/env node
/**
 * El orden global de los bloqueos del inventario, con dos sesiones a la vez
 * (B9.1, F-16a; migración 20261027110000). La tarea de vencidos cancela su
 * tanda de pedidos en una transacción; aquí la tanda tiene dos pedidos: el
 * primero devolvió el insumo «alto» y el segundo el «bajo» (por id), al
 * revés que un pedido nuevo que lleva los dos:
 *
 *   N: bloquea el insumo bajo, como create_order (en orden de id), y espera a
 *      que la tarea esté esperando un insumo; recién entonces bloquea el alto
 *      y confirma.
 *   T: cuando N tiene el bajo, cancela la tanda (cancel_unpaid_batch, lo que
 *      llama cancel_expired_unpaid).
 *
 * Con los insumos de toda la tanda bloqueados en orden de id antes de
 * devolver nada, T espera el bajo sin tener el alto, N termina y T cancela
 * los dos pedidos. Si la tanda vuelve a devolver pedido por pedido, T tiene
 * el alto cuando N lo pide y espera el bajo: Postgres corta a uno (deadlock)
 * y la prueba falla. Al final borra lo sembrado, pase lo que pase.
 *
 * Desde D117 (parte 19) hace además una segunda: un ajuste a la cantidad
 * contada mientras se confirma una venta del mismo insumo deja lo contado
 * (adjust_stock bloquea el insumo en una sentencia y lee el saldo de la
 * sucursal en la siguiente). Y la siembra sin disparadores de la primera
 * pone también los saldos de la principal (D117: inventory_apply no los
 * inventa).
 *
 * Solo contra el Supabase local (`scripts/dos-sesiones.mjs`): mientras corre
 * siembra dos insumos y dos pedidos vencidos.
 */
import { randomUUID } from "node:crypto";
import {
  WAIT_S,
  holderIsWaiting,
  localPsql,
  runTogether,
  signalHeld,
  signalKey,
  waitFor,
} from "./dos-sesiones.mjs";

const psql = localPsql("Esta prueba siembra dos insumos y dos pedidos vencidos");

/** Dos insumos ordenados por id (el uuid en minúsculas se ordena como su texto). */
const [LOW, HIGH] = [randomUUID(), randomUUID()].sort();
/** Los pedidos de la tanda, en el orden en que la tarea los cancela (el más viejo primero). */
const FIRST = randomUUID();
const SECOND = randomUUID();
/** Lo que había de cada insumo y lo que cada pedido descontó. */
const STOCK = 10;
const USED = 1;
/** Los candados de aviso: N, con el insumo bajo; T, al empezar (así N sabe cuál es su proceso). */
const SIGNAL_N = `bloqueo-stock-n:${FIRST}`;
const SIGNAL_T = `bloqueo-stock-t:${FIRST}`;

const SETUP = `
\\set ON_ERROR_STOP on
begin;
do $$
begin
  -- Tal cual, sin disparadores: en Supabase, postgres solo cambia
  -- session_replication_role con set local dentro de plpgsql.
  set local session_replication_role = replica;
  insert into public.inventory_items (id, name, unit, quantity)
  values ('${LOW}', 'CI F-16a insumo bajo', 'unidad', ${STOCK}),
         ('${HIGH}', 'CI F-16a insumo alto', 'unidad', ${STOCK});
  -- D117: sin disparadores el insumo no nace con su saldo en la principal
  -- (inventory_item_lifecycle): se siembra aquí, como lo dejaría el alta.
  insert into public.inventory_stock (inventory_item_id, branch_id, quantity)
  values ('${LOW}', public.default_branch_id(), ${STOCK}),
         ('${HIGH}', public.default_branch_id(), ${STOCK});
  insert into public.orders (id, customer_name, order_type, payment_method, payment_status, status,
                             subtotal, total, branch_id, stock_consumed, created_at, state_changed_at)
  values ('${FIRST}', 'CI F-16a primero', 'para_llevar', 'efectivo', 'pendiente', 'nueva', 9, 9,
          public.default_branch_id(), jsonb_build_object('${HIGH}', ${USED}),
          '2000-01-01 00:00:00+00', '2000-01-01 00:00:00+00'),
         ('${SECOND}', 'CI F-16a segundo', 'para_llevar', 'efectivo', 'pendiente', 'nueva', 9, 9,
          public.default_branch_id(), jsonb_build_object('${LOW}', ${USED}),
          '2000-01-01 00:00:01+00', '2000-01-01 00:00:01+00');
  set local session_replication_role = origin;
end $$;
commit;
`;

const SESSION_N = `
\\set ON_ERROR_STOP on
set lock_timeout = '${WAIT_S}s';
begin;
select 1 from public.inventory_items where id = '${LOW}' for update;
select pg_advisory_xact_lock(${signalKey(SIGNAL_N)});
do $$
declare
  v_until timestamptz := clock_timestamp() + make_interval(secs => ${WAIT_S});
begin
  ${waitFor(holderIsWaiting(SIGNAL_T), "la tarea no llegó a esperar un insumo")}
end $$;
select 1 from public.inventory_items where id = '${HIGH}' for update;
commit;
`;

const SESSION_T = `
\\set ON_ERROR_STOP on
set lock_timeout = '${WAIT_S}s';
do $$
declare
  v_until timestamptz := clock_timestamp() + make_interval(secs => ${WAIT_S});
  v_n     int;
begin
  perform pg_advisory_xact_lock(${signalKey(SIGNAL_T)});
  ${waitFor(signalHeld(SIGNAL_N), "el pedido nuevo no tomó su insumo")}
  v_n := public.cancel_unpaid_batch(array['${FIRST}', '${SECOND}']::uuid[],
                                    array['CI F-16a nota del primero', 'CI F-16a nota del segundo']);
  if v_n is distinct from 2 then
    raise exception 'FALLA bloqueo: la tanda canceló % de 2 pedidos (el otro, en automation_notices)', v_n;
  end if;
end $$;
`;

const ORDERS = `array['${FIRST}', '${SECOND}']::uuid[]`;
const ITEMS = `array['${LOW}', '${HIGH}']::uuid[]`;
/** Los dos pedidos cancelados, lo descontado de vuelta en cada insumo y ningún aviso de la tarea. */
const OUTCOME = `
select (select string_agg(status::text, ' ' order by created_at) from public.orders where id = any (${ORDERS}))
    || ' ' || (select bool_and(quantity = ${STOCK + USED})::text from public.inventory_items
                where id = any (${ITEMS}))
    || ' ' || (select count(*) from public.automation_notices where ref_id = any (${ORDERS}));
`;
const EXPECTED = "cancelada cancelada true 0";

const CLEANUP = `
\\set ON_ERROR_STOP on
begin;
do $$
begin
  set local session_replication_role = replica;
  delete from public.order_events where order_id = any (${ORDERS});
  delete from public.automation_notices where ref_id = any (${ORDERS});
  delete from public.inventory_movements where inventory_item_id = any (${ITEMS});
  -- D117: sin disparadores no corre la cascada: los saldos por sucursal, antes que el insumo.
  delete from public.inventory_stock where inventory_item_id = any (${ITEMS});
  delete from public.orders where id = any (${ORDERS});
  delete from public.inventory_items where id = any (${ITEMS});
  delete from public.audit_log where target_id in ('${FIRST}', '${SECOND}', '${LOW}', '${HIGH}');
  set local session_replication_role = origin;
end $$;
commit;
`;

/*
 * D117 (parte 19): el ajuste a la cantidad contada bloquea el insumo ANTES de
 * leer el saldo. Hay 12; la venta V tiene el insumo y espera a que el ajuste
 * A esté esperando un bloqueo; recién entonces vende 1 y confirma. A cuenta
 * 10: con el bloqueo antes de leer, espera, lee 11 y deja 10. Si vuelve a
 * leer sin bloquear (adjust_stock v2), calcula 10 − 12 = −2 con el saldo de
 * antes de la venta y deja 9; lo mismo si lee el saldo de la sucursal en la
 * misma sentencia que bloquea: esa sentencia solo refresca la fila bloqueada
 * del insumo, no inventory_stock.
 */
const ADJ_ITEM = randomUUID();
const ADJ_OWNER = randomUUID();
const ADJ_START = 12;
const ADJ_SOLD = 1;
const ADJ_COUNTED = 10;
const SIGNAL_V = `bloqueo-ajuste-v:${ADJ_ITEM}`;
const SIGNAL_A = `bloqueo-ajuste-a:${ADJ_ITEM}`;

const ADJ_SETUP = `
\\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email) values ('${ADJ_OWNER}', 'bloqueo-ajuste-${ADJ_OWNER}@ci.test');
update public.profiles set role = 'admin' where id = '${ADJ_OWNER}';
insert into public.inventory_items (id, name, unit, quantity, avg_cost)
values ('${ADJ_ITEM}', 'CI D117 insumo contado', 'unidad', ${ADJ_START}, 1);
commit;
`;

const SESSION_V = `
\\set ON_ERROR_STOP on
set lock_timeout = '${WAIT_S}s';
begin;
select 1 from public.inventory_items where id = '${ADJ_ITEM}' for update;
select pg_advisory_xact_lock(${signalKey(SIGNAL_V)});
do $$
declare
  v_until timestamptz := clock_timestamp() + make_interval(secs => ${WAIT_S});
begin
  ${waitFor(holderIsWaiting(SIGNAL_A), "el ajuste no llegó a esperar el insumo")}
end $$;
select public.inventory_apply('${ADJ_ITEM}', 'venta', -${ADJ_SOLD});
commit;
`;

const SESSION_A = `
\\set ON_ERROR_STOP on
set lock_timeout = '${WAIT_S}s';
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', '${ADJ_OWNER}', 'role', 'authenticated', 'aal', 'aal2')::text, false);
do $$
declare
  v_until timestamptz := clock_timestamp() + make_interval(secs => ${WAIT_S});
  v_r     jsonb;
begin
  perform pg_advisory_xact_lock(${signalKey(SIGNAL_A)});
  ${waitFor(signalHeld(SIGNAL_V), "la venta no tomó el insumo")}
  v_r := public.adjust_stock(jsonb_build_object('id', '${ADJ_ITEM}', 'quantity', ${ADJ_COUNTED},
                                                'reason', 'CI D117 conteo'));
  if (v_r->>'ok')::boolean is not true then
    raise exception 'FALLA bloqueo: adjust_stock no ajustó → %', v_r;
  end if;
end $$;
`;

const ADJ_OUTCOME = `select quantity::numeric::text from public.inventory_items where id = '${ADJ_ITEM}';`;

const ADJ_CLEANUP = `
\\set ON_ERROR_STOP on
begin;
delete from auth.users where id = '${ADJ_OWNER}';
do $$
begin
  set local session_replication_role = replica;
  delete from public.inventory_movements where inventory_item_id = '${ADJ_ITEM}';
  delete from public.inventory_stock where inventory_item_id = '${ADJ_ITEM}';
  delete from public.inventory_items where id = '${ADJ_ITEM}';
  delete from public.audit_log where actor = '${ADJ_OWNER}' or target_id in ('${ADJ_ITEM}', '${ADJ_OWNER}');
  set local session_replication_role = origin;
end $$;
commit;
`;

const failures = [];
try {
  const setup = await psql(SETUP);
  if (setup.code !== 0)
    throw new Error(`No se pudo sembrar la tanda de prueba:\n${setup.out.trim()}`);
  failures.push(
    ...(await runTogether(psql, [
      ["N (pedido nuevo)", SESSION_N],
      ["T (tarea de vencidos)", SESSION_T],
    ]))
  );
  const outcome = (await psql(OUTCOME)).out.trim();
  if (outcome !== EXPECTED) {
    failures.push(
      `FALLA bloqueo: los dos pedidos cancelados, cada insumo con ${STOCK + USED} y ningún aviso («${EXPECTED}»); quedó «${outcome}»`
    );
  }
} catch (err) {
  failures.push(err.message);
} finally {
  const clean = await psql(CLEANUP);
  if (clean.code !== 0)
    failures.push(`No se pudo borrar lo sembrado:\n${clean.out.trim()}`);
}
try {
  const setup = await psql(ADJ_SETUP);
  if (setup.code !== 0)
    throw new Error(`No se pudo sembrar el insumo del ajuste:\n${setup.out.trim()}`);
  failures.push(
    ...(await runTogether(psql, [
      ["V (venta)", SESSION_V],
      ["A (ajuste a lo contado)", SESSION_A],
    ]))
  );
  const left = Number((await psql(ADJ_OUTCOME)).out.trim());
  if (left !== ADJ_COUNTED) {
    failures.push(
      `FALLA bloqueo (D117, parte 19): contado ${ADJ_COUNTED} mientras se vendía ${ADJ_SOLD}, el saldo debía quedar en ${ADJ_COUNTED}; quedó ${left}`
    );
  }
} catch (err) {
  failures.push(err.message);
} finally {
  const clean = await psql(ADJ_CLEANUP);
  if (clean.code !== 0)
    failures.push(`No se pudo borrar el insumo del ajuste:\n${clean.out.trim()}`);
}
if (failures.length > 0) {
  console.error(failures.join("\n"));
  process.exit(1);
}
console.log(
  "OK bloqueo: la tanda de vencidos esperó el insumo del pedido nuevo, sin cruzarse; los dos pedidos cancelados y su stock devuelto; y el ajuste a lo contado esperó la venta y dejó lo contado (lo sembrado, borrado)"
);
