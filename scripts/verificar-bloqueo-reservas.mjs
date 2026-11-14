#!/usr/bin/env node
/**
 * El orden de los bloqueos en las cuentas de una reserva, con dos sesiones a
 * la vez (B9.1, F-69; migración 20261027100000). Las pruebas SQL corren en
 * una sola conexión, donde dos bloqueos no se cruzan; aquí dos `psql` hacen
 * lo que harían «Agregar platos» y «Cancelar» sobre la misma cuenta al mismo
 * tiempo, en una reserva cuya otra cuenta ya se cobró:
 *
 *   B: bloquea la reserva (como add_order_items) y espera a que A esté
 *      esperando un bloqueo; recién entonces pide el pedido de la cuenta
 *      (como create_order al sumarle platos) y confirma.
 *   A: cuando B tiene la reserva, cancela la cuenta (cancel_order). Es la
 *      última sin cobrar: el cierre automático cierra la reserva.
 *
 * Con el orden de siempre (la reserva antes que el pedido) A espera a B desde
 * el principio y todo pasa: la cuenta queda cancelada y la reserva cerrada.
 * Si cancel_order vuelve a tomar primero el pedido, A lo tiene cuando B lo
 * pide, y A espera la reserva para cerrarla: Postgres corta a uno (deadlock)
 * y la prueba falla. Al final borra lo sembrado, pase lo que pase.
 *
 * Solo contra el Supabase local (`scripts/dos-sesiones.mjs`): mientras corre
 * siembra una reserva con dos cuentas y un dueño de prueba.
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

const psql = localPsql("Esta prueba siembra una reserva y un dueño de prueba");

/** Los ids de lo que se siembra (nuevos en cada corrida; con ellos se borra). */
const ID = {
  owner: randomUUID(),
  session: randomUUID(),
  reservation: randomUUID(),
  paidAccount: randomUUID(),
  openAccount: randomUUID(),
  paidOrder: randomUUID(),
  openOrder: randomUUID(),
};
/** Los candados de aviso: A lo toma al empezar (así B sabe cuál es su proceso); B, con la reserva. */
const SIGNAL_A = `bloqueo-reservas-a:${ID.reservation}`;
const SIGNAL_B = `bloqueo-reservas-b:${ID.reservation}`;

const SETUP = `
\\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email) values ('${ID.owner}', 'bloqueo-reservas-${ID.owner}@ci.test');
update public.profiles set role = 'admin' where id = '${ID.owner}';
-- La sesión viva de la contraseña que cancel_order pide (recent_password_auth).
insert into auth.sessions (id, user_id, created_at, updated_at, aal)
values ('${ID.session}', '${ID.owner}', now(), now(), 'aal1');
do $$
begin
  -- Tal cual, sin disparadores: en Supabase, postgres solo cambia
  -- session_replication_role con set local dentro de plpgsql.
  set local session_replication_role = replica;
  insert into public.reservations (id, branch_id, reserved_at, people_count, holder_name, advance_plan, channel)
  values ('${ID.reservation}', public.default_branch_id(), now() + interval '1 day', 2,
          'CI F-69 reserva', 'ninguno', 'panel');
  insert into public.reservation_accounts (id, reservation_id, position, name)
  values ('${ID.paidAccount}', '${ID.reservation}', 1, 'CI F-69 cobrada'),
         ('${ID.openAccount}', '${ID.reservation}', 2, 'CI F-69 sin cobrar');
  insert into public.orders (id, customer_name, order_type, payment_method, payment_status, status,
                             subtotal, total, branch_id, reservation_account_id, reservation_at, people_count)
  values ('${ID.paidOrder}', 'CI F-69 cobrada', 'reserva', 'efectivo', 'pagada', 'entregado', 9, 9,
          public.default_branch_id(), '${ID.paidAccount}', now() + interval '1 day', 2),
         ('${ID.openOrder}', 'CI F-69 sin cobrar', 'reserva', 'efectivo', 'pendiente', 'nueva', 9, 9,
          public.default_branch_id(), '${ID.openAccount}', now() + interval '1 day', 2);
  set local session_replication_role = origin;
end $$;
commit;
`;

const SESSION_A = `
\\set ON_ERROR_STOP on
set lock_timeout = '${WAIT_S}s';
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', '${ID.owner}', 'role', 'authenticated', 'aal', 'aal2', 'session_id', '${ID.session}',
  'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                              'timestamp', floor(extract(epoch from now()))))
)::text, false);
do $$
declare
  v_until timestamptz := clock_timestamp() + make_interval(secs => ${WAIT_S});
  v_r     jsonb;
begin
  perform pg_advisory_xact_lock(${signalKey(SIGNAL_A)});
  ${waitFor(signalHeld(SIGNAL_B), "la sesión B no tomó la reserva")}
  v_r := public.cancel_order(jsonb_build_object('order_id', '${ID.openOrder}', 'reason_code', 'customer_request'));
  if (v_r->>'ok')::boolean is not true then
    raise exception 'FALLA bloqueo: cancel_order no canceló la cuenta → %', v_r;
  end if;
end $$;
`;

const SESSION_B = `
\\set ON_ERROR_STOP on
set lock_timeout = '${WAIT_S}s';
begin;
select 1 from public.reservations where id = '${ID.reservation}' for update;
select pg_advisory_xact_lock(${signalKey(SIGNAL_B)});
do $$
declare
  v_until timestamptz := clock_timestamp() + make_interval(secs => ${WAIT_S});
begin
  ${waitFor(holderIsWaiting(SIGNAL_A), "la sesión A no llegó a esperar un bloqueo")}
end $$;
select 1 from public.orders where id = '${ID.openOrder}' for update;
commit;
`;

const OUTCOME = `
select coalesce((select status::text from public.orders where id = '${ID.openOrder}'), '-') || ' '
    || coalesce((select status from public.reservations where id = '${ID.reservation}'), '-');
`;

const ORDERS = `array['${ID.paidOrder}', '${ID.openOrder}']::uuid[]`;
const CLEANUP = `
\\set ON_ERROR_STOP on
begin;
delete from auth.sessions where id = '${ID.session}';
delete from auth.users where id = '${ID.owner}';
do $$
begin
  set local session_replication_role = replica;
  delete from public.order_events where order_id = any (${ORDERS});
  delete from public.order_items where order_id = any (${ORDERS});
  delete from public.orders where id = any (${ORDERS});
  delete from public.reservation_accounts where reservation_id = '${ID.reservation}';
  delete from public.reservations where id = '${ID.reservation}';
  delete from public.audit_log
   where actor = '${ID.owner}'
      or target_id in ('${ID.owner}', '${ID.reservation}', '${ID.paidOrder}', '${ID.openOrder}');
  set local session_replication_role = origin;
end $$;
commit;
`;

const failures = [];
try {
  const setup = await psql(SETUP);
  if (setup.code !== 0)
    throw new Error(`No se pudo sembrar la reserva de prueba:\n${setup.out.trim()}`);
  failures.push(
    ...(await runTogether(psql, [
      ["A (cancelar)", SESSION_A],
      ["B (agregar platos)", SESSION_B],
    ]))
  );
  const outcome = (await psql(OUTCOME)).out.trim();
  if (outcome !== "cancelada cerrada") {
    failures.push(
      `FALLA bloqueo: la cuenta debía quedar cancelada y la reserva cerrada; quedó «${outcome}»`
    );
  }
} catch (err) {
  failures.push(err.message);
} finally {
  const clean = await psql(CLEANUP);
  if (clean.code !== 0)
    failures.push(`No se pudo borrar lo sembrado:\n${clean.out.trim()}`);
}
if (failures.length > 0) {
  console.error(failures.join("\n"));
  process.exit(1);
}
console.log(
  "OK bloqueo: cancelar esperó a quien tenía la reserva, sin cruzarse; la cuenta quedó cancelada y la reserva cerrada (lo sembrado, borrado)"
);
