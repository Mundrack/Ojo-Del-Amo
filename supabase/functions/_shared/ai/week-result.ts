/**
 * Lo que devuelve el lote semanal (H22; aparte de `brief.ts` por su tamaño
 * desde B8.2, que lo reexporta): el resumen, las propuestas que van al panel
 * y, desde B8.2, todo lo demás que escribió la IA (lo que no entró y las
 * originales reescritas), con el paso y la llamada de cada una, para el
 * historial. Sin `node:` ni Supabase (va al espejo de Deno).
 */
import type { DroppedProposal, Proposal, WeeklyBrief } from "./schemas.ts";
import type { StopRun } from "./step-types.ts";

/** El paso de la IA que escribió una propuesta (`marketing_proposals.origin`, B8.2). */
export type ProposalOrigin = "resumen" | "reescritura" | "variante";

/** De qué paso y de qué llamada salió una propuesta (B8.2): el historial lo guarda con ella. */
export interface ProposalTrace {
  origin?: ProposalOrigin;
  /** La fila de `ai_runs` de la llamada que la escribió. */
  runId?: string;
}

export interface ScoredProposal extends Proposal, ProposalTrace {
  rubric_score: number;
}

/** Una que no entró al panel, con lo que mandó la IA, su motivo y su paso; con su puntaje si lo tuvo. */
export interface DroppedEntry extends DroppedProposal, ProposalTrace {
  score?: number;
}

export interface WeekResult {
  /** «sin_datos» (F-03): no había publicaciones y no se usó la IA; no es un fallo. */
  status: "listo" | "fallido" | "sin_datos";
  summary: string[];
  patterns: WeeklyBrief["patterns"];
  proposals: ScoredProposal[];
  note: string;
  /**
   * D85 (F-343): el aviso de la IA sobre la calidad de los datos de la semana,
   * tal cual (vacío si no avisó nada); va a `weekly_briefs.data_quality_note`.
   * También empieza la nota de la semana (`note`), como hasta ahora.
   */
  data_quality_note: string;
  /** Las que no entraron: el formato, la evidencia (B1), el crítico o el cupo de 5. */
  dropped: DroppedEntry[];
  /**
   * Las originales que el crítico mandó a reescribir y se reescribieron
   * (B8.2): su reescritura está en `proposals` o en `dropped`; ellas van al
   * historial con los arreglos que pidió el crítico.
   */
  rewritten: DroppedEntry[];
  /** Por qué se detuvo, si se detuvo: un tope, el registro del gasto u otra causa. */
  stopKind?: StopRun["kind"];
}

/** Une los motivos de una nota, sin los vacíos. */
export const joinNotes = (...notes: string[]) => notes.filter(Boolean).join(" ");

/** El paso y la llamada de una respuesta, como los lleva cada propuesta. */
export const traceOf = (
  origin: ProposalOrigin,
  runId: string | undefined
): ProposalTrace => ({
  origin,
  ...(runId ? { runId } : {}),
});

/** Una que no entró, con lo que escribió la IA (B8.2: va al historial). */
export const droppedEntry = (
  p: Proposal,
  reason: string,
  trace: ProposalTrace
): DroppedEntry => ({
  title: p.title,
  reason,
  proposal: p,
  ...trace,
});

/** El motivo de una candidata que se quedó sin la revisión del crítico. */
export const notReviewed = (why: string) => `el crítico no llegó a revisarla: ${why}`;
