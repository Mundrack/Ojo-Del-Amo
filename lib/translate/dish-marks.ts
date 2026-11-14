import { DEFAULT_LOCALE } from "../../i18n/config.ts";
import { compactTranslations } from "../menu-i18n.ts";
import type { MenuTranslations } from "../types.ts";
import {
  AUTO_FIELDS,
  MANUAL_MARK,
  hasOrphanTranslations,
  planMenuTranslations,
  sourceFingerprint,
  type MenuSource,
} from "./menu-batch.ts";

/**
 * Lo que el editor del plato escribe de las traducciones al guardar (fila
 * 2.4). Módulo puro, para probarlo sin React:
 *
 *   · Si el dueño no tocó «Ver o corregir traducciones», no se mandan las
 *     traducciones: así el guardado no pisa lo que el traductor escribió
 *     mientras el editor estaba abierto.
 *   · Un campo que el dueño cambió queda marcado `manual` y no se vuelve a
 *     traducir; uno que vació vuelve al traductor.
 *   · Una traducción anterior a 2.4 (sin marca) cuyo español cambia en este
 *     guardado se adopta como automática de ese español viejo: así queda
 *     vieja y el traductor la rehace. Si el español no cambia, se respeta.
 */
export interface DishTranslationPatch {
  translations?: MenuTranslations;
  translations_auto?: MenuTranslations;
  /** La base también lo marca si cambia el español (disparador). */
  translation_pending?: true;
}

export interface DishTranslationDecision {
  patch: DishTranslationPatch;
  /** Hay algo que traducir (o el español cambió): el panel debe encolarlo. */
  needsTranslation: boolean;
}

function clean(value: string | null | undefined): string {
  return typeof value === "string" ? value.trim() : "";
}

function sameJson(a: MenuTranslations, b: MenuTranslations): boolean {
  return JSON.stringify(sortKeys(a)) === JSON.stringify(sortKeys(b));
}

function sortKeys(value: MenuTranslations): [string, [string, string][]][] {
  return Object.keys(value)
    .sort()
    .map((locale) => [
      locale,
      Object.entries(value[locale] ?? {})
        .filter((entry): entry is [string, string] => typeof entry[1] === "string")
        .sort(([a], [b]) => a.localeCompare(b)),
    ]);
}

/**
 * Decide qué traducciones guarda el editor y si el plato queda por traducir.
 * `original` es el plato como se abrió (null si es nuevo) y `next` lo que
 * hay en el formulario (español y campos de idioma).
 */
export function decideDishTranslation(
  original: MenuSource | null,
  next: MenuSource,
  locales: readonly string[]
): DishTranslationDecision {
  const before = compactTranslations(original?.translations ?? {});
  const after = compactTranslations(next.translations ?? {});
  const marks: MenuTranslations = {};
  for (const [locale, fields] of Object.entries(original?.translations_auto ?? {}))
    marks[locale] = { ...fields };
  // Un plato nuevo con español queda pendiente por el plan (campos que faltan).
  let spanishChanged = false;

  for (const field of AUTO_FIELDS) {
    const changed = !!original && clean(original[field]) !== clean(next[field]);
    if (changed) spanishChanged = true;
    for (const locale of locales) {
      if (locale === DEFAULT_LOCALE) continue;
      const oldText = clean(before[locale]?.[field]);
      const newText = clean(after[locale]?.[field]);
      const mark = marks[locale]?.[field];
      if (oldText !== newText) {
        // El dueño la escribió o la corrigió: es suya. Si la vació, vuelve al traductor.
        if (newText) marks[locale] = { ...marks[locale], [field]: MANUAL_MARK };
        else if (mark) {
          const rest = { ...marks[locale] };
          delete rest[field];
          marks[locale] = rest;
        }
      } else if (changed && oldText && !mark && original) {
        // Anterior a 2.4 y su español cambió: se rehace.
        marks[locale] = {
          ...marks[locale],
          [field]: sourceFingerprint(clean(original[field])),
        };
      }
    }
  }

  const touched = !sameJson(before, after);
  const nextMarks = compactTranslations(marks);
  const marksChanged = !sameJson(
    compactTranslations(original?.translations_auto ?? {}),
    nextMarks
  );
  const resulting: MenuSource = {
    ...next,
    translations: touched ? after : before,
    translations_auto: nextMarks,
  };
  const pending =
    planMenuTranslations([resulting], locales).length > 0 ||
    hasOrphanTranslations(resulting);
  const patch: DishTranslationPatch = {
    ...(touched ? { translations: after } : {}),
    ...(marksChanged ? { translations_auto: nextMarks } : {}),
    ...(pending ? { translation_pending: true as const } : {}),
  };
  return { patch, needsTranslation: pending || spanishChanged };
}
