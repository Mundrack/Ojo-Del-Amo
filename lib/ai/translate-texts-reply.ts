/**
 * Lo que vuelve de la IA en la traducción de los textos de la interfaz
 * (B7.6; la llamada está en `translate-texts.ts`): cada respuesta vuelve a su
 * mensaje por el id corto, sus fichas a los marcadores, y cada traducción
 * pasa la revisión automática de B3.2; la que pierde una {variable},
 * degenera, copia el inglés o dice una palabra de la lista negra (F-48)
 * vuelve con su motivo y el script deja el texto como estaba.
 * Sin `node:` ni Supabase: va al espejo de Deno.
 */
import { restore } from "../translate/protect.ts";
import { reviewTranslation } from "../translate/review-pure.ts";
import {
  TEXT_TARGETS,
  type PreparedText,
  type TextItem,
  type TextTarget,
} from "./translate-texts.ts";

/**
 * Por qué un mensaje no volvió traducido a un idioma: un plural ICU (no se
 * manda), una ficha perdida, basura, la revisión (copia del inglés o una
 * palabra de la lista negra), vacío, ausente en la respuesta, cruzado con
 * otro mensaje (la clave que devolvió la IA no es la suya) o sin llamar (un
 * tope o el tiempo).
 */
export type TextFailure =
  "icu" | "markers" | "garbled" | "review" | "empty" | "missing" | "mismatch" | "not_run";

export interface TextResult {
  key: string;
  translations: Partial<Record<TextTarget, string>>;
  failed: Partial<Record<TextTarget, TextFailure>>;
}

/** Un mensaje sin traducción en ningún idioma, con el mismo motivo en todos. */
export function untranslated(key: string, why: TextFailure): TextResult {
  return {
    key,
    translations: {},
    failed: Object.fromEntries(TEXT_TARGETS.map((l) => [l, why])),
  };
}

/**
 * La revisión de B3.2 sobre una traducción ya con sus marcadores (también la
 * del motor local de `i18n:completar`): null si sirve, o el motivo. Sin copia
 * estricta: «Notes» o «Version {version}» se escriben igual en francés. Los
 * términos del glosario van en el prompt y no frenan (B7.5).
 */
export function reviewText(
  source: TextItem,
  locale: TextTarget,
  translated: string
): TextFailure | null {
  const findings = reviewTranslation({
    key: source.key,
    locale,
    source: source.es,
    english: source.en,
    translated,
    glossary: [],
    strictCopy: false,
  });
  if (findings.length === 0) return null;
  const issue = findings[0].issue;
  return issue === "markers" || issue === "garbled" ? issue : "review";
}

/** Lo que vale de la traducción de un mensaje a un idioma: el texto ya con sus marcadores, o el motivo. */
function checkText(
  t: PreparedText,
  locale: TextTarget,
  raw: unknown
): { text: string } | { failure: TextFailure } {
  const text = typeof raw === "string" ? raw.trim() : "";
  if (!text) return { failure: "empty" };
  let restored: string;
  try {
    restored = restore(text, t.tokens);
  } catch {
    return { failure: "markers" };
  }
  const failure = reviewText(t.source, locale, restored);
  return failure ? { failure } : { text: restored };
}

/**
 * Lo que devolvió la IA (ya validado contra el esquema por `runStep`), por
 * mensaje y por idioma: el texto que pasa la revisión o por qué no.
 */
export function parseTextReplies(
  input: unknown,
  batch: readonly PreparedText[]
): TextResult[] {
  const replies = (input as { items?: unknown } | null)?.items;
  const byId = new Map<string, Record<string, unknown>>();
  for (const item of Array.isArray(replies) ? replies : []) {
    const id = (item as { id?: unknown } | null)?.id;
    if (typeof id === "string") byId.set(id.trim(), item as Record<string, unknown>);
  }
  return batch.map((t, i) => {
    const reply = byId.get(String(i + 1));
    if (!reply) return untranslated(t.source.key, "missing");
    // Revisión adversaria de B7: si la IA cruza dos respuestas, la clave lo delata.
    const key = typeof reply.clave === "string" ? reply.clave.trim() : "";
    if (key !== t.source.key) return untranslated(t.source.key, "mismatch");
    const result: TextResult = { key: t.source.key, translations: {}, failed: {} };
    for (const locale of TEXT_TARGETS) {
      const checked = checkText(t, locale, reply[locale]);
      if ("text" in checked) result.translations[locale] = checked.text;
      else result.failed[locale] = checked.failure;
    }
    return result;
  });
}
