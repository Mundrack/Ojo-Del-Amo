#!/usr/bin/env node
/**
 * Traducción automática de la interfaz (H10, docs/20). Sin servicios de
 * pago: los modelos corren en esta computadora (`lib/translate/engine.ts`).
 *
 *   npm run i18n:add -- fr      completa messages/fr.json (lo crea si no existe)
 *   npm run i18n:sync           completa todos los idiomas de LOCALES
 *   --redo                      vuelve a traducir todo lo que pasó por el modelo
 *   --recheck                   sin modelo: revisa lo marcado «auto» con las
 *                               señales de degeneración y lo devuelve al
 *                               español como «garbled»
 *   --retry                     vuelve a intentar solo lo que quedó en español
 *                               por el modelo (garbled, markers, empty)
 *
 * El español es la fuente. Cada clave traducida por el modelo queda anotada
 * en messages/pendientes/<idioma>.json con un motivo: «auto» (traducción
 * automática sin revisar) o «icu», «markers», «empty», «garbled» (se dejó en
 * español y la tiene que traducir una persona). Al revisar una clave a mano se borra
 * de ahí. Guarda después de cada lote: si se corta, se retoma donde iba.
 *
 * Node 22.18+ carga los módulos `.ts` del proyecto sin compilar.
 */
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { DEFAULT_LOCALE, LOCALES } from "../i18n/config.ts";
import { createRunner } from "../lib/translate/engine.ts";
import { looksGarbled, translateTexts } from "../lib/translate/index.ts";
import { flatten, rebuild, sortedObject } from "./mensajes-pure.mjs";

const ROOT = process.cwd();
const MESSAGES_DIR = join(ROOT, "messages");
const PENDING_DIR = join(MESSAGES_DIR, "pendientes");
const CACHE_DIR = join(ROOT, "node_modules", ".cache", "ojo-traduccion");
/** Claves que no se traducen: la marca y la etiqueta fija del botón de idioma. */
const KEEP_KEYS = new Set(["common.brand", "common.language"]);
/** Mensajes por lote; se guarda al terminar cada uno. */
const CHUNK = 24;
const HAS_LETTERS = /\p{L}/u;
const PERCENT = 100;

const args = process.argv.slice(2);
const redo = args.includes("--redo");
const recheck = args.includes("--recheck");
const retry = args.includes("--retry");
const RETRY_REASONS = new Set(["garbled", "markers", "empty"]);
const requested = args.filter((a) => !a.startsWith("--"));
const targets = requested.length
  ? requested
  : LOCALES.filter((l) => l !== DEFAULT_LOCALE);
for (const locale of targets) {
  if (!LOCALES.includes(locale) || locale === DEFAULT_LOCALE) {
    console.error(
      `«${locale}» no está en LOCALES (i18n/config.ts): agrégalo ahí primero.`
    );
    process.exit(1);
  }
}

function readJson(path, fallback) {
  return existsSync(path) ? JSON.parse(readFileSync(path, "utf8")) : fallback;
}

function writeJson(path, value) {
  writeFileSync(path, JSON.stringify(value, null, 2) + "\n", "utf8");
}

const sourceTree = readJson(join(MESSAGES_DIR, `${DEFAULT_LOCALE}.json`), null);
if (!sourceTree) {
  console.error(`Falta messages/${DEFAULT_LOCALE}.json`);
  process.exit(1);
}
const source = flatten(sourceTree);
mkdirSync(PENDING_DIR, { recursive: true });

let lastModel = "";
const runner = createRunner({
  cacheDir: CACHE_DIR,
  onProgress: (p) => {
    if (p.status === "initiate" && p.model !== lastModel) {
      lastModel = p.model;
      console.log(`  descargando ${p.model} (la primera vez; después queda en caché)…`);
    }
  },
});

for (const locale of targets) {
  const file = join(MESSAGES_DIR, `${locale}.json`);
  const pendingFile = join(PENDING_DIR, `${locale}.json`);
  const existing = flatten(readJson(file, {}));
  const pending = readJson(pendingFile, {});
  // Claves que ya no existen en español se descartan.
  for (const key of existing.keys()) if (!source.has(key)) existing.delete(key);
  for (const key of Object.keys(pending)) if (!source.has(key)) delete pending[key];

  if (recheck) {
    let garbled = 0;
    for (const [key, reason] of Object.entries(pending)) {
      if (reason !== "auto") continue;
      if (looksGarbled(source.get(key), existing.get(key) ?? "")) {
        existing.set(key, source.get(key));
        pending[key] = "garbled";
        garbled++;
      }
    }
    writeJson(file, rebuild(sourceTree, existing));
    writeJson(pendingFile, sortedObject(pending));
    console.log(
      `${locale}: ${garbled} traducciones degeneradas devueltas al español (garbled)`
    );
    continue;
  }

  const todo = [];
  for (const [key, text] of source) {
    const missing = !existing.has(key);
    // --redo repite todo lo que pasó por el modelo (auto, garbled, markers,
    // empty); lo ICU no se traduce nunca.
    const redoable = redo && pending[key] && pending[key] !== "icu";
    const retryable = retry && RETRY_REASONS.has(pending[key]);
    if (!missing && !redoable && !retryable) continue;
    if (KEEP_KEYS.has(key) || !HAS_LETTERS.test(text)) {
      existing.set(key, text);
      delete pending[key];
    } else {
      todo.push(key);
    }
  }
  const save = () => {
    writeJson(file, rebuild(sourceTree, existing));
    writeJson(pendingFile, sortedObject(pending));
  };
  if (todo.length === 0) {
    save();
    console.log(
      `${locale}: al día (${source.size} claves, ${Object.keys(pending).length} pendientes de revisar)`
    );
    continue;
  }
  console.log(`${locale}: ${todo.length} claves por traducir`);
  const started = Date.now();
  let done = 0;
  for (let i = 0; i < todo.length; i += CHUNK) {
    const keys = todo.slice(i, i + CHUNK);
    const results = await translateTexts(
      keys.map((k) => source.get(k)),
      locale,
      { runStep: runner.run }
    );
    keys.forEach((key, j) => {
      const { text, reason } = results[j];
      existing.set(key, text ?? source.get(key));
      pending[key] = text ? "auto" : reason;
    });
    done += keys.length;
    save();
    const elapsed = Math.round((Date.now() - started) / 1000);
    console.log(
      `  ${locale} · ${done}/${todo.length} (${Math.round((done / todo.length) * PERCENT)} %) · ${elapsed} s`
    );
  }
  const manual = Object.values(pending).filter((r) => r !== "auto").length;
  console.log(
    `${locale}: listo. ${todo.length} traducidas; ${manual} quedaron en español para traducir a mano (ver messages/pendientes/${locale}.json)`
  );
}
await runner.dispose();
