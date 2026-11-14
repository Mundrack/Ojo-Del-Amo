import { MAX_CONFLICT_RETRIES } from "./dish-queue.ts";
import {
  applyMenuTranslations,
  groupByItem,
  planMenuTranslations,
  type MenuSource,
  type TranslationState,
} from "./menu-batch.ts";

/**
 * Lógica del script local `npm run i18n:carta <idioma>` (H10), separada de
 * Supabase y de la terminal para poder probarla con dobles. Reglas:
 *
 *   1. Entra como admin con correo y contraseña (nunca con `service_role`).
 *   2. Si el admin tiene una app autenticadora (H09), pide el código en la
 *      terminal y sube la sesión a `aal2`.
 *   3. Antes de escribir pregunta a la base si la sesión es admin
 *      (`is_admin()`): con la exigencia de MFA encendida y la sesión en
 *      `aal1` no lo es, y el script no escribe nada.
 *   4. Guarda plato por plato con el mismo `update` que usa el panel (RLS),
 *      y solo si el plato no cambió desde que lo leyó (`updated_at`,
 *      revisión TR-05): traducir la carta tarda minutos y mientras tanto el
 *      dueño pudo corregir un texto a mano o el panel pudo traducir el plato.
 *      Si cambió, lo vuelve a leer y rehace la mezcla sobre lo nuevo (hasta
 *      `MAX_CONFLICT_RETRIES` veces); lo ya traducido no se traduce otra vez.
 *   5. Sigue las reglas de la fila 2.4 (`menu-batch.ts`): el nombre queda en
 *      español, lo corregido a mano no se toca y cada traducción deja su
 *      marca. No desmarca «traducción pendiente»: traduce un idioma por vez y
 *      el panel en una computadora termina el resto y lo desmarca.
 */
export interface MenuScriptAuth {
  signIn(email: string, password: string): Promise<void>;
  /** true si hay una app autenticadora verificada. */
  hasSecondFactor(): Promise<boolean>;
  verifyCode(code: string): Promise<void>;
  /** Lo que responde la base: `is_admin()`. */
  isAdmin(): Promise<boolean>;
}

/** Un plato como lo lee el script: con su versión, para no pisar a nadie. */
export interface ScriptDish extends MenuSource {
  updated_at: string;
}

export interface MenuScriptStore {
  list(): Promise<ScriptDish[]>;
  /** El plato como está ahora en la base (null si ya no existe). */
  load(id: string): Promise<ScriptDish | null>;
  /** Guarda solo si el plato no cambió desde `updatedAt`; si cambió, «conflict» sin escribir. */
  update(
    id: string,
    state: TranslationState,
    updatedAt: string
  ): Promise<"saved" | "conflict">;
}

export interface MenuScriptDeps {
  auth: MenuScriptAuth;
  store: MenuScriptStore;
  prompt(question: string): Promise<string>;
  translate(texts: string[], locale: string): Promise<(string | null)[]>;
  log(line: string): void;
}

export interface MenuScriptInput {
  locale: string;
  email: string;
  password: string;
}

export interface MenuScriptSummary {
  /** Platos guardados. */
  updated: number;
  /** Textos que quedaron para revisar (sin guardar). */
  review: number;
  /** Textos traducidos y guardados. */
  texts: number;
  /** Platos que siguieron cambiando mientras se guardaban: quedaron sin tocar. */
  conflicts: number;
}

/**
 * Entra como admin desde la consola (reglas 1 a 3): correo y contraseña, el
 * código de la app autenticadora si la hay, y la base tiene que reconocer la
 * sesión como admin. Lo usan `i18n:carta` y `i18n:completar` (B7.6).
 */
export async function signInAsAdmin(
  auth: MenuScriptAuth,
  prompt: (question: string) => Promise<string>,
  email: string,
  password: string
): Promise<void> {
  await auth.signIn(email, password);
  if (await auth.hasSecondFactor()) {
    const code = (await prompt("Código de la app autenticadora: ")).trim();
    await auth.verifyCode(code);
  }
  if (!(await auth.isAdmin())) {
    throw new Error(
      "La base no reconoce la sesión como admin (¿falta el código de la app?). No se escribió nada."
    );
  }
}

/** Traduce la carta a un idioma desde la consola, con sesión de admin y MFA, y guarda el resultado. */
export async function runMenuTranslation(
  deps: MenuScriptDeps,
  { locale, email, password }: MenuScriptInput
): Promise<MenuScriptSummary> {
  await signInAsAdmin(deps.auth, deps.prompt, email, password);
  const items = await deps.store.list();
  const jobs = planMenuTranslations(items, [locale]);
  deps.log(`${locale}: ${jobs.length} textos de ${items.length} platos por traducir`);
  const summary: MenuScriptSummary = { updated: 0, review: 0, texts: 0, conflicts: 0 };
  if (jobs.length === 0) return summary;

  // Una traducción por texto en español: si el plato cambia y hay que
  // rehacer la mezcla, lo ya traducido no vuelve al modelo.
  const done = new Map<string, string | null>();
  async function translateMissing(texts: string[]) {
    const missing = [...new Set(texts.filter((t) => !done.has(t)))];
    if (missing.length === 0) return;
    const results = await deps.translate(missing, locale);
    missing.forEach((text, i) => done.set(text, results[i] ?? null));
  }
  await translateMissing(jobs.map((j) => j.text));

  for (const itemId of groupByItem(jobs).keys()) {
    let item: ScriptDish | null = items.find((i) => i.id === itemId) ?? null;
    for (let tries = 0; item; tries++) {
      // El plan se rehace sobre la copia que se va a guardar: lo que el dueño
      // corrigió mientras tanto («manual») ya no entra.
      const own = planMenuTranslations([item], [locale]);
      if (own.length === 0) break;
      await translateMissing(own.map((j) => j.text));
      const results = own.map((j) => done.get(j.text) ?? null);
      // También sin ningún texto traducido: la marca del intento evita que el
      // panel lo reintente en cada apertura.
      const state = applyMenuTranslations(item, own, results);
      if ((await deps.store.update(itemId, state, item.updated_at)) === "saved") {
        // Lo que no cupo en la base también quedó en español (menu-batch.ts).
        const saved = own.filter((j) => !!state.translations[j.locale]?.[j.field]).length;
        summary.updated += 1;
        summary.texts += saved;
        summary.review += own.length - saved;
        deps.log(`  ${item.name}: ${saved} texto(s) guardado(s)`);
        break;
      }
      if (tries >= MAX_CONFLICT_RETRIES) {
        summary.conflicts += 1;
        deps.log(`  ${item.name}: cambió mientras se guardaba; quedó sin tocar`);
        break;
      }
      item = await deps.store.load(itemId);
    }
  }
  return summary;
}
