/**
 * Lo puro de la prueba de carga de `create_order` (T4, B9.4): las opciones,
 * las direcciones y los teléfonos de mentira de cada usuario virtual, los
 * percentiles y el resumen. Lo prueba `tests/unit/carga.test.ts`.
 */

/** Usuarios virtuales y pedidos de cada uno: 50 × 2 = el objetivo de 100 pedidos. */
export const DEFAULT_USERS = 50;
export const DEFAULT_ORDERS_PER_USER = 2;
/**
 * El tope global de `create_order` (120 pedidos públicos en 10 minutos): una
 * corrida más grande se frenaría por diseño, no por falta de capacidad.
 */
export const GLOBAL_ORDER_CAP = 120;
/** T5 (B9.4): pedidos de a uno, para medir lo que tarda create_order sin carga. */
export const SEQUENTIAL_ORDERS = 20;
/** El p95 de un pedido de a uno no pasa de 1 s (el objetivo de T5). */
export const SEQUENTIAL_P95_LIMIT_MS = 1000;
/** Direcciones de documentación (RFC 5737, 203.0.113.0/24): nunca son de nadie. */
const TEST_NET_PREFIX = "203.0.113.";
const TEST_NET_HOSTS = 254;
/** Teléfonos de celular de Ecuador inventados: 099 y siete cifras desde 9 000 000. */
const FAKE_PHONE_BASE = 9_000_000;
const PHONE_DIGITS = 7;
const MS_PER_HOUR = 3_600_000;
const PERCENT = 100;

/**
 * Lee `--usuarios N`, `--pedidos N`, `--de-a-uno N` (los de T5; una prueba
 * corta usa menos) y `--guardar`.
 * @param {string[]} argv
 * @returns {{ users: number, ordersPerUser: number, sequential: number, save: boolean }}
 */
export function parseLoadArgs(argv) {
  const options = {
    users: DEFAULT_USERS,
    ordersPerUser: DEFAULT_ORDERS_PER_USER,
    sequential: SEQUENTIAL_ORDERS,
    save: false,
  };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--guardar") options.save = true;
    else if (arg === "--usuarios" || arg === "--pedidos" || arg === "--de-a-uno") {
      const value = Number(argv[++i]);
      if (!Number.isInteger(value) || value < 1)
        throw new Error(`${arg} pide un entero mayor que 0`);
      if (arg === "--usuarios") options.users = value;
      else if (arg === "--pedidos") options.ordersPerUser = value;
      else options.sequential = value;
    } else throw new Error(`Opción desconocida: ${arg}`);
  }
  if (Math.max(options.users, options.sequential) > TEST_NET_HOSTS)
    throw new Error(`Como mucho ${TEST_NET_HOSTS} usuarios (una dirección cada uno)`);
  if (
    options.users * options.ordersPerUser > GLOBAL_ORDER_CAP ||
    options.sequential > GLOBAL_ORDER_CAP
  )
    throw new Error(
      `Como mucho ${GLOBAL_ORDER_CAP} pedidos: es el tope global de create_order en 10 minutos`
    );
  return options;
}

/**
 * La dirección del usuario virtual `i` (desde 0), como la pondría Cloudflare.
 * @param {number} i
 */
export function fakeIp(i) {
  return `${TEST_NET_PREFIX}${i + 1}`;
}

/**
 * El teléfono del usuario virtual `i` (desde 0): cada uno con su tope por hora.
 * @param {number} i
 */
export function fakePhone(i) {
  return `099${String(FAKE_PHONE_BASE + i).padStart(PHONE_DIGITS, "0")}`;
}

/**
 * El percentil `p` (0–100) de una lista ordenada, por el rango más cercano.
 * @param {number[]} sorted
 * @param {number} p
 */
export function percentile(sorted, p) {
  if (sorted.length === 0) return 0;
  const rank = Math.ceil((p / PERCENT) * sorted.length);
  return sorted[Math.min(sorted.length, Math.max(1, rank)) - 1];
}

/**
 * El resumen de la corrida: cuántos pedidos salieron, los errores por código
 * y la latencia en milisegundos (p50, p95, p99 y la peor).
 * @param {{ ms: number, error: string | null }[]} samples
 * @param {number} wallMs lo que tardó la corrida entera
 */
export function summarize(samples, wallMs) {
  const sorted = samples.map((s) => s.ms).sort((a, b) => a - b);
  /** @type {Record<string, number>} */
  const errors = {};
  for (const s of samples) if (s.error) errors[s.error] = (errors[s.error] ?? 0) + 1;
  const ok = samples.filter((s) => !s.error).length;
  const round = (n) => Math.round(n);
  return {
    pedidos: samples.length,
    bien: ok,
    errores: errors,
    latencia_ms: {
      p50: round(percentile(sorted, 50)),
      p95: round(percentile(sorted, 95)),
      p99: round(percentile(sorted, 99)),
      max: round(sorted.at(-1) ?? 0),
    },
    duracion_ms: round(wallMs),
    pedidos_por_hora: wallMs > 0 ? round((ok * MS_PER_HOUR) / wallMs) : 0,
  };
}

/**
 * Lo que hace fallar la corrida: un pedido que no salió, en cualquiera de
 * las dos fases, o un p95 de a uno por encima del límite de T5.
 * @param {ReturnType<typeof summarize>} sequential
 * @param {ReturnType<typeof summarize>} burst
 * @returns {string[]} los problemas; vacío si pasó
 */
export function loadProblems(sequential, burst) {
  const problems = [];
  if (sequential.bien !== sequential.pedidos)
    problems.push(`de a uno: ${sequential.pedidos - sequential.bien} pedidos con error`);
  if (burst.bien !== burst.pedidos)
    problems.push(`a la vez: ${burst.pedidos - burst.bien} pedidos con error`);
  if (sequential.latencia_ms.p95 > SEQUENTIAL_P95_LIMIT_MS)
    problems.push(
      `de a uno, p95 de ${sequential.latencia_ms.p95} ms (el límite es ${SEQUENTIAL_P95_LIMIT_MS})`
    );
  return problems;
}

/**
 * Una línea para la consola y para ci:local.
 * @param {ReturnType<typeof summarize>} s
 */
export function summaryLine(s) {
  const failed = s.pedidos - s.bien;
  return (
    `${s.bien}/${s.pedidos} pedidos en ${(s.duracion_ms / 1000).toFixed(1)} s · ` +
    `p50 ${s.latencia_ms.p50} ms · p95 ${s.latencia_ms.p95} ms · p99 ${s.latencia_ms.p99} ms · ` +
    `${failed === 0 ? "sin errores" : `${failed} con error ${JSON.stringify(s.errores)}`}`
  );
}
