#!/usr/bin/env node
/**
 * Verificación de internacionalización (docs/20). Sin dependencias.
 *
 *  1. Cada `messages/<idioma>.json` tiene exactamente las mismas claves que
 *     `messages/es.json` (el español es la fuente).
 *  2. Cada mensaje usa los mismos marcadores `{nombre}` y etiquetas `<x>` en
 *     todos los idiomas, y ninguno está vacío.
 *  3. Los componentes de la web pública y del panel no contienen texto
 *     visible fuera de i18n (heurística sobre texto JSX, atributos, series de
 *     gráficos y avisos con cadenas fijas; de los .ts, solo los avisos).
 *  4. Los archivos de `messages/` son exactamente los idiomas de `LOCALES`
 *     (i18n/config.ts), y `messages/pendientes/<idioma>.json` (lo que dejó la
 *     traducción automática sin revisar) solo nombra claves que existen, con
 *     un motivo conocido (`i18n/pending.ts`).
 *  5. B7.6: un texto de fr, it, de, pt o zh igual al inglés (y distinto del
 *     español) está anotado en pendientes o es de los que se escriben igual
 *     (`messages/revisadas/igual-al-ingles.json`); si no, es un texto nuevo
 *     que quedó en inglés sin que nadie lo sepa.
 *
 * Uso: `npm run i18n:check`. Sale con código 1 si algo falla.
 */
import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { LOCALES } from "../i18n/config.ts";
import { PENDING_REASONS } from "../i18n/pending.ts";
import { flatten } from "./mensajes-pure.mjs";

const ROOT = process.cwd();
const MESSAGES_DIR = join(ROOT, "messages");
const SOURCE_LOCALE = "es";
/** Carpetas y archivos de la web pública que deben pasar por i18n. */
const SCAN_TARGETS = [
  "app/(public)",
  "components/public",
  "components/LanguageMenu.tsx",
  "components/ThemeToggle.tsx",
  // La 404 global y la ficha de Google también son web pública (H02).
  "app/not-found.tsx",
  "app/error.tsx",
  "components/seo",
  // B7.6: el panel entero. Antes entraba pantalla por pantalla, en una lista
  // que solo crecía (DR4, hallazgo i18n-a11y-perf-19 de docs/26); ahora toda
  // pantalla nueva se revisa sin tener que anotarla aquí.
  "app/admin",
  "components/admin",
  // G07: consola de la plataforma (parámetros legales).
  "components/platform",
];
/** Textos fijos permitidos (marcas y símbolos que no se traducen). */
const ALLOWED_TEXT = new Set([
  "El Ojo del Amo",
  "Idioma / Language",
  "Uber Eats",
  "WhatsApp",
  "Facebook",
  "Instagram",
  // Unidad que se escribe igual en los siete idiomas («· 3.2 km»).
  "km",
]);
const MIN_WORD_LETTERS = 2;

const problems = [];

// ---------------------------------------------------------------- mensajes
/**
 * Firma de los marcadores de un mensaje: argumentos `{x}` de primer nivel
 * (sin entrar en las opciones de plural/select) y etiquetas `<x>`.
 */
function markers(message) {
  const args = new Set();
  let depth = 0;
  for (let i = 0; i < message.length; i++) {
    const ch = message[i];
    if (ch === "{") {
      if (depth === 0) {
        const m = /^\{\s*([a-zA-Z_][a-zA-Z0-9_]*)/.exec(message.slice(i));
        if (m) args.add(m[1]);
      }
      depth++;
    } else if (ch === "}") {
      depth = Math.max(0, depth - 1);
    }
  }
  const tags = [...message.matchAll(/<([a-zA-Z_]+)>/g)].map((m) => m[1]);
  return [...args].sort().join(",") + "|" + [...new Set(tags)].sort().join(",");
}

const locales = readdirSync(MESSAGES_DIR)
  .filter((f) => f.endsWith(".json"))
  .map((f) => f.replace(/\.json$/, ""));
const expectedLocales = [...LOCALES].sort().join(",");
if ([...locales].sort().join(",") !== expectedLocales) {
  problems.push(
    `messages/ tiene [${locales.join(", ")}] y LOCALES es [${[...LOCALES].join(", ")}]: ` +
      "agrega el idioma en i18n/config.ts y corre `npm run i18n:add -- <código>`, o borra el archivo sobrante"
  );
}
const messages = Object.fromEntries(
  locales.map((l) => [
    l,
    flatten(
      JSON.parse(readFileSync(join(MESSAGES_DIR, `${l}.json`), "utf8")),
      "",
      new Map()
    ),
  ])
);
const source = messages[SOURCE_LOCALE];
if (!source) {
  console.error(`Falta messages/${SOURCE_LOCALE}.json`);
  process.exit(1);
}

for (const locale of locales) {
  const map = messages[locale];
  for (const [key, value] of map) {
    if (typeof value !== "string" || !value.trim()) {
      problems.push(`${locale}.json · "${key}" está vacío`);
    }
    if (locale === SOURCE_LOCALE) continue;
    if (!source.has(key)) problems.push(`${locale}.json · "${key}" no existe en es.json`);
    else if (markers(source.get(key)) !== markers(value)) {
      problems.push(`${locale}.json · "${key}" usa marcadores distintos a es.json`);
    }
  }
  if (locale === SOURCE_LOCALE) continue;
  for (const key of source.keys()) {
    if (!map.has(key)) problems.push(`${locale}.json · falta "${key}"`);
  }
}

// --------------------------------------- pendientes de la traducción automática
const PENDING_DIR = join(MESSAGES_DIR, "pendientes");
const KNOWN_REASONS = new Set(PENDING_REASONS);
const pendingCounts = new Map();
const pendingByLocale = new Map();
if (existsSync(PENDING_DIR)) {
  for (const file of readdirSync(PENDING_DIR).filter((f) => f.endsWith(".json"))) {
    const locale = file.replace(/\.json$/, "");
    const entries = Object.entries(
      JSON.parse(readFileSync(join(PENDING_DIR, file), "utf8"))
    );
    if (!locales.includes(locale) || locale === SOURCE_LOCALE) {
      problems.push(`pendientes/${file} no corresponde a un idioma de LOCALES`);
    }
    for (const [key, reason] of entries) {
      if (!source.has(key))
        problems.push(`pendientes/${file} · "${key}" ya no existe en es.json`);
      if (!KNOWN_REASONS.has(reason))
        problems.push(
          `pendientes/${file} · "${key}" tiene un motivo desconocido: ${reason}`
        );
    }
    pendingCounts.set(locale, entries.length);
    pendingByLocale.set(locale, Object.fromEntries(entries));
  }
}

// ------------------------------- B7.6: lo que quedó en inglés sin que nadie lo sepa
const SAME_AS_ENGLISH_FILE = join(MESSAGES_DIR, "revisadas", "igual-al-ingles.json");
const ENGLISH_LOCALE = "en";
/** Por idioma, las claves revisadas que se escriben igual que en inglés («Notes», «Version {version}»). */
const sameAsEnglish = existsSync(SAME_AS_ENGLISH_FILE)
  ? JSON.parse(readFileSync(SAME_AS_ENGLISH_FILE, "utf8"))
  : {};
const LETTERS = /\p{L}{2,}/u;
const english = messages[ENGLISH_LOCALE] ?? new Map();
for (const locale of locales) {
  if (locale === SOURCE_LOCALE || locale === ENGLISH_LOCALE) continue;
  const listed = new Set(sameAsEnglish[locale] ?? []);
  const pending = pendingByLocale.get(locale) ?? {};
  for (const [key, value] of messages[locale]) {
    // Igual al inglés y distinto del español: la marca o un símbolo son iguales en los tres.
    const same =
      value === english.get(key) &&
      value !== source.get(key) &&
      LETTERS.test(String(value).replace(/\{[^}]*\}/g, ""));
    if (listed.has(key)) {
      if (!same)
        problems.push(
          `revisadas/igual-al-ingles.json · ${locale} · "${key}" ya no es igual al inglés: sácala de la lista`
        );
    } else if (same && pending[key] === undefined) {
      problems.push(
        `${locale}.json · "${key}" quedó igual al inglés sin anotar: complétala (npm run i18n:completar), anótala en pendientes/${locale}.json o, si se escribe igual, agrégala a revisadas/igual-al-ingles.json`
      );
    }
  }
  for (const key of listed)
    if (!source.has(key))
      problems.push(
        `revisadas/igual-al-ingles.json · ${locale} · "${key}" ya no existe en es.json`
      );
}

// ------------------------------------------------- texto fuera de i18n (web)
function listFiles(target) {
  const full = join(ROOT, target);
  if (statSync(full).isFile()) return [full];
  const out = [];
  for (const entry of readdirSync(full, { withFileTypes: true })) {
    const path = join(full, entry.name);
    if (entry.isDirectory()) out.push(...listFiles(relative(ROOT, path)));
    // B7.6: también los .ts (hooks y ayudas), por los avisos que muestran.
    else if (/\.tsx?$/.test(entry.name) && !entry.name.endsWith(".d.ts")) out.push(path);
  }
  return out;
}

function stripComments(code) {
  return code
    .replace(/\/\*[\s\S]*?\*\//g, "")
    .replace(/^\s*\/\/.*$/gm, "")
    .replace(/<style jsx[^>]*>[\s\S]*?<\/style>/g, "");
}

const WORD = new RegExp(`[A-Za-zÁÉÍÓÚÑáéíóúñ]{${MIN_WORD_LETTERS},}`);
/**
 * Lo que queda entre `>` y `<` de genéricos o expresiones, no texto de
 * interfaz. La comilla invertida es de una plantilla (`a > MAX ? `${a}…` : a`).
 */
const CODE_LIKE = /[;=()[\]|&`]|\b(?:const|return|extends|keyof|typeof)\b/;
function isVisibleText(text) {
  const clean = text.replace(/\s+/g, " ").trim();
  return (
    clean !== "" && WORD.test(clean) && !CODE_LIKE.test(clean) && !ALLOWED_TEXT.has(clean)
  );
}

/**
 * Texto entre una etiqueta y la siguiente, sin expresiones `{…}` de por
 * medio. El `>` de una flecha (`=> Promise<R>`) no cierra una etiqueta
 * (B7.6: daba «Promise» como texto fijo).
 */
const JSX_TEXT = /(?<!=)>([^<>{}]*)<(?=\/|[A-Za-z])/g;
/**
 * B7.6: el texto pegado a una expresión («Neto {monto}», «{n} días»), que
 * JSX_TEXT no ve porque corta en la llave.
 */
const JSX_TEXT_BEFORE_EXPR = /(?<!=)>([^<>{}]+)\{/g;
const JSX_TEXT_AFTER_EXPR = /\}([^<>{}]+)<(?=\/|[A-Za-z])/g;
/** `label` es la etiqueta de los componentes del panel (B7.6: tarjetas y campos). */
const TEXT_ATTRS = "placeholder|aria-label|title|alt|label";
const LITERAL_ATTR = new RegExp(`\\b(${TEXT_ATTRS})="([^"]*)"`, "g");
/** El mismo atributo con una plantilla: `label={`Neto hoy · ${x}`}`. */
const TEMPLATE_ATTR = new RegExp(`\\b(${TEXT_ATTRS})=\\{\\s*\`([^\`]*)\`\\s*\\}`, "g");
/**
 * El nombre de una serie de un gráfico (`<Bar name="Ingresos">`) sale en la
 * leyenda y en el globo. Los `name` de los campos de un formulario van en
 * minúscula, así que solo se mira el que empieza con mayúscula.
 */
const SERIES_NAME = /\bname="([A-ZÁÉÍÓÚÑ][^"]*)"/g;
/**
 * El texto fijo de un aviso, también dentro de una expresión (B7.6:
 * `toast.success(ok ? "Guardado" : "Falló")`, `?? "…"`, plantillas). Las
 * claves de `t("…")` no cuentan.
 */
const TOAST_CALL = /toast\.(?:error|success|info|warning|message)\(/g;
const KEY_LIKE = /^[a-z0-9_.]+$/;
function toastLiterals(code) {
  const found = [];
  for (const m of code.matchAll(TOAST_CALL)) {
    let depth = 1;
    let i = m.index + m[0].length;
    const start = i;
    while (i < code.length && depth > 0) {
      if (code[i] === "(") depth++;
      else if (code[i] === ")") depth--;
      i++;
    }
    const args = code
      .slice(start, i - 1)
      .replace(/\bt[A-Za-z]*\(\s*(["'`])[^"'`]*\1/g, "t(KEY")
      .replace(/\$\{[^}]*\}/g, " ");
    for (const lit of args.matchAll(/(["'`])([^"'`]*)\1/g)) {
      if (isVisibleText(lit[2]) && !KEY_LIKE.test(lit[2].trim()))
        found.push(lit[2].trim());
    }
  }
  return found;
}

for (const target of SCAN_TARGETS) {
  for (const file of listFiles(target)) {
    const code = stripComments(readFileSync(file, "utf8"));
    const rel = relative(ROOT, file).split("\\").join("/");
    for (const text of toastLiterals(code)) {
      problems.push(`${rel} · aviso con texto fijo: "${text}"`);
    }
    // En un .ts no hay JSX: solo cuentan sus avisos.
    if (!file.endsWith(".tsx")) continue;
    for (const re of [JSX_TEXT, JSX_TEXT_BEFORE_EXPR, JSX_TEXT_AFTER_EXPR]) {
      for (const m of code.matchAll(re)) {
        if (isVisibleText(m[1]))
          problems.push(`${rel} · texto JSX fijo: "${m[1].trim()}"`);
      }
    }
    for (const m of code.matchAll(LITERAL_ATTR)) {
      if (isVisibleText(m[2])) problems.push(`${rel} · ${m[1]} fijo: "${m[2]}"`);
    }
    for (const m of code.matchAll(TEMPLATE_ATTR)) {
      const fixed = m[2].replace(/\$\{[^}]*\}/g, " ");
      if (isVisibleText(fixed)) problems.push(`${rel} · ${m[1]} fijo: \`${m[2]}\``);
    }
    for (const m of code.matchAll(SERIES_NAME)) {
      if (isVisibleText(m[1])) problems.push(`${rel} · serie de gráfico fija: "${m[1]}"`);
    }
  }
}

if (problems.length > 0) {
  console.error(`i18n: ${problems.length} problema(s)\n`);
  for (const p of problems) console.error(`  - ${p}`);
  process.exit(1);
}
const pendingSummary = [...pendingCounts]
  .filter(([, n]) => n > 0)
  .map(([l, n]) => `${l}: ${n}`)
  .join(", ");
console.log(
  `i18n OK · ${locales.length} idiomas (${locales.join(", ")}) · ${source.size} claves · web pública y panel sin texto fijo` +
    (pendingSummary ? ` · por revisar (traducción automática) → ${pendingSummary}` : "")
);
