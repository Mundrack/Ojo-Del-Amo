#!/usr/bin/env node
/**
 * Traduce los platos de la carta desde la terminal (H10, docs/20): lo mismo
 * que «Traducir lo pendiente» del panel, para cuando el navegador del admin
 * no puede con el modelo (se descarga una vez a node_modules/.cache).
 *
 *   npm run i18n:carta -- pt
 *
 * Entra como admin con ADMIN_EMAIL y ADMIN_PASSWORD de `.env.local` (o los
 * pide), pide el código de la app autenticadora si existe (H09) y guarda
 * plato por plato con el mismo `update` del panel: RLS manda, nunca se usa
 * la clave `service_role`. Sigue las reglas de la fila 2.4: traduce la
 * descripción, el combo y el aviso que faltan o quedaron viejos; el nombre
 * queda en español y lo corregido a mano no se toca. Cada plato se guarda solo
 * si no cambió desde que se leyó (`updated_at`); si cambió (el dueño lo
 * corrigió en el panel mientras tanto), se relee y se mezcla sobre lo nuevo.
 * Escribe en la base a la que apunte `.env.local`: en producción, solo con
 * permiso.
 */
import { createInterface } from "node:readline/promises";
import { stdin, stdout } from "node:process";
import { join } from "node:path";
import { LOCALES } from "../i18n/config.ts";
import { createRunner } from "../lib/translate/engine.ts";
import { routeFor, translateTexts } from "../lib/translate/index.ts";
import { runMenuTranslation } from "../lib/translate/menu-script.ts";
import { adminSession, askHidden, endSession } from "./sesion-admin.mjs";
import { assertLocalOrAllowed } from "./solo-local.mjs";

const CACHE_DIR = join(process.cwd(), "node_modules", ".cache", "ojo-traduccion");
const MENU_COLUMNS =
  "id, name, description, combo_description, availability_note, translations, translations_auto, updated_at";

const locale = process.argv[2];
if (!locale || !LOCALES.includes(locale) || !routeFor(locale)) {
  console.error("Uso: npm run i18n:carta -- <idioma de LOCALES con ruta de traducción>");
  process.exit(1);
}
const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
if (!url || !anonKey) {
  console.error(
    "Faltan NEXT_PUBLIC_SUPABASE_URL y NEXT_PUBLIC_SUPABASE_ANON_KEY (.env.local)."
  );
  process.exit(1);
}
// F-176 (regla B13): escribe en menu_items; fuera del local, solo con --allow-remote.
assertLocalOrAllowed(url);

const rl = createInterface({ input: stdin, output: stdout });
const email = process.env.ADMIN_EMAIL ?? (await rl.question("Correo del admin: "));
const password = process.env.ADMIN_PASSWORD ?? (await askHidden(rl, "Contraseña: "));
const { supabase, auth } = adminSession(url, anonKey);

function fail(error) {
  throw new Error(error.message ?? String(error));
}

const store = {
  async list() {
    const { data, error } = await supabase
      .from("menu_items")
      .select(MENU_COLUMNS)
      .order("sort_order");
    if (error) fail(error);
    return data ?? [];
  },
  async load(id) {
    const { data, error } = await supabase
      .from("menu_items")
      .select(MENU_COLUMNS)
      .eq("id", id)
      .maybeSingle();
    if (error) fail(error);
    return data ?? null;
  },
  async update(id, { translations, translations_auto }, updatedAt) {
    const { data, error } = await supabase
      .from("menu_items")
      .update({ translations, translations_auto })
      .eq("id", id)
      .eq("updated_at", updatedAt)
      .select("id");
    if (error) fail(error);
    return (data ?? []).length > 0 ? "saved" : "conflict";
  },
};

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
const translate = async (texts, target) =>
  (
    await translateTexts(texts, target, {
      runStep: runner.run,
      onProgress: (done, total) => console.log(`  ${done}/${total} textos`),
    })
  ).map((r) => r.text);

try {
  const summary = await runMenuTranslation(
    { auth, store, prompt: (q) => rl.question(q), translate, log: console.log },
    { locale, email, password }
  );
  console.log(
    `${locale}: ${summary.updated} platos guardados, ${summary.texts} textos traducidos, ${summary.review} quedaron en español para traducir a mano, ${summary.conflicts} cambiaron mientras se guardaban y quedaron sin tocar.`
  );
  console.log(
    "Los nombres quedan en español. Revisa las traducciones en el panel («Ver o corregir traducciones»)."
  );
} finally {
  rl.close();
  await runner.dispose();
  await endSession(supabase);
}
