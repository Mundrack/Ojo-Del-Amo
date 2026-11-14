#!/usr/bin/env node
/**
 * El candado de `ai_reserve` con dos sesiones a la vez (docs/16 §8, revisión
 * del 2026-10-15, PD-02). `verificar-ia-semanal.sql` corre en una sola
 * conexión, donde el candado no se nota; aquí dos `psql` hacen lo que harían
 * el cron del lunes y un botón del dueño al mismo tiempo:
 *
 *   A: reserva todo lo que queda del tope de la semana (o del mes, si queda
 *      menos), sin confirmar todavía, y espera a que B esté esperando el
 *      candado; recién entonces confirma.
 *   B: espera a que A tenga el candado y pide una reserva mínima (0,0001 USD).
 *      Tiene que esperar a A y después chocar con el tope: lo gastado que lee
 *      ya incluye la reserva de A.
 *
 * Falla si se quita `pg_advisory_xact_lock` (B no espera y entra con el saldo
 * viejo) o si se mueve después de leer lo gastado (B espera, pero con el
 * saldo que leyó antes). Al final borra las filas de prueba, pase lo que pase.
 *
 *   DB_URL=postgresql://… node scripts/verificar-candado-ia.mjs        (la CI)
 *   PSQL_DOCKER=supabase_db_<proyecto> node scripts/verificar-candado-ia.mjs
 *                                    (la laptop sin psql: el del contenedor)
 *
 * Solo contra el Supabase local (127.0.0.1, localhost o su contenedor;
 * `scripts/dos-sesiones.mjs`): escribe en ai_runs mientras corre. DB_URL se
 * pasa por el entorno y nunca se lee de .env.local.
 */
import { WAIT_S, localPsql, runTogether } from "./dos-sesiones.mjs";

const psql = localPsql("Esta prueba escribe en ai_runs");

/** La marca de las filas de esta prueba en ai_runs (se borran al final). */
const STEP = "prueba_candado";
/** La clave del candado por negocio, como la calcula ai_reserve. */
const LOCK_KEY = "hashtextextended('ai_reserve:' || public.current_tenant_id()::text, 0)";
/** ¿Hay en pg_locks un candado de esa clave que cumple `extra`? */
const lockIs = (extra) =>
  `exists (select 1 from pg_locks where locktype = 'advisory' and objsubid = 1
             and ((classid::bigint << 32) | objid::bigint) = ${LOCK_KEY} and ${extra})`;
/** El lunes de la semana en curso en Quito (la semana a la que se anota). */
const WEEK = "(date_trunc('week', now() at time zone 'America/Guayaquil'))::date::text";

const SESSION_A = `
\\set ON_ERROR_STOP on
begin;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
do $$
declare
  -- Todo lo que queda del tope que esté más cerca (el semanal o, desde la
  -- fila 1.8, el mensual), en 4 decimales hacia abajo: cabe justo.
  v_room  numeric := floor(least(public.ai_weekly_cap() - public.ai_spent_this_week(),
                                 public.ai_monthly_cap() - public.ai_spent_this_month())
                           * 10000) / 10000;
  v_until timestamptz := clock_timestamp() + make_interval(secs => ${WAIT_S});
  v_r     jsonb;
begin
  if v_room <= 0 then
    raise exception 'FALLA candado: no queda tope esta semana o este mes para la prueba (%)', v_room;
  end if;
  v_r := public.ai_reserve(jsonb_build_object(
    'week_start', ${WEEK}, 'step', '${STEP}', 'model', 'prueba', 'usd', v_room));
  if (v_r->>'ok')::boolean is not true then
    raise exception 'FALLA candado: la sesión A no pudo reservar → %', v_r;
  end if;
  loop
    exit when ${lockIs("not granted")};
    if clock_timestamp() > v_until then
      raise exception 'FALLA candado: la sesión B no esperó el candado de ai_reserve (¿se quitó pg_advisory_xact_lock?)';
    end if;
    perform pg_sleep(0.05);
  end loop;
end $$;
commit;
`;

const SESSION_B = `
\\set ON_ERROR_STOP on
select set_config('request.jwt.claims', '{"role":"service_role"}', false);
set lock_timeout = '${WAIT_S}s';
do $$
declare
  v_until timestamptz := clock_timestamp() + make_interval(secs => ${WAIT_S});
  v_r     jsonb;
begin
  loop
    exit when ${lockIs("granted and pid <> pg_backend_pid()")};
    if clock_timestamp() > v_until then
      raise exception 'FALLA candado: la sesión A no tomó el candado de ai_reserve';
    end if;
    perform pg_sleep(0.05);
  end loop;
  -- Espera a que A confirme; recién entonces mira lo gastado, que ya trae lo de A.
  v_r := public.ai_reserve(jsonb_build_object(
    'week_start', ${WEEK}, 'step', '${STEP}', 'model', 'prueba', 'usd', 0.0001));
  if v_r->>'error' is distinct from 'tope' then
    raise exception 'FALLA candado: la segunda reserva debía esperar a la primera y chocar con el tope → %', v_r;
  end if;
end $$;
`;

const CLEANUP = `delete from public.ai_runs where step = '${STEP}';`;

const failures = [];
try {
  failures.push(
    ...(await runTogether(psql, [
      ["A", SESSION_A],
      ["B", SESSION_B],
    ]))
  );
} finally {
  const clean = await psql(CLEANUP);
  if (clean.code !== 0)
    failures.push(`No se pudieron borrar las filas de prueba:\n${clean.out.trim()}`);
}
if (failures.length > 0) {
  console.error(failures.join("\n"));
  process.exit(1);
}
console.log(
  "OK candado: la segunda reserva esperó a la primera y chocó con el tope (filas de prueba borradas)"
);
