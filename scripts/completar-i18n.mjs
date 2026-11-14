#!/usr/bin/env node
/**
 * Completa los idiomas de la interfaz (B7.6 del plan de cierre; docs/20,
 * «Completar los idiomas»): toma las claves que en fr, it, de, pt y zh siguen
 * sin traducir (por defecto las `copia_en` que deja cada texto nuevo del
 * panel, y las que falten) y las traduce con el motor que se elija:
 *
 *   npm run i18n:completar -- --engine ai     la IA del servidor (Edge Function
 *                                             `translate`, acción `texts`), con
 *                                             la sesión del dueño
 *   npm run i18n:completar -- --engine local  los modelos de esta computadora (H10)
 *
 *   fr it …           solo esos idiomas (por defecto los cinco)
 *   --motivos a,b     qué motivos de pendientes se completan (por defecto copia_en)
 *   --solo <prefijo>  solo las claves que empiezan así (admin., guided.…)
 *   --limite <n>      como mucho n claves
 *   --max-usd <usd>   (IA) gasto máximo de la corrida, 0,50 por defecto: no
 *                     empieza una petición cuyo peor caso lo pasaría
 *   --dir <carpeta>   otra carpeta de mensajes (por defecto messages/)
 *   --simular         no traduce ni escribe: cuántas claves y cuánto costaría
 *   --si              no pregunta antes de usar la IA de un servidor que no es el local
 *   --allow-remote    (IA) deja usar un servidor que no es el local (F-176,
 *                     regla B13; producción, con permiso del dueño)
 *
 * Lo traducido queda con su marca en pendientes («auto_ai» la IA, «auto» el
 * local) para `npm run i18n:revisar`; lo que no pasó la revisión sigue como
 * estaba y sale en el resumen con su motivo (los plurales ICU van a mano).
 * Guarda después de cada petición: si se corta, se retoma donde iba. Con la
 * IA, el gasto lo frena además el tope de la traducción en la base (0,50 USD
 * al mes) y cada llamada queda en `ai_runs`. La IA de producción, solo con
 * permiso del dueño: pregunta antes, salvo con `--si`.
 */
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { createInterface } from "node:readline/promises";
import { stdin, stdout } from "node:process";
import { prepareText, TEXTS_MAX_ITEMS } from "../lib/ai/translate-texts.ts";
import { reviewText } from "../lib/ai/translate-texts-reply.ts";
import { assertLocalOrAllowed, isLocalSupabase } from "./solo-local.mjs";
import { signInAsAdmin } from "../lib/translate/menu-script.ts";
import { TEXTS_GLOSSARY } from "../supabase/functions/_shared/ai/translate-glossary.ts";
import {
  applyResult,
  chargedUsd,
  ENGINE_MARK,
  fitsBudget,
  parseArgs,
  requestWorstUsd,
  sanitizeResult,
  selectKeys,
  unionKeys,
} from "./completar-i18n-pure.mjs";
import { flatten, rebuild, sortedObject, writeJsonAtomic } from "./mensajes-pure.mjs";
import { adminSession, askHidden, endSession } from "./sesion-admin.mjs";

/** Mensajes por tanda del motor local; se guarda al terminar cada una. */
const LOCAL_CHUNK = 24;
/** Cuántas claves ICU se listan al final para traducirlas a mano. */
const ICU_LISTED = 40;

const parsed = parseArgs(process.argv.slice(2));
if (!parsed.ok) {
  console.error(parsed.message);
  process.exit(1);
}
const opts = parsed.options;
const dir = opts.dir ?? join(process.cwd(), "messages");
const readJson = (path, fallback) =>
  existsSync(path) ? JSON.parse(readFileSync(path, "utf8")) : fallback;

const sourceTree = readJson(join(dir, "es.json"), null);
if (!sourceTree) {
  console.error(`Falta ${join(dir, "es.json")}.`);
  process.exit(1);
}
const source = flatten(sourceTree);
const english = flatten(readJson(join(dir, "en.json"), {}));
const maps = {};
const pending = {};
const perLocale = {};
for (const l of opts.locales) {
  maps[l] = flatten(readJson(join(dir, `${l}.json`), {}));
  pending[l] = readJson(join(dir, "pendientes", `${l}.json`), {});
  // Una clave que falta entra con el inglés como copia_en: así `rebuild` nunca
  // la llena en español sin marca, aunque `--limite` o `--solo` la dejen fuera.
  for (const [key, text] of source)
    if (!maps[l].has(key)) {
      maps[l].set(key, english.get(key) || text);
      pending[l][key] = "copia_en";
    }
  perLocale[l] = selectKeys({
    source,
    target: maps[l],
    pending: pending[l],
    reasons: opts.reasons,
    prefix: opts.prefix,
    english,
  });
}
const keys = unionKeys(source, perLocale, opts.limit);
const wanted = Object.fromEntries(opts.locales.map((l) => [l, new Set(perLocale[l])]));
const wantedBy = (key) => opts.locales.filter((l) => wanted[l].has(key));
const items = keys.map((key) => ({
  key,
  es: source.get(key),
  en: english.get(key) || source.get(key),
}));
const itemsByKey = new Map(items.map((item) => [item.key, item]));
/** Ctrl-C: se para al terminar la petición en curso; un segundo Ctrl-C corta ya. */
let stopRequested = false;
const tally = { done: 0, failed: {} };

function save() {
  for (const l of opts.locales) {
    writeJsonAtomic(join(dir, `${l}.json`), rebuild(sourceTree, maps[l]));
    writeJsonAtomic(join(dir, "pendientes", `${l}.json`), sortedObject(pending[l]));
  }
}

function stopOnCtrlC() {
  process.once("SIGINT", () => {
    stopRequested = true;
    console.log("\nSe para al terminar la petición en curso (otro Ctrl-C corta ya).");
    process.once("SIGINT", () => process.exit(130));
  });
}

function chunks(list) {
  const out = [];
  for (let i = 0; i < list.length; i += TEXTS_MAX_ITEMS)
    out.push(list.slice(i, i + TEXTS_MAX_ITEMS));
  return out;
}

/** La acción `texts` de la Edge Function; un fallo de red vuelve como `{ok:false}` con su motivo. */
async function callTexts(url, anonKey, token, chunk) {
  try {
    const response = await fetch(`${url}/functions/v1/translate`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${token}`,
        apikey: anonKey,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ action: "texts", items: chunk }),
    });
    const body = await response.json().catch(() => null);
    return body && typeof body === "object"
      ? body
      : {
          ok: false,
          message: `La función respondió ${response.status} sin un cuerpo válido.`,
        };
  } catch (err) {
    return { ok: false, message: `No se pudo llamar a la función: ${err.message}` };
  }
}

async function completeWithAi() {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !anonKey) {
    console.error(
      "Faltan NEXT_PUBLIC_SUPABASE_URL y NEXT_PUBLIC_SUPABASE_ANON_KEY (.env.local)."
    );
    return;
  }
  const host = new URL(url).hostname;
  // F-176 (regla B13): la IA de otro servidor, solo con --allow-remote.
  assertLocalOrAllowed(url, opts.allowRemote ? ["--allow-remote"] : []);
  const rl = createInterface({ input: stdin, output: stdout });
  const { supabase, auth } = adminSession(url, anonKey);
  try {
    if (!isLocalSupabase(url) && !opts.yes) {
      const answer = await rl.question(
        `Vas a usar la IA del servidor ${host} con tu sesión, hasta ${opts.maxUsd} USD. ¿Seguir? (s/N) `
      );
      if (answer.trim().toLowerCase() !== "s") return console.log("No se hizo nada.");
    }
    const email = process.env.ADMIN_EMAIL || (await rl.question("Correo del admin: "));
    const password = process.env.ADMIN_PASSWORD || (await askHidden(rl, "Contraseña: "));
    await signInAsAdmin(auth, (q) => rl.question(q), email, password);
    // Sin preguntas pendientes, Ctrl-C ya no queda en manos de readline.
    rl.close();
    stopOnCtrlC();
    let spent = 0;
    for (const chunk of chunks(items)) {
      if (stopRequested) break;
      const worst = requestWorstUsd(chunk, TEXTS_GLOSSARY);
      if (!fitsBudget(spent, worst, opts.maxUsd)) {
        console.log(
          `Se para: la próxima petición podría costar ${worst.toFixed(3)} USD y van ${spent.toFixed(3)} de ${opts.maxUsd}.`
        );
        break;
      }
      // getSession renueva el token si venció: una corrida larga pasa de la hora.
      const { data } = await supabase.auth.getSession();
      const res = await callTexts(url, anonKey, data.session?.access_token ?? "", chunk);
      if (!res.ok) {
        console.error(`El servidor respondió: ${res.message}`);
        break;
      }
      if (res.mode === "simulado" && !opts.dir) {
        console.error(
          "La función respondió con el simulado (pila local sin clave): sus «(fr) …» no van a messages/. Usa --dir con una copia."
        );
        break;
      }
      if (!Array.isArray(res.results)) {
        console.error("La función respondió sin la lista de resultados: se para.");
        break;
      }
      for (const raw of res.results) {
        const result = sanitizeResult(raw, itemsByKey, reviewText);
        if (!result) continue;
        applyResult({
          result,
          wanted: wantedBy(result.key),
          maps,
          pending,
          english: itemsByKey.get(result.key).en,
          mark: ENGINE_MARK.ai,
          tally,
        });
      }
      spent += chargedUsd(res.spent_usd, worst);
      save();
      console.log(`  ${tally.done} traducciones guardadas · ${spent.toFixed(4)} USD`);
      if (res.stopped) {
        console.log(`Se detuvo: ${res.stopped.message}`);
        break;
      }
    }
  } finally {
    rl.close();
    await endSession(supabase);
  }
}

async function completeLocally() {
  // Se cargan solo aquí: con la IA no hace falta bajar ni abrir los modelos.
  const { createRunner } = await import("../lib/translate/engine.ts");
  const { translateTexts } = await import("../lib/translate/index.ts");
  const runner = createRunner({
    cacheDir: join(process.cwd(), "node_modules", ".cache", "ojo-traduccion"),
  });
  try {
    for (const locale of opts.locales) {
      const mine = items.filter((item) => wanted[locale].has(item.key));
      for (let i = 0; i < mine.length; i += LOCAL_CHUNK) {
        const slice = mine.slice(i, i + LOCAL_CHUNK);
        const out = await translateTexts(
          slice.map((item) => item.es),
          locale,
          { runStep: runner.run }
        );
        slice.forEach((item, j) => {
          const text = out[j].text;
          const failure = text ? reviewText(item, locale, text) : out[j].reason;
          applyResult({
            result: failure
              ? { key: item.key, translations: {}, failed: { [locale]: failure } }
              : { key: item.key, translations: { [locale]: text }, failed: {} },
            wanted: [locale],
            maps,
            pending,
            english: item.en,
            mark: ENGINE_MARK.local,
            tally,
          });
        });
        save();
        console.log(
          `  ${locale} · ${Math.min(i + LOCAL_CHUNK, mine.length)}/${mine.length}`
        );
      }
    }
  } finally {
    await runner.dispose();
  }
}

console.log(
  `${keys.length} claves por completar (${opts.locales.map((l) => `${l}: ${perLocale[l].length}`).join(" · ")})`
);
if (keys.length > 0 && opts.dryRun) {
  if (opts.engine === "ai") {
    const worst = chunks(items).reduce(
      (s, c) => s + requestWorstUsd(c, TEXTS_GLOSSARY),
      0
    );
    console.log(
      `Con la IA: ${chunks(items).length} peticiones; como mucho ${worst.toFixed(3)} USD (lo real suele ser bastante menos).`
    );
  }
} else if (keys.length > 0) {
  if (opts.engine === "ai") await completeWithAi();
  else await completeLocally();
  const failures = Object.entries(tally.failed)
    .map(([why, n]) => `${why}: ${n}`)
    .join(", ");
  console.log(
    `Listo: ${tally.done} traducciones guardadas${failures ? `; siguen como estaban → ${failures}` : ""}.`
  );
  const icu = items.filter((item) => prepareText(item) === null).map((item) => item.key);
  if (icu.length)
    console.log(
      `Plurales ICU para traducir a mano (${icu.length}): ${icu.slice(0, ICU_LISTED).join(", ")}${icu.length > ICU_LISTED ? "…" : ""}`
    );
  console.log("Sigue: npm run i18n:revisar y npm run i18n:check.");
}
