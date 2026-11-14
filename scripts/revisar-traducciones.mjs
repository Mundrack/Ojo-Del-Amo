#!/usr/bin/env node
/**
 * Revisión automática de las traducciones (B3.2 y B7.5 del plan de cierre;
 * F-48 de docs/41; docs/20). Solo lee: no traduce ni corrige. Mira las
 * {variables} y <etiquetas>, lo que quedó en español o en inglés, lo que el
 * modelo repitió o hizo crecer más de 3 veces, las palabras de los errores
 * graves que ya hubo, que los alérgenos se llamen como en la carta
 * (`allergens.*`) y que lo nuevo diga lo mismo que lo ya revisado con el
 * mismo español. Los términos fijos de la 8.5 (pedido, mesa, carta,
 * reserva…; en francés, italiano y portugués, `lib/translate/glossary-pure.ts`)
 * se avisan aparte («⚠ términos») y no frenan: una traducción libre que
 * está bien («reserva tu mesa» → «réservez votre table») también los
 * nombra distinto.
 *
 *   node scripts/revisar-traducciones.mjs                lo pendiente de revisar en los 5 idiomas
 *   node scripts/revisar-traducciones.mjs --solo guided  solo las claves que empiezan con «guided.»
 *   node scripts/revisar-traducciones.mjs --idioma fr    un idioma
 *   node scripts/revisar-traducciones.mjs --todo         todas las claves, revisadas o no
 *
 * «Lo pendiente» es lo anotado en messages/pendientes/<idioma>.json, salvo
 * las copias en inglés del panel (`copia_en`, fila 8.1): esas se cuentan
 * aparte. Sale con 1 si encuentra algo, para usarlo antes de publicar textos.
 * La revisión de sentido sigue siendo de una persona.
 */
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { DEFAULT_LOCALE, LOCALES } from "../i18n/config.ts";
import {
  allergenGlossary,
  inconsistencies,
  reviewTranslation,
} from "../lib/translate/review-pure.ts";
import { LITERAL_TERM_LOCALES, termGlossary } from "../lib/translate/glossary-pure.ts";

const ROOT = process.cwd();
const MESSAGES = join(ROOT, "messages");
/** Lo que se deja igual a propósito (como en traducir-mensajes.mjs). */
const KEEP_KEYS = new Set(["common.brand", "common.language"]);
const ENGLISH = "en";

const args = process.argv.slice(2);
const valueOf = (flag) => {
  const i = args.indexOf(flag);
  return i >= 0 ? args[i + 1] : null;
};
const prefix = valueOf("--solo");
const onlyLocale = valueOf("--idioma");
const everything = args.includes("--todo");

const readJson = (path) => JSON.parse(readFileSync(path, "utf8"));

/** {a: {b: "x"}} → Map { "a.b" → "x" } */
function flatten(tree, base = "", out = new Map()) {
  for (const [k, v] of Object.entries(tree)) {
    const key = base ? `${base}.${k}` : k;
    if (v && typeof v === "object") flatten(v, key, out);
    else if (typeof v === "string") out.set(key, v);
  }
  return out;
}

const esTree = readJson(join(MESSAGES, `${DEFAULT_LOCALE}.json`));
const es = flatten(esTree);
const en = flatten(readJson(join(MESSAGES, `${ENGLISH}.json`)));
const locales = LOCALES.filter(
  (l) => l !== DEFAULT_LOCALE && l !== ENGLISH && (!onlyLocale || l === onlyLocale)
);
if (onlyLocale && locales.length === 0) {
  console.error(`«${onlyLocale}» no es un idioma revisable (${LOCALES.join(", ")}).`);
  process.exit(2);
}

let total = 0;
let warnings = 0;
for (const locale of locales) {
  const tree = readJson(join(MESSAGES, `${locale}.json`));
  const target = flatten(tree);
  const pendingPath = join(MESSAGES, "pendientes", `${locale}.json`);
  const pending = existsSync(pendingPath) ? readJson(pendingPath) : {};
  const copies = Object.values(pending).filter((r) => r === "copia_en").length;
  const glossary = allergenGlossary(esTree.allergens ?? {}, tree.allergens ?? {});
  const terms = LITERAL_TERM_LOCALES.has(locale)
    ? termGlossary(es, target, pending, locale)
    : [];
  const keys = [...es.keys()].filter(
    (k) =>
      (!prefix || k === prefix || k.startsWith(`${prefix}.`)) &&
      (everything || (pending[k] !== undefined && pending[k] !== "copia_en"))
  );
  const checked = new Set(keys);
  const consistency = inconsistencies(
    [...es.keys()].map((key) => ({
      key,
      source: es.get(key) ?? "",
      translated: target.get(key) ?? "",
      reviewed: pending[key] === undefined,
    }))
  ).filter((f) => checked.has(f.key));
  const review = (key, list) =>
    reviewTranslation({
      key,
      locale,
      source: es.get(key) ?? "",
      english: en.get(key) ?? "",
      translated: target.get(key) ?? "",
      glossary: list,
      keep: KEEP_KEYS,
      strictCopy: !everything,
    });
  const findings = [...keys.flatMap((key) => review(key, glossary)), ...consistency];
  // Solo lo del glosario de términos: lo demás ya salió arriba.
  const termNotes = terms.length
    ? keys.flatMap((key) => review(key, terms).filter((f) => f.issue === "glossary"))
    : [];
  total += findings.length;
  warnings += termNotes.length;
  console.log(
    `${locale}: ${keys.length} textos revisados, ${findings.length} hallazgos` +
      (termNotes.length ? `, ${termNotes.length} términos para mirar` : "") +
      (copies ? ` (aparte: ${copies} del panel en inglés, fila 8.1)` : "")
  );
  for (const f of findings) console.log(`  ✗ ${f.key} · ${f.issue}: ${f.detail}`);
  for (const f of termNotes) console.log(`  ⚠ ${f.key} · términos: ${f.detail}`);
}
console.log(
  (total ? `Hay ${total} hallazgos: revísalos antes de publicar.` : "Sin hallazgos.") +
    (warnings ? ` ${warnings} términos para mirar (no frenan).` : "")
);
process.exit(total ? 1 : 0);
