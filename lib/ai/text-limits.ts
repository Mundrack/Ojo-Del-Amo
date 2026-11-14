/**
 * Los largos de texto de la base para lo que escribe la IA y cómo se
 * recorta lo que los pasa (H22; aparte de `schemas.ts` por su tamaño desde
 * D85, que los reexporta). Los largos se anuncian al modelo en la
 * descripción de cada campo y lo que los pase se recorta al guardar
 * (`fitText`), así un texto largo no hace fallar el guardado de la semana.
 * Sin `node:` ni Supabase (va al espejo de Deno).
 */

/**
 * Los largos de la base (migración de H21): `marketing_proposals` por
 * propuesta (`script_outline` y `why` con sus líneas juntas; el motivo de
 * una rechazada por la rúbrica, B8.2) y `weekly_briefs.summary_3_lines` (las
 * tres líneas juntas). D85 (migración 20261030020000): el pilar, el CTA, la
 * razón de negocio, la métrica de éxito, el texto listo para pegar (el tope
 * del caption del guion) y la nota de calidad de la semana.
 */
export const DB_TEXT_LENGTHS = {
  title: 200,
  format: 60,
  hook: 300,
  script_outline: 2000,
  best_time: 60,
  why: 1200,
  rejected_reason: 500,
  summary: 1200,
  pillar: 120,
  cta: 300,
  business_reason: 600,
  success_metric: 300,
  post_text: 2200,
  data_quality_note: 600,
} as const;

const ELLIPSIS = "…";
/** El corte va en una palabra si así no se pierde más de esta parte de lo que entra. */
const MIN_WORD_CUT_SHARE = 0.5;

/**
 * `text` con `max` caracteres como mucho, contados como `char_length` en la
 * base (por punto de código, no por unidad UTF-16): si se pasa, se corta en
 * el último espacio que entra (o en el límite, si así se perdería más de la
 * mitad) y termina en «…».
 */
export function fitText(text: string, max: number): string {
  const chars = [...text];
  if (chars.length <= max) return text;
  const head = chars.slice(0, max - 1).join("");
  const space = Math.max(head.lastIndexOf(" "), head.lastIndexOf("\n"));
  const cut = space > head.length * MIN_WORD_CUT_SHARE ? head.slice(0, space) : head;
  return `${cut.trimEnd()}${ELLIPSIS}`;
}
