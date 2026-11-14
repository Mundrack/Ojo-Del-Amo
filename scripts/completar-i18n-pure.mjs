/**
 * Lo puro de `npm run i18n:completar` (B7.6 del plan de cierre; docs/20,
 * «Completar los idiomas»): leer las opciones, elegir qué claves completar,
 * cuánto puede costar una petición y cómo queda cada idioma con lo que
 * volvió. `completar-i18n.mjs` solo lee y escribe archivos y llama al motor;
 * esto lo prueba `tests/unit/completar-i18n.test.ts`.
 */
import { PENDING_REASONS } from "../i18n/pending.ts";
import { stepWorstCaseUsd } from "../lib/ai/run-step.ts";
import {
  planTextBatches,
  prepareText,
  TEXT_TARGETS,
  textsCall,
} from "../lib/ai/translate-texts.ts";

/** Los motores: la IA del servidor o los modelos de esta computadora (H10). */
export const ENGINES = ["ai", "local"];
/** La marca que deja cada motor en pendientes, para que una persona la revise. */
export const ENGINE_MARK = { ai: "auto_ai", local: "auto" };
/** Por defecto se completa lo que dejó un texto nuevo del panel: el inglés de copia. */
const DEFAULT_REASONS = ["copia_en"];
/** Lo más que gasta una corrida con la IA si no se dice otra cosa (el tope del mes es el mismo). */
const DEFAULT_MAX_USD = 0.5;
/**
 * Intentos por llamada en el peor caso: `runStep` reintenta una vez si la
 * respuesta no cumple la herramienta (sin modelo de respaldo; revisión
 * adversaria de B7).
 */
const ATTEMPTS_PER_CALL = 2;

/**
 * Las opciones de la línea de comandos: `{ ok: true, options }` o
 * `{ ok: false, message }` con lo que falló. `--engine` es obligatorio: ni
 * gastar en la IA ni cargar los modelos locales por descuido.
 */
export function parseArgs(argv) {
  const options = {
    engine: null,
    locales: [],
    reasons: DEFAULT_REASONS,
    prefix: "",
    limit: Infinity,
    maxUsd: DEFAULT_MAX_USD,
    dir: null,
    dryRun: false,
    yes: false,
    allowRemote: false,
  };
  const value = (i, flag) => {
    const next = argv[i + 1];
    if (next === undefined || next.startsWith("--"))
      throw new Error(`Falta el valor de ${flag}.`);
    return next;
  };
  try {
    for (let i = 0; i < argv.length; i++) {
      const arg = argv[i];
      if (arg === "--engine") options.engine = value(i++, arg);
      else if (arg === "--motivos") options.reasons = value(i++, arg).split(",");
      else if (arg === "--solo") options.prefix = value(i++, arg);
      else if (arg === "--limite") options.limit = Number(value(i++, arg));
      else if (arg === "--max-usd") options.maxUsd = Number(value(i++, arg));
      else if (arg === "--dir") options.dir = value(i++, arg);
      else if (arg === "--simular") options.dryRun = true;
      else if (arg === "--si") options.yes = true;
      else if (arg === "--allow-remote") options.allowRemote = true;
      else if (arg.startsWith("--")) throw new Error(`No conozco ${arg}.`);
      else options.locales.push(arg);
    }
  } catch (err) {
    return { ok: false, message: err.message };
  }
  if (!ENGINES.includes(options.engine))
    return { ok: false, message: "Elige el motor: --engine ai o --engine local." };
  const unknown = options.locales.filter((l) => !TEXT_TARGETS.includes(l));
  if (unknown.length)
    return {
      ok: false,
      message: `Idiomas que se completan: ${TEXT_TARGETS.join(", ")} (no ${unknown.join(", ")}).`,
    };
  if (options.locales.length === 0) options.locales = [...TEXT_TARGETS];
  const badReason = options.reasons.find((r) => !PENDING_REASONS.includes(r));
  if (badReason) return { ok: false, message: `Motivo desconocido: ${badReason}.` };
  if (
    options.limit !== Infinity &&
    !(Number.isInteger(options.limit) && options.limit > 0)
  )
    return { ok: false, message: "--limite va con un número entero mayor que 0." };
  if (!(Number.isFinite(options.maxUsd) && options.maxUsd >= 0))
    return { ok: false, message: "--max-usd va con un monto en USD." };
  return { ok: true, options };
}

/**
 * Las claves de un idioma que se completan, en el orden de es.json: las que
 * le faltan y las anotadas en pendientes con uno de `reasons`, si empiezan
 * con `prefix`. Una `copia_en` solo si sigue siendo el inglés: si alguien la
 * tradujo a mano y olvidó quitar la marca, no se pisa (revisión adversaria
 * de B7).
 */
export function selectKeys({ source, target, pending, reasons, prefix, english }) {
  const wanted = new Set(reasons);
  return [...source.keys()].filter((key) => {
    if (!key.startsWith(prefix)) return false;
    if (!target.has(key)) return true;
    const reason = pending[key] ?? "";
    if (!wanted.has(reason)) return false;
    return reason !== "copia_en" || target.get(key) === english.get(key);
  });
}

/** Las claves que se mandan: las de todos los idiomas, sin repetir, en el orden de es.json y hasta `limit`. */
export function unionKeys(source, perLocale, limit) {
  const chosen = new Set(Object.values(perLocale).flat());
  return [...source.keys()].filter((key) => chosen.has(key)).slice(0, limit);
}

/**
 * El peor caso de una petición de `texts` (USD): la suma de sus llamadas,
 * partidas como las parte la función, con su reintento. Los plurales ICU no
 * se mandan.
 */
export function requestWorstUsd(items, glossary) {
  const prepared = items.map(prepareText).filter(Boolean);
  return planTextBatches(prepared).reduce(
    (sum, batch) =>
      sum + ATTEMPTS_PER_CALL * stepWorstCaseUsd(textsCall(batch, glossary)),
    0
  );
}

/**
 * Lo que la función dice que gastó una petición; si no es un monto válido,
 * se cuenta su peor caso (el tope de la corrida no se apaga por un dato malo).
 */
export function chargedUsd(reported, worstUsd) {
  const usd = typeof reported === "number" ? reported : Number.NaN;
  return Number.isFinite(usd) && usd >= 0 ? usd : worstUsd;
}

/**
 * Lo que vuelve del servidor, revisado otra vez aquí (la función desplegada
 * puede ser otra versión): solo textos de un mensaje pedido, en los idiomas
 * que se completan, y que pasen la misma revisión (`review`, la de
 * `reviewText`). Devuelve el resultado limpio, o null si no es de un mensaje
 * pedido.
 */
export function sanitizeResult(raw, itemsByKey, review) {
  if (!raw || typeof raw !== "object" || typeof raw.key !== "string") return null;
  const item = itemsByKey.get(raw.key);
  if (!item) return null;
  const failed = {};
  for (const [locale, why] of Object.entries(raw.failed ?? {}))
    if (TEXT_TARGETS.includes(locale)) failed[locale] = String(why);
  const translations = {};
  for (const [locale, text] of Object.entries(raw.translations ?? {})) {
    if (!TEXT_TARGETS.includes(locale)) continue;
    const why =
      typeof text === "string" && text.trim() ? review(item, locale, text) : "empty";
    if (why) failed[locale] = why;
    else translations[locale] = text;
  }
  return { key: raw.key, translations, failed };
}

/** ¿La próxima petición cabe en lo que queda de `--max-usd`? */
export function fitsBudget(spentUsd, nextWorstUsd, maxUsd) {
  return spentUsd + nextWorstUsd <= maxUsd;
}

/**
 * Aplica lo que volvió de una clave en cada idioma que la pidió: el texto y
 * la marca del motor, o, si no vino, lo de antes (una clave que faltaba se
 * llena con el inglés como `copia_en`, para que el archivo siga completo).
 * Cuenta lo hecho y cada motivo en `tally`.
 */
export function applyResult({ result, wanted, maps, pending, english, mark, tally }) {
  for (const locale of wanted) {
    const text = result.translations[locale];
    if (text) {
      maps[locale].set(result.key, text);
      pending[locale][result.key] = mark;
      tally.done += 1;
      continue;
    }
    const why = result.failed[locale] ?? "missing";
    tally.failed[why] = (tally.failed[why] ?? 0) + 1;
    if (!maps[locale].has(result.key)) {
      maps[locale].set(result.key, english);
      pending[locale][result.key] = "copia_en";
    }
  }
}
