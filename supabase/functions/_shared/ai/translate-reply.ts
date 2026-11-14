/**
 * Lo que vuelve de la IA en la traducción de la carta (B7.2; la llamada está
 * en `translate.ts`): cada respuesta vuelve a su trabajo por el id corto, y
 * cada traducción pasa la revisión automática de los textos de la web
 * (B3.2) antes de guardarse; la que pierde una {variable}, degenera o dice
 * una palabra de los errores graves (F-48) queda en español («no se pudo»).
 * Aquí no hay `node:` ni Supabase: va al espejo de Deno.
 */
import { fold, reviewTranslation } from "../translate/review-pure.ts";
import {
  TRANSLATE_TARGETS,
  type TranslateJob,
  type TranslateTarget,
} from "./translate.ts";

/** Lo que se manda a `translation_apply` por cada trabajo. */
export interface ApplyItem {
  job_id: string;
  source_lang: string;
  /** El español, solo si el original venía en otro idioma (B7.3). */
  spanish?: string;
  translations: Partial<Record<TranslateTarget, string>>;
}

type ReplyItem = Record<string, unknown>;

const clean = (value: unknown) => (typeof value === "string" ? value.trim() : "");

/** Para comparar el eco del español: sin tildes, en minúsculas y con un espacio entre palabras. */
const echo = (text: string) => fold(text).replace(/\s+/g, " ").trim();

/**
 * ¿La respuesta es de este trabajo? Si la IA dice que el texto está en
 * español, lo tiene que repetir igual (`spanish`): si no coincide, cruzó dos
 * respuestas (revisión adversaria de B7: la descripción de un plato, con sus
 * alérgenos, bajo otro). Escrito en otro idioma no hay eco que comparar.
 */
function sameJob(job: TranslateJob, reply: ReplyItem): boolean {
  const lang = clean(reply.source_lang).toLowerCase();
  if (lang !== "es" && /^[a-z]{2,3}$/.test(lang)) return true;
  return echo(clean(reply.spanish)) === echo(job.text);
}

/** ¿La traducción pasa la revisión automática (B3.2)? Sin copia: un nombre propio puede quedar igual. */
function passesReview(
  job: TranslateJob,
  locale: TranslateTarget,
  text: string,
  english: string
): boolean {
  return (
    reviewTranslation({
      key: job.id,
      locale,
      source: job.text,
      english,
      translated: text,
      glossary: [],
      keep: new Set([job.id]),
    }).length === 0
  );
}

/** Lo que vale de un elemento de la respuesta para un trabajo. */
function applyItem(job: TranslateJob, reply: ReplyItem): ApplyItem {
  const lang = clean(reply.source_lang).toLowerCase();
  const sourceLang = /^[a-z]{2,3}$/.test(lang) ? lang : "es";
  const english = clean(reply.en);
  const translations: Partial<Record<TranslateTarget, string>> = {};
  for (const locale of TRANSLATE_TARGETS) {
    const text = clean(reply[locale]);
    if (text && passesReview(job, locale, text, english)) translations[locale] = text;
  }
  const spanish = clean(reply.spanish);
  // El español escrito por la IA también pasa la revisión (con el original
  // como fuente): si no, el texto queda en su idioma y se traduce igual.
  const usableSpanish =
    sourceLang !== "es" &&
    spanish !== "" &&
    reviewTranslation({
      key: job.id,
      locale: "es",
      source: job.text,
      english,
      translated: spanish,
      glossary: [],
      keep: new Set([job.id]),
    }).length === 0;
  return {
    job_id: job.id,
    source_lang: sourceLang,
    ...(usableSpanish ? { spanish } : {}),
    translations,
  };
}

/**
 * Lo que devolvió la IA (ya validado contra el esquema por `runStep`), por
 * trabajo: lo que se aplica y los ids que no vinieron o vinieron cruzados
 * (vuelven a la cola).
 */
export function parseTranslations(
  input: unknown,
  batch: readonly TranslateJob[]
): { items: ApplyItem[]; missing: string[] } {
  const replies = (input as { items?: unknown } | null)?.items;
  const byId = new Map<string, ReplyItem>();
  for (const item of Array.isArray(replies) ? replies : []) {
    if (item && typeof item === "object" && typeof (item as ReplyItem).id === "string")
      byId.set(clean((item as ReplyItem).id), item as ReplyItem);
  }
  const items: ApplyItem[] = [];
  const missing: string[] = [];
  batch.forEach((job, i) => {
    const reply = byId.get(String(i + 1));
    if (reply && sameJob(job, reply)) items.push(applyItem(job, reply));
    else missing.push(job.id);
  });
  return { items, missing };
}
