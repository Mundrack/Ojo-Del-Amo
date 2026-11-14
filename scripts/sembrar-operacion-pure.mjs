/**
 * La lógica pura de `npm run demo:operacion` (B5 del plan de cierre;
 * scripts/sembrar-operacion.mjs): los argumentos, el SQL que se manda a
 * psql y el resumen que se muestra. El generador es SQL
 * (scripts/sql/sembrar-operacion.sql) porque las suites de ci:local solo
 * corren SQL y siembran su propio rango corto con el mismo código.
 */

/** La marca de lo sembrado (client_ref); la 8000- era la de la semilla R37, retirada con F-18. */
export const OPERATION_REF_PREFIX = "de300000-d3a0-4000-9000-";

/** El RUC de prueba del SRI y el de consumidor final: los únicos que siembra (F-20). */
export const TEST_IDS = Object.freeze(["1790000000001", "9999999999999"]);

/** Días hacia atrás por omisión: tres meses de operación. */
export const DEFAULT_DAYS = 91;
/** El tope del rango (el de sem_prepare). */
export const MAX_DAYS = 400;
const MIN_SCALE = 0.05;
const MAX_SCALE = 3;
const DAY_MS = 86_400_000;
const ISO_DATE = /^\d{4}-\d{2}-\d{2}$/;

const MODES = Object.freeze({
  "--plan": "plan",
  "--borrar": "borrar",
  "--rehacer": "rehacer",
  "--estado": "estado",
});

/** Una fecha AAAA-MM-DD válida (o null). */
export function parseDay(text) {
  if (typeof text !== "string" || !ISO_DATE.test(text)) return null;
  const d = new Date(`${text}T00:00:00Z`);
  return Number.isNaN(d.getTime()) || d.toISOString().slice(0, 10) !== text ? null : text;
}

/** El día que es `days` días antes de `day` (AAAA-MM-DD). */
export function daysBefore(day, days) {
  return new Date(Date.parse(`${day}T00:00:00Z`) - days * DAY_MS)
    .toISOString()
    .slice(0, 10);
}

const daysBetween = (from, to) =>
  Math.round((Date.parse(to) - Date.parse(from)) / DAY_MS);

/**
 * @typedef {object} SeedOptions
 * @property {"sembrar" | "plan" | "borrar" | "rehacer" | "estado"} mode
 * @property {string} desde AAAA-MM-DD
 * @property {string} hasta AAAA-MM-DD
 * @property {string} semilla
 * @property {number} escala
 * @property {boolean} libros
 * @property {boolean} activos
 * @property {boolean} limpiarLibros
 */

/**
 * Lee los argumentos. `today` es el día de hoy en Quito (AAAA-MM-DD).
 * @param {string[]} argv
 * @param {string} today
 * @returns {{ok: true, options: SeedOptions} | {ok: false, error: string}}
 */
export function parseArgs(argv, today) {
  /** @type {Omit<SeedOptions, "semilla"> & {semilla: string | null}} */
  const options = {
    mode: "sembrar",
    hasta: today,
    desde: daysBefore(today, DEFAULT_DAYS),
    semilla: null,
    escala: 1,
    libros: true,
    activos: true,
    limpiarLibros: false,
  };
  let modes = 0;
  for (const arg of argv) {
    const [key, value] = arg.includes("=")
      ? [arg.slice(0, arg.indexOf("=")), arg.slice(arg.indexOf("=") + 1)]
      : [arg, null];
    if (key in MODES && value === null) {
      options.mode = MODES[key];
      modes += 1;
    } else if (key === "--desde" || key === "--hasta") {
      const day = parseDay(value);
      if (!day)
        return {
          ok: false,
          error: `${key} va con una fecha AAAA-MM-DD (llegó «${value ?? ""}»).`,
        };
      options[key.slice(2)] = day;
    } else if (key === "--semilla" && value) {
      options.semilla = value;
    } else if (key === "--escala" && value !== null) {
      const n = Number(value);
      if (!Number.isFinite(n) || n < MIN_SCALE || n > MAX_SCALE) {
        return {
          ok: false,
          error: `--escala va de ${MIN_SCALE} a ${MAX_SCALE} (1 = el volumen de un mes real).`,
        };
      }
      options.escala = n;
    } else if (key === "--sin-libros" && value === null) {
      options.libros = false;
    } else if (key === "--sin-activos" && value === null) {
      options.activos = false;
    } else if (key === "--limpiar-libros" && value === null) {
      options.limpiarLibros = true;
    } else if (key === "--local" && value === null) {
      // Siempre es local: se acepta por costumbre (el plan lo escribe así).
    } else {
      return { ok: false, error: `No conozco «${arg}».\n\n${usage()}` };
    }
  }
  if (modes > 1)
    return {
      ok: false,
      error: "Elige solo una de --plan, --borrar, --rehacer o --estado.",
    };
  if (options.desde > options.hasta)
    return { ok: false, error: "--desde va antes que --hasta." };
  if (options.hasta > today)
    return { ok: false, error: `--hasta no puede pasar de hoy (${today}).` };
  if (options.desde >= today)
    return { ok: false, error: "El rango necesita al menos un día antes de hoy." };
  if (daysBetween(options.desde, options.hasta) > MAX_DAYS) {
    return { ok: false, error: `El rango pasa de ${MAX_DAYS} días.` };
  }
  return {
    ok: true,
    options: { ...options, semilla: options.semilla ?? `operacion-${options.desde}` },
  };
}

export function usage() {
  return [
    "Uso: npm run demo:operacion -- [opciones]   (solo contra el Supabase local)",
    "",
    `  --desde=AAAA-MM-DD   primer día (por omisión, ${DEFAULT_DAYS} días antes de hoy)`,
    "  --hasta=AAAA-MM-DD   último día (por omisión, hoy; lo de hoy no se siembra)",
    "  --semilla=texto      la misma semilla da los mismos datos (por omisión, operacion-<desde>)",
    "  --escala=1           el volumen de pedidos (0,5 = la mitad)",
    "  --sin-libros         sin Contabilidad",
    "  --sin-activos        sin Activos fijos",
    "  --limpiar-libros     borra antes los libros y Activos de prueba (las e2e los dejan)",
    "  --plan               siembra en una transacción que se deshace y muestra el resumen",
    "  --estado             muestra lo que hay en la base y lo que impide sembrar",
    "  --borrar             borra lo sembrado y deja la base como estaba",
    "  --rehacer            borra lo sembrado y siembra otra vez",
  ].join("\n");
}

/**
 * Recetas para SQL: {plato: [[insumo, cantidad], …]} (DEMO_RECIPES de R37).
 * @param {Record<string, readonly (readonly [string, number])[]>} recipes
 * @returns {Record<string, [string, number][]>}
 */
export function recipesPayload(recipes) {
  return Object.fromEntries(
    Object.entries(recipes).map(([dish, rows]) => [
      dish,
      rows.map(([name, qty]) => [name, qty]),
    ])
  );
}

/** El literal de SQL de un texto (comillas simples dobladas). */
export function sqlText(value) {
  return `'${String(value).replace(/'/g, "''")}'`;
}

/** Los parámetros de pg_temp.sembrar. */
export function seedParams(options, actor, recipes, prices) {
  return {
    desde: options.desde,
    hasta: options.hasta,
    semilla: options.semilla,
    actor,
    escala: options.escala,
    libros: options.libros,
    activos: options.activos,
    recetas: recipes,
    precios: prices,
    lote: true,
  };
}

/**
 * El SQL que va después del generador: una transacción que limpia (si se
 * pidió), borra el lote (borrar, rehacer), siembra (sembrar, rehacer, plan) y
 * se confirma, salvo --plan, que se deshace. Cada resultado sale en su línea
 * con un prefijo (psql -At).
 */
export function runSql(options, params) {
  const out = ["begin;"];
  if (options.limpiarLibros && options.mode !== "borrar") {
    out.push("select 'LIMPIEZA:' || pg_temp.sem_limpiar_libros()::text;");
  }
  if (options.mode === "borrar" || options.mode === "rehacer") {
    out.push("select 'BORRADO:' || pg_temp.sem_borrar()::text;");
  }
  if (options.mode !== "borrar") {
    out.push(
      `select 'RESUMEN:' || pg_temp.sembrar(${sqlText(JSON.stringify(params))}::jsonb)::text;`
    );
  }
  out.push(options.mode === "plan" ? "rollback;" : "commit;");
  return out.join("\n");
}

/** El SQL que lee el estado de la base para el rango. */
export function stateSql(desde) {
  return `select 'ESTADO:' || pg_temp.sem_estado(${sqlText(desde)}::date)::text;`;
}

/** Lo que trae cada línea «PREFIJO:{json}» de la salida de psql. */
export function taggedJson(stdout, tag) {
  const line = stdout.split(/\r?\n/).find((l) => l.startsWith(`${tag}:`));
  return line ? JSON.parse(line.slice(tag.length + 1)) : null;
}

const BLOCK_MESSAGES = Object.freeze({
  lote: "Ya hay un lote sembrado: usa --rehacer (lo borra y siembra otra vez) o --borrar.",
  produccion:
    "El emisor está en el ambiente de producción del SRI: no se siembran facturas.",
  libros:
    "Contabilidad ya tiene asientos: --limpiar-libros (si son de prueba) o --sin-libros.",
  activos:
    "Activos ya tiene bienes o meses cerrados: --limpiar-libros (si son de prueba) o --sin-activos.",
});

/**
 * Por qué no se puede sembrar con estas opciones (o null). El estado es el de
 * pg_temp.sem_estado.
 */
export function blockingReason(state, options) {
  const blocks = new Set(state?.bloqueos ?? []);
  if (options.mode === "borrar")
    return blocks.has("lote") ? null : "No hay nada sembrado que borrar.";
  if (blocks.has("produccion")) return BLOCK_MESSAGES.produccion;
  if (blocks.has("lote") && options.mode !== "rehacer") return BLOCK_MESSAGES.lote;
  if (options.limpiarLibros) {
    return state.limpiable
      ? null
      : "Hay asientos manuales o bienes que no son de prueba: --limpiar-libros no los borra (usa --sin-libros o --sin-activos).";
  }
  // Con --rehacer, los libros y Activos que se borran son los del lote.
  if (options.mode === "rehacer") return null;
  if (options.libros && blocks.has("libros")) return BLOCK_MESSAGES.libros;
  if (options.activos && blocks.has("activos")) return BLOCK_MESSAGES.activos;
  return null;
}

const money = (n) => Number(n ?? 0).toFixed(2);

/** El resumen por módulo y por mes, en líneas para la terminal. */
export function summaryLines(r) {
  const t = r.tickets;
  // D96: lo que ve Marketing → Sectores y Clientes (un resumen de antes no lo trae).
  const map =
    t.domicilios_con_sector === undefined
      ? []
      : [
          `  Mapa: ${t.domicilios_con_sector} domicilios con sector · ${t.telefonos_distintos} teléfonos de prueba distintos`,
        ];
  const lines = [
    `Rango: ${r.rango.desde} a ${r.rango.hasta} · semilla «${r.rango.semilla}» · ${r.rango.dias_abiertos} días abiertos`,
    `Tickets: ${t.pedidos} pedidos (${t.cobrados} cobrados, ${t.por_cobrar} por cobrar, ${t.cancelados} cancelados, ${t.devueltos} devueltos) · vendido ${money(t.vendido)}`,
    `  ${t.turnos} turnos de caja (diferencias ${money(t.diferencias_de_caja)}, ${t.turnos_a_revisar} revisados) · ${t.reservas} reservas (${t.reservas_canceladas} canceladas)`,
    ...map,
    `SRI: ${r.sri.facturas} facturas ${JSON.stringify(r.sri.por_estado)} · ${r.sri.notas_de_credito} notas de crédito · ${r.sri.ventas_sin_comprobante} sin comprobante`,
    `Finanzas: ${r.finanzas.compras} compras (${money(r.finanzas.monto_de_compras)} del restaurante) · ${r.finanzas.gastos_fijos} gastos fijos · ${r.finanzas.presupuestos} rubros de presupuesto`,
  ];
  if (r.libros) {
    lines.push(
      `Contabilidad: ${r.libros.aprobados}/${r.libros.asientos} asientos aprobados · meses cerrados: ${r.libros.meses_cerrados.join(", ") || "ninguno"}`
    );
  }
  if (r.activos) {
    lines.push(
      `Activos: ${r.activos.bienes} bienes · meses cerrados: ${r.activos.meses_cerrados.join(", ") || "ninguno"}${r.activos.baja ? ` · baja del POS el ${r.activos.baja}` : ""}`
    );
  }
  for (const m of r.por_mes ?? [])
    lines.push(`  ${m.mes}: ${m.pedidos} pedidos, ${money(m.vendido)} cobrado`);
  return lines;
}
