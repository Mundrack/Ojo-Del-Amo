/**
 * La lógica pura de `scripts/limpiar-restos-de-pruebas.mjs` (lote 2b,
 * 3-nov-2026; F-331; decisiones 51 y 62 del dueño): los argumentos, el SQL
 * que se manda a psql, las llamadas a las API de Storage y de Auth y lo que
 * se imprime. La regla de qué es un resto de prueba vive en
 * scripts/sql/limpiar-restos-de-pruebas.sql; aquí están sus patrones como
 * RegExp para probarlos con muestras (tests/unit/limpiar-restos-de-pruebas.test.ts
 * exige que cada uno esté, letra por letra, en el SQL).
 */
import { taggedJson } from "./sembrar-operacion-pure.mjs";

export { taggedJson };

/** Los patrones exactos de lo que dejan las pruebas (los mismos del SQL). */
export const TEST_PATTERNS = Object.freeze({
  /** Los roles de verificar-esquema §8r: «VERIF <marca> gerente|fichas <marca>». */
  role: /^VERIF [0-9a-f]{6} (gerente|fichas) [0-9a-f]{6}$/,
  /** Las fichas de §8r: nombres y apellidos. */
  employeeFirstNames: /^VERIF [0-9a-f]{6} (Ana|Marca|Otro)$/,
  employeeLastNames: /^Prueba [0-9a-f]{6}$/,
  /** Las fichas de tests/e2e/rrhh.spec.ts: «E2E <hora en ms>». */
  employeeE2eLastNames: /^E2E [0-9]{13}$/,
  /** Las cuentas de prueba (Auth y el personal). */
  testEmail: /@ci\.test$/,
  /** El bien de activos.spec.ts. */
  asset: /^POS e2e [0-9]{13}$/,
  /** El asiento manual de contabilidad.spec.ts. */
  journalMemo: /^Aporte de prueba e2e [0-9]{13}$/,
  /** Las propuestas: verificar-esquema, contenido.spec.ts y la IA simulada. */
  proposalVerif: /^VERIF [0-9a-f]{6} /,
  proposalE2e: /^(Carrusel|Video del rack) e2e [0-9]{13}$/,
  proposalSimulated: /^(Variante de )?Idea [0-9]+ inspirada en p[0-9]{2}$/,
  /** Los motorizados de §8e (H17) y de envios.spec.ts. */
  driverVerif: /^VERIF [0-9a-f]{6} moto$/,
  driverE2e: /^Moto (vieja )?[0-9]{13}$/,
  /** Los platos de createTestDishes (tests/e2e/helpers.ts). */
  dish: /^zz e2e plato .+ [0-9]{13} [0-9]+$/,
  /** Los oficios de autoridad de prueba (se quedan: su registro es inmutable). */
  authorityVerif: /^VERIF [0-9a-f]{6} Fiscalía$/,
  authorityReference: /^E2E-[0-9]{13}$/,
  /** Los pedidos «zz e2e …» (se quedan: R6). */
  orderE2e: /^zz e2e /,
  /** D113: el presupuesto de ventas del mes que guarda verify:schema §8t. */
  budgetVerif: /^VERIF [0-9a-f]{6} prueba$/,
  /** D113: las corridas del recolector simulado y los canales de prueba que las causaron. */
  sourceRunSimulated: /^\(simulado\) · /,
  sourceE2e: /^(Fuente e2e [0-9]{13}|Fuente §8x)$/,
  /** D113: las direcciones del emisor de verify:schema (se quedan: no se inventa la real). */
  sriVerifHeadOffice: /^VERIF [0-9a-f]{6} matriz$/,
  sriVerifEstablishment: /^VERIF [0-9a-f]{6} local$/,
  /** D113: los motivos de los movimientos de inventario de las pruebas (se quedan: H34). */
  inventoryReason:
    /^(verify:schema( |$)|VERIF [0-9a-f]{6} |Compra anulada: VERIF [0-9a-f]{6} )/,
});

/** Bytes por debajo de los cuales un archivo de menu-images es una foto de prueba (D113). */
export const TEST_PHOTO_MAX_BYTES = 1024;
/** Cuántos ids se imprimen por grupo: los pedidos borrados son miles (D113). */
export const MAX_IDS_LISTED = 20;

/** Tanda de rutas por llamada a la API de Storage (la misma del panel). */
export const STORAGE_BATCH = 50;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

/** La opción que suma lo de la IA simulada al lote (ver `iaSimuladaLines`). */
export const IA_SIMULADA_FLAG = "--incluir-ia-simulada";

export function usage() {
  return [
    "Uso: node scripts/limpiar-restos-de-pruebas.mjs [--confirmar --respaldo=<carpeta>] [--incluir-ia-simulada]   (solo el Supabase local)",
    "",
    "  (sin opciones)          lista lo que reconoce como de las pruebas y lo que se queda; no escribe nada",
    "  --confirmar             lo limpia: una transacción y después los archivos y las cuentas por sus API",
    "  --respaldo=<carpeta>    el respaldo de antes (node scripts/respaldar-local.mjs), con su conteos.json",
    `  ${IA_SIMULADA_FLAG}   suma las semanas, propuestas y corridas de la IA simulada: en la pila local`,
    "                          toda la IA es simulada, así que úsala solo si el dueño no generó contenido",
    "                          propio de Marketing en esta base (la lista dice cuánto hay y de qué días)",
  ].join("\n");
}

/**
 * Lee los argumentos. `hasBackup(carpeta)` dice si la carpeta tiene el
 * conteos.json de respaldar-local.mjs (se inyecta para probarlo sin disco).
 * @param {string[]} argv
 * @param {{hasBackup: (folder: string) => boolean}} io
 * @returns {{ok: true, options: {mode: "listar" | "confirmar", respaldo: string | null, iaSimulada: boolean}} | {ok: false, error: string}}
 */
export function parseArgs(argv, { hasBackup }) {
  let mode = "listar";
  let respaldo = null;
  let iaSimulada = false;
  for (const arg of argv) {
    if (arg === "--confirmar") mode = "confirmar";
    else if (arg === IA_SIMULADA_FLAG) iaSimulada = true;
    else if (arg.startsWith("--respaldo=") && arg.length > "--respaldo=".length)
      respaldo = arg.slice("--respaldo=".length);
    else return { ok: false, error: `No conozco «${arg}».\n\n${usage()}` };
  }
  if (mode === "confirmar" && !respaldo)
    return {
      ok: false,
      error: `--confirmar pide --respaldo=<carpeta>: primero node scripts/respaldar-local.mjs.\n\n${usage()}`,
    };
  if (respaldo && !hasBackup(respaldo))
    return {
      ok: false,
      error: `${respaldo} no es un respaldo de respaldar-local.mjs (no tiene conteos.json).`,
    };
  return { ok: true, options: { mode, respaldo, iaSimulada } };
}

/** El literal de SQL de un uuid, o un error si no lo es. */
function uuidLiteral(id) {
  if (typeof id !== "string" || !UUID.test(id)) throw new Error(`«${id}» no es un uuid`);
  return `'${id}'::uuid`;
}

/**
 * Si lo de la IA simulada entra en el lote: siempre explícito, «on» u «off»,
 * y solo en esta transacción (lo lee pg_temp.restos_ia_simulada()).
 */
function iaSimuladaSetting(iaSimulada) {
  return `select set_config('restos.ia_simulada', '${iaSimulada === true ? "on" : "off"}', true) is not null as ia_simulada;`;
}

/** El SQL que lista: el lote, lo de la IA simulada y las precondiciones, en una transacción que se deshace. */
export function listSql(sqlFile, actor, { iaSimulada = false } = {}) {
  return [
    "begin;",
    sqlFile,
    iaSimuladaSetting(iaSimulada),
    "select 'LOTE:' || coalesce(jsonb_agg(jsonb_build_object('grupo', l.grupo, 'tabla', l.tabla, 'id', l.id,",
    "  'accion', l.accion, 'detalle', l.detalle) order by l.grupo, l.tabla, l.id), '[]'::jsonb)::text",
    "  from pg_temp.restos_lote() l;",
    "select 'IA_SIMULADA:' || pg_temp.restos_ia_simulada_resumen()::text;",
    `select 'PRECONDICION:' || coalesce(pg_temp.restos_precondiciones(${uuidLiteral(actor)}), '');`,
    "rollback;",
  ].join("\n");
}

/** El SQL que limpia: una sola transacción que se confirma (o, si algo falla, nada). */
export function applySql(sqlFile, actor, { iaSimulada = false } = {}) {
  return [
    "begin;",
    sqlFile,
    iaSimuladaSetting(iaSimulada),
    `select 'RESULTADO:' || pg_temp.restos_ejecutar(${uuidLiteral(actor)})::text;`,
    "commit;",
  ].join("\n");
}

/**
 * Lo que se imprime siempre de la IA simulada: cuánto hay, de qué días, y si
 * entra en el lote o se queda (en la pila local toda la IA es simulada).
 * @param {{incluida?: boolean, semanas?: number, propuestas?: number, corridas?: number, desde?: string | null, hasta?: string | null} | null} r
 */
export function iaSimuladaLines(r) {
  const semanas = Number(r?.semanas ?? 0);
  const propuestas = Number(r?.propuestas ?? 0);
  const corridas = Number(r?.corridas ?? 0);
  if (!semanas && !propuestas && !corridas) return ["IA simulada: no hay nada."];
  const dias =
    r?.desde && r?.hasta
      ? r.desde === r.hasta
        ? `, del ${r.desde}`
        : `, del ${r.desde} al ${r.hasta}`
      : "";
  return [
    `IA simulada: ${semanas} semanas con ${propuestas} propuestas y ${corridas} corridas${dias}.`,
    "  En la pila local toda la IA es simulada (sin clave): puede ser de las pruebas o del dueño.",
    r?.incluida === true
      ? `  Entran en el lote (${IA_SIMULADA_FLAG}): solo si el dueño no generó contenido propio de Marketing en esta base.`
      : `  Se quedan. Para sumarlas al lote: ${IA_SIMULADA_FLAG}, solo si el dueño no generó contenido propio de Marketing en esta base.`,
  ];
}

/**
 * Las llamadas que borran los archivos por su ruta exacta (nunca por un
 * patrón): por bucket y en tandas, `DELETE /storage/v1/object/<bucket>`.
 * @param {string} apiUrl
 * @param {{bucket: string, ruta: string}[]} objects
 */
export function storageDeleteRequests(apiUrl, objects) {
  const byBucket = new Map();
  for (const o of objects)
    byBucket.set(o.bucket, [...(byBucket.get(o.bucket) ?? []), o.ruta]);
  const out = [];
  for (const [bucket, paths] of byBucket)
    for (let i = 0; i < paths.length; i += STORAGE_BATCH)
      out.push({
        bucket,
        url: `${apiUrl}/storage/v1/object/${encodeURIComponent(bucket)}`,
        body: { prefixes: paths.slice(i, i + STORAGE_BATCH) },
      });
  return out;
}

/**
 * Las cuentas que se borran por la API de Auth: nunca la de quien limpia. Es
 * la última guarda, después de la regla del lote (una cuenta de dueño va a
 * «se queda») y de la precondición; si fallaran, no se borra ninguna.
 * @param {unknown} ids las de `restos_ejecutar` (auth_users)
 * @param {string} actor la cuenta de dueño que hace la limpieza
 * @returns {{ok: true, ids: string[]} | {ok: false, error: string}}
 */
export function authUsersToDelete(ids, actor) {
  const list = Array.isArray(ids) ? ids.map(String) : [];
  if (list.includes(String(actor)))
    return {
      ok: false,
      error:
        "La limpieza devolvió la cuenta de dueño que la hace: no se borra ninguna cuenta. Revisa la base con el respaldo.",
    };
  return { ok: true, ids: list };
}

/** La URL de la API de administración de Auth que borra una cuenta (solo un uuid). */
export function authDeleteUrl(apiUrl, id) {
  if (!UUID.test(String(id))) throw new Error(`«${id}» no es el id de una cuenta`);
  return `${apiUrl}/auth/v1/admin/users/${id}`;
}

const EMAIL = /[a-z0-9._%+-]+@[a-z0-9.-]+/gi;
const PHONE = /\d{10,}/g;

/** Sin correos ni números largos (teléfonos, cédulas) en lo que se imprime. */
export function redact(text) {
  return String(text).replace(EMAIL, "[correo]").replace(PHONE, "[número]");
}

/**
 * El lote por grupo y tabla, con sus ids (los primeros MAX_IDS_LISTED y
 * cuántos más) y el motivo de lo que se queda: nunca el detalle entero (nombres, correos y teléfonos no salen; el motivo
 * pasa por `redact` por si acaso).
 */
export function summaryLines(lote) {
  if (!lote.length) return ["Nada que limpiar."];
  const groups = new Map();
  for (const row of lote) {
    const key = `${row.grupo} · ${row.tabla} · ${row.accion}`;
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(row);
  }
  const lines = [];
  for (const [key, rows] of groups) {
    lines.push(`${key}: ${rows.length}`);
    const reasons = [...new Set(rows.map((r) => r.detalle?.motivo).filter(Boolean))];
    for (const reason of reasons) lines.push(`    porque ${redact(reason)}`);
    const ids = rows
      .slice(0, MAX_IDS_LISTED)
      .map((r) => (UUID.test(String(r.id)) ? r.id : "[id]"));
    const more = rows.length - ids.length;
    lines.push(`    ${ids.join(", ")}${more > 0 ? ` … y ${more} más` : ""}`);
  }
  return lines;
}
