/**
 * Las propuestas como las guarda la base (H23b; aparte de `weekly.ts` por su
 * tamaño desde B8.2, que las reexporta): la que va al panel
 * (`ai_insert_proposal`) y, desde B8.2, la que va al historial como
 * «descartada» con su motivo (`ai_save_week`, `rejected`). Cada texto se
 * recorta a su largo (`fitText`), así un texto largo no hace fallar el
 * guardado de la semana entera ni de la variante. Sin `node:` ni Supabase (va
 * al espejo de Deno).
 */
import type { DishSales } from "./payload.ts";
import {
  DB_TEXT_LENGTHS as DB_LENGTH,
  fitText,
  PLATFORMS,
  type Platform,
} from "./schemas.ts";
import type { DroppedEntry, ProposalTrace, ScoredProposal } from "./week-result.ts";

/** La rúbrica va de 0 a 10; la base guarda 0 a 100. */
const SCORE_SCALE = 10;
/** Cuántas rechazadas guarda `ai_save_week` por corrida (B8.2, `c_rejected_max`). */
export const REJECTED_MAX = 20;

/** Nombre del plato (en minúsculas) → id, para enlazar la propuesta con la carta. */
function menuIdsByName(sales: DishSales[]): Map<string, string> {
  return new Map(
    sales
      .filter((s) => s.menu_item_id)
      .map((s) => [s.name.toLowerCase(), s.menu_item_id as string])
  );
}

/** El paso y la llamada de una propuesta, como los guarda la base (B8.2). */
function traceRow(t: ProposalTrace): Record<string, unknown> {
  return { origin: t.origin ?? "resumen", ...(t.runId ? { run_id: t.runId } : {}) };
}

/** Una propuesta calificada tal como la guarda la base (`ai_insert_proposal`). */
export function proposalRow(
  p: ScoredProposal,
  refs: Map<string, { id: string }>,
  sales: DishSales[]
): Record<string, unknown> {
  const menuIdByName = menuIdsByName(sales);
  return {
    title: fitText(p.title, DB_LENGTH.title),
    format: p.format,
    hook: fitText(p.hook, DB_LENGTH.hook),
    script_outline: fitText(p.script_outline.join("\n"), DB_LENGTH.script_outline),
    best_time: fitText(p.best_time, DB_LENGTH.best_time),
    effort: p.effort,
    menu_item_id: p.menu_item
      ? (menuIdByName.get(p.menu_item.toLowerCase()) ?? null)
      : null,
    why: fitText(p.why.join("\n"), DB_LENGTH.why),
    evidence: p.evidence.map((e) => ({
      ...e,
      post_id: refs.get(e.post_ref)?.id ?? null,
    })),
    rubric_score: p.rubric_score * SCORE_SCALE,
    // D85 (F-343): lo que escribió la IA y se pagó también se guarda.
    pillar: fitText(p.pillar, DB_LENGTH.pillar),
    cta: fitText(p.cta, DB_LENGTH.cta),
    business_reason: fitText(p.business_reason, DB_LENGTH.business_reason),
    success_metric: fitText(p.success_metric, DB_LENGTH.success_metric),
    platforms: [...new Set(p.platforms)],
    post_text: fitText(p.post_text, DB_LENGTH.post_text),
    ...traceRow(p),
  };
}

/** Un texto que se pudo leer, recortado al largo de la base; si no, nada. */
const textOf = (v: unknown, max: number): string | null =>
  typeof v === "string" && v.trim() ? fitText(v.trim(), max) : null;
/** Una lista de líneas (o un texto) como un solo texto recortado. */
const linesOf = (v: unknown, max: number): string | null =>
  Array.isArray(v)
    ? textOf(v.filter((x): x is string => typeof x === "string").join("\n"), max)
    : textOf(v, max);
/** Las redes de la lista que trae lo que mandó la IA, sin repetidos (D85). */
const platformsOf = (v: unknown): Platform[] =>
  Array.isArray(v)
    ? [
        ...new Set(
          v.filter((x): x is Platform => (PLATFORMS as readonly unknown[]).includes(x))
        ),
      ]
    : [];
const isEvidence = (
  e: unknown
): e is { post_ref: string; metric: string; value: number } =>
  !!e &&
  typeof (e as { post_ref?: unknown }).post_ref === "string" &&
  typeof (e as { metric?: unknown }).metric === "string" &&
  typeof (e as { value?: unknown }).value === "number";

/**
 * Una que no entró, como la guarda el historial (B8.2, `ai_save_week`): lo
 * que mandó la IA tal como se pudo leer (aunque no cumpla el formato), cada
 * texto recortado a su largo y con su motivo; sin título legible, el que le
 * puso el lote («(sin título)»).
 */
export function rejectedRow(
  d: DroppedEntry,
  refs: Map<string, { id: string }>,
  sales: DishSales[]
): Record<string, unknown> {
  const raw = (d.proposal && typeof d.proposal === "object" ? d.proposal : {}) as Record<
    string,
    unknown
  >;
  const dish =
    typeof raw.menu_item === "string" ? raw.menu_item.trim().toLowerCase() : "";
  return {
    title: textOf(raw.title, DB_LENGTH.title) ?? fitText(d.title, DB_LENGTH.title),
    format: textOf(raw.format, DB_LENGTH.format),
    hook: textOf(raw.hook, DB_LENGTH.hook),
    script_outline: linesOf(raw.script_outline, DB_LENGTH.script_outline),
    best_time: textOf(raw.best_time, DB_LENGTH.best_time),
    effort: raw.effort,
    menu_item_id: dish ? (menuIdsByName(sales).get(dish) ?? null) : null,
    why: linesOf(raw.why, DB_LENGTH.why),
    evidence: Array.isArray(raw.evidence)
      ? raw.evidence.filter(isEvidence).map((e) => ({
          post_ref: e.post_ref,
          metric: e.metric,
          value: e.value,
          post_id: refs.get(e.post_ref)?.id ?? null,
        }))
      : [],
    ...(d.score === undefined ? {} : { rubric_score: d.score * SCORE_SCALE }),
    pillar: textOf(raw.pillar, DB_LENGTH.pillar),
    cta: textOf(raw.cta, DB_LENGTH.cta),
    business_reason: textOf(raw.business_reason, DB_LENGTH.business_reason),
    success_metric: textOf(raw.success_metric, DB_LENGTH.success_metric),
    platforms: platformsOf(raw.platforms),
    post_text: textOf(raw.post_text, DB_LENGTH.post_text),
    ...traceRow(d),
    rejected_reason: fitText(d.reason, DB_LENGTH.rejected_reason),
  };
}
