import { DEFAULT_LOCALE } from "../../i18n/config.ts";
import { compactTranslations } from "../menu-i18n.ts";
import type { MenuItemTranslation, MenuTranslations } from "../types.ts";
import { detectLanguage } from "./detect-pure.ts";
import { sourceFingerprint } from "./fingerprint.ts";

// La huella vive en fingerprint.ts desde B7.4 (la usa también la carta pública).
export { sourceFingerprint } from "./fingerprint.ts";

/**
 * Qué textos de la carta traduce el traductor automático y cómo se guarda
 * el resultado (H10; reglas de la fila 2.4 del plan del dueño desde el
 * 2026-10-15). Módulo puro, compartido por el panel (Web Worker) y el script
 * local (`npm run i18n:carta`).
 *
 *   · El nombre del plato queda en español: solo se traducen la
 *     descripción, el combo y el aviso (`AUTO_FIELDS`). Un nombre traducido
 *     lo escribe el dueño a mano («Black Sheep»).
 *   · `translations_auto` guarda, por idioma y campo, la huella del español
 *     del que salió cada traducción automática, o `MANUAL_MARK` si el dueño
 *     la corrigió. Si el español cambia, la automática se rehace; la
 *     corregida nunca se pisa.
 *   · Una traducción sin marca es anterior a la fila 2.4 (H10 o a mano): se
 *     respeta tal cual.
 *   · Un texto que el modelo no pudo traducir queda en español con la huella
 *     de ese intento: no se reintenta en cada apertura del panel, solo
 *     cuando el español cambia o con `retryFailed` (Configuración → Idiomas
 *     y «Reintentar»).
 *   · Lo que la base rechazaría tampoco se guarda (revisión TR-02): una
 *     traducción de más de `MAX_TRANSLATION_CHARS` cuenta como «no se pudo»,
 *     y si la columna entera pasara de `MAX_TRANSLATIONS_JSON_CHARS` se
 *     quitan las automáticas más largas de esta pasada.
 */
export interface MenuSource {
  id: string;
  name: string;
  description?: string | null;
  combo_description?: string | null;
  availability_note?: string | null;
  translations?: MenuTranslations | null;
  /** `menu_items.translations_auto`: `{idioma: {campo: huella | "manual"}}`. */
  translations_auto?: MenuTranslations | null;
}

/** Campos que traduce el traductor automático; el nombre queda en español. */
export const AUTO_FIELDS = [
  "description",
  "combo_description",
  "availability_note",
] as const;
export type AutoField = (typeof AUTO_FIELDS)[number];

/** Marca de una traducción corregida a mano: el traductor no la toca. */
export const MANUAL_MARK = "manual";

/**
 * Tope de cada texto traducido: el de `is_translations` (y el de
 * `menu_items.description`). Una traducción más larga la rechazaría la base.
 */
export const MAX_TRANSLATION_CHARS = 600;
/** Tope de la columna entera: `is_translations` exige `char_length(p::text) <= 8000`. */
export const MAX_TRANSLATIONS_JSON_CHARS = 8000;

export interface MenuJob {
  itemId: string;
  locale: string;
  field: AutoField;
  /** Texto en español que se traduce. */
  text: string;
}

/** Lo que se guarda de un plato traducido: sus traducciones y sus marcas. */
export interface TranslationState {
  translations: MenuTranslations;
  translations_auto: MenuTranslations;
}

/**
 * Estado de un campo en un idioma:
 *   · `none`: no hay español que traducir.
 *   · `legacy`: traducción anterior a la fila 2.4 (sin marca); se respeta.
 *   · `manual`: corregida a mano; nunca se pisa.
 *   · `done`: traducción automática del español actual.
 *   · `failed`: el modelo no pudo con el español actual; queda en español.
 *   · `stale`: automática de un español que ya cambió; se rehace.
 *   · `missing`: hay español y no hay traducción; se hace.
 */
export type FieldState =
  "none" | "legacy" | "manual" | "done" | "failed" | "stale" | "missing";

function clean(value: string | null | undefined): string {
  return typeof value === "string" ? value.trim() : "";
}

/**
 * B7.3: los campos de un plato cuyo texto no parece español
 * (`detectLanguage`). El traductor del navegador no los traduce (saldría
 * basura) y el plato queda pendiente: con el motor «ai», el servidor los pasa
 * a español y los traduce.
 */
export function foreignFields(item: MenuSource): AutoField[] {
  return AUTO_FIELDS.filter((f) => {
    const text = clean(item[f]);
    return text !== "" && detectLanguage(text) !== "es";
  });
}

/** En qué estado está un campo de un plato en un idioma (ver `FieldState`). */
export function fieldState(
  item: MenuSource,
  locale: string,
  field: AutoField
): FieldState {
  const source = clean(item[field]);
  const text = clean(item.translations?.[locale]?.[field]);
  const mark = item.translations_auto?.[locale]?.[field];
  if (mark === MANUAL_MARK && text) return "manual";
  if (!source) return "none";
  if (!mark || mark === MANUAL_MARK) return text ? "legacy" : "missing";
  if (mark !== sourceFingerprint(source)) return "stale";
  return text ? "done" : "failed";
}

/**
 * Un trabajo por campo que el traductor debe hacer: los que faltan y los
 * que quedaron viejos; con `retryFailed`, también los que el modelo no pudo
 * traducir (el reintento a pedido).
 */
export function planMenuTranslations(
  items: readonly MenuSource[],
  locales: readonly string[],
  { retryFailed = false }: { retryFailed?: boolean } = {}
): MenuJob[] {
  const jobs: MenuJob[] = [];
  for (const item of items) {
    const foreign = new Set(foreignFields(item));
    for (const locale of locales) {
      if (locale === DEFAULT_LOCALE) continue;
      for (const field of AUTO_FIELDS) {
        if (foreign.has(field)) continue;
        const state = fieldState(item, locale, field);
        if (
          state === "missing" ||
          state === "stale" ||
          (retryFailed && state === "failed")
        ) {
          jobs.push({ itemId: item.id, locale, field, text: clean(item[field]) });
        }
      }
    }
  }
  return jobs;
}

function copy(value: MenuTranslations | null | undefined): MenuTranslations {
  const out: MenuTranslations = {};
  for (const [locale, fields] of Object.entries(value ?? {})) out[locale] = { ...fields };
  return out;
}

function withoutField(fields: MenuItemTranslation | undefined, field: AutoField) {
  const rest = { ...fields };
  delete rest[field];
  return rest;
}

/**
 * Traducciones automáticas cuyo español quedó vacío (el dueño borró la
 * descripción): se quitan con su marca. Las manuales y las anteriores a 2.4
 * no se tocan.
 */
function pruneOrphans(item: MenuSource, state: TranslationState): TranslationState {
  for (const [locale, marks] of Object.entries(state.translations_auto)) {
    for (const field of AUTO_FIELDS) {
      const mark = marks[field];
      if (!mark || mark === MANUAL_MARK || clean(item[field])) continue;
      state.translations[locale] = withoutField(state.translations[locale], field);
      state.translations_auto[locale] = withoutField(
        state.translations_auto[locale],
        field
      );
    }
  }
  return state;
}

/** true si el plato tiene una traducción automática de un español que ya no existe. */
export function hasOrphanTranslations(item: MenuSource): boolean {
  return Object.values(item.translations_auto ?? {}).some((marks) =>
    AUTO_FIELDS.some((f) => !!marks[f] && marks[f] !== MANUAL_MARK && !clean(item[f]))
  );
}

/**
 * Largo de `jsonb::text` tal como lo escribe Postgres (`{"en": {"name": "x"}}`,
 * con un espacio tras `:` y `,`): lo que mide el check `is_translations`.
 * Cuenta unidades UTF-16 y Postgres cuenta caracteres, así que con emojis
 * sobreestima (del lado seguro).
 */
export function jsonbTextLength(value: MenuTranslations): number {
  const locales = Object.entries(value).map(([locale, fields]) => {
    const inner = Object.entries(fields ?? {})
      .filter(([, text]) => typeof text === "string")
      .map(([field, text]) => `${JSON.stringify(field)}: ${JSON.stringify(text)}`);
    return `${JSON.stringify(locale)}: {${inner.join(", ")}}`;
  });
  return `{${locales.join(", ")}}`.length;
}

/** El texto traducido listo para guardar, o "" si no hay o no cabe en la base. */
function fittingText(result: string | null | undefined): string {
  const text = clean(result);
  return text.length <= MAX_TRANSLATION_CHARS ? text : "";
}

/**
 * Si la columna no cabe en la base, quita (de mayor a menor) las traducciones
 * que escribió esta pasada: quedan como «no se pudo» (la huella sin texto).
 * Lo manual y lo anterior a 2.4 no se tocan.
 */
function fitColumn(state: TranslationState, jobs: readonly MenuJob[]): TranslationState {
  const own = jobs
    .map((job) => ({
      job,
      length: state.translations[job.locale]?.[job.field]?.length ?? 0,
    }))
    .filter((entry) => entry.length > 0)
    .sort((a, b) => b.length - a.length);
  for (const { job } of own) {
    if (jsonbTextLength(state.translations) <= MAX_TRANSLATIONS_JSON_CHARS) break;
    state.translations = compactTranslations({
      ...state.translations,
      [job.locale]: withoutField(state.translations[job.locale], job.field),
    });
  }
  return state;
}

/**
 * Mezcla los resultados sobre las traducciones del plato. Cada trabajo deja
 * la huella de su español; un resultado `null` (quedó para revisar) o que no
 * cabe en la base borra la traducción automática vieja de ese campo, que ya
 * no corresponde. Al final quita las automáticas sin español y los idiomas
 * vacíos, y deja la columna dentro del tope de la base.
 */
export function applyMenuTranslations(
  item: MenuSource,
  jobs: readonly MenuJob[],
  results: readonly (string | null)[]
): TranslationState {
  const state: TranslationState = {
    translations: copy(item.translations),
    translations_auto: copy(item.translations_auto),
  };
  jobs.forEach((job, i) => {
    const text = fittingText(results[i]);
    state.translations[job.locale] = text
      ? { ...state.translations[job.locale], [job.field]: text }
      : withoutField(state.translations[job.locale], job.field);
    state.translations_auto[job.locale] = {
      ...state.translations_auto[job.locale],
      [job.field]: sourceFingerprint(job.text),
    };
  });
  const pruned = pruneOrphans(item, state);
  return fitColumn(
    {
      translations: compactTranslations(pruned.translations),
      translations_auto: compactTranslations(pruned.translations_auto),
    },
    jobs
  );
}

/** Campos que el modelo no pudo traducir (quedaron en español), por idioma. */
export function failedTranslations(
  item: MenuSource,
  locales: readonly string[]
): { locale: string; field: AutoField }[] {
  return locales.flatMap((locale) =>
    locale === DEFAULT_LOCALE
      ? []
      : AUTO_FIELDS.filter((f) => fieldState(item, locale, f) === "failed").map(
          (field) => ({ locale, field })
        )
  );
}

/** Trabajos agrupados por plato, conservando el orden. */
export function groupByItem(jobs: readonly MenuJob[]): Map<string, MenuJob[]> {
  const groups = new Map<string, MenuJob[]>();
  for (const job of jobs) {
    const list = groups.get(job.itemId) ?? [];
    list.push(job);
    groups.set(job.itemId, list);
  }
  return groups;
}
