/**
 * Marketing → Contenido (H23a, docs/16 §4): tipos y reglas puras del panel
 * del lote semanal. El puntaje de la rúbrica se guarda de 0 a 100 (total de
 * 0 a 10 × 10): 70 o más es «recomendada», de 50 a 69 «opcional».
 */
export const RECOMMENDED_SCORE = 70;
export const OPTIONAL_SCORE = 50;
export const HISTORY_WEEKS = 8;

/** «enviada» (B8.2): salió a producir; es opcional, de aprobada se puede publicar directo. */
export type ProposalStatus =
  "propuesta" | "aprobada" | "enviada" | "descartada" | "publicada";
export type ProposalDecision = "aprobada" | "enviada" | "descartada" | "publicada";
/** El paso de la IA que escribió la propuesta (`marketing_proposals.origin`, B8.2). */
export type ProposalOrigin = "resumen" | "reescritura" | "variante";

export interface ContentEvidence {
  post_ref: string;
  post_id: string | null;
  metric: string;
  value: number;
}

export interface ContentProposal {
  id: string;
  title: string;
  format: string | null;
  hook: string | null;
  script_outline: string | null;
  best_time: string | null;
  effort: string | null;
  why: string | null;
  evidence: ContentEvidence[];
  rubric_score: number | null;
  status: ProposalStatus;
  decline_reason: string | null;
  dish: string | null;
  /** H23b: de qué propuesta salió esta variante pedida a mano. */
  variant_of: string | null;
  /** B8.2: el historial. De qué paso salió y qué plato tiene enlazado. */
  origin: ProposalOrigin;
  menu_item_id: string | null;
  /** El equipo la corrigió (la insignia «editada»). */
  edited: boolean;
  /** La versión a la vista (mínimo 1): una edición con otra no pisa la nueva. */
  version: number;
  /** Por qué la rechazó la rúbrica (va en «Rechazadas por la rúbrica»). */
  ai_rejected_reason: string | null;
  /** Cuándo la reemplazó rehacer la semana (va en «Reemplazadas al rehacer»). */
  superseded_at: string | null;
  /** B8.6: el dueño confirmó que la publicación lleva la etiqueta «Hecho con IA». */
  ai_label_confirmed: boolean;
  /** D85 (F-343): lo que escribió la IA y antes se perdía; null en las anteriores. */
  pillar: string | null;
  cta: string | null;
  business_reason: string | null;
  success_metric: string | null;
  /** D85: las redes donde publicarla (vacío en las anteriores) y el texto listo para pegar. */
  platforms: string[];
  post_text: string | null;
}

export interface ContentScript {
  proposal_id: string;
  scenes: {
    from_s: number;
    to_s: number;
    shot: string;
    on_screen: string;
    voice: string;
  }[];
  caption: string | null;
  hashtags: string[];
  duration_s: number | null;
  /** B8.4: tres prompts de imagen (con su escena) y uno de video; las reglas fijas se agregan al usarlos. */
  image_prompts: { scene_index: number; prompt: string }[];
  video_prompt: string | null;
  /** B8.2: el equipo lo corrigió y la versión a la vista (mínimo 1). */
  edited: boolean;
  version: number;
}

export interface ContentPurchase {
  id: string;
  name: string;
  unit: string;
  suggested_qty: number;
  reason: string | null;
  status: "sugerida" | "comprada" | "descartada";
  /** D110: cuándo se calculó (al preparar la semana); Compras calcula en vivo. */
  created_at: string;
}

/**
 * D110 (hallazgo 54): de cuándo es la lista de compras de la semana (la más
 * reciente de sus filas), o null si no hay. Contenido muestra la foto de ese
 * momento; Marketing → Compras, la cifra de hoy.
 */
export function purchasesComputedAt(
  purchases: Pick<ContentPurchase, "created_at">[]
): string | null {
  return purchases.reduce<string | null>(
    (max, p) => (max === null || p.created_at > max ? p.created_at : max),
    null
  );
}

export interface WeekSummary {
  week_start: string;
  status: string;
  approved: number;
  /** B8.2: las que salieron a producir. */
  sent: number;
  discarded: number;
  published: number;
  pending: number;
  cost: number;
}

/** Etiqueta según el puntaje de la rúbrica (sin puntaje, sin etiqueta). */
export function scoreLabel(score: number | null): "recommended" | "optional" | null {
  if (score == null) return null;
  if (score >= RECOMMENDED_SCORE) return "recommended";
  if (score >= OPTIONAL_SCORE) return "optional";
  return null;
}

/** Qué decisiones caben según el estado (igual que `ai_decide_proposal` v2, B8.2). */
export function allowedDecisions(status: ProposalStatus): ProposalDecision[] {
  if (status === "propuesta") return ["aprobada", "descartada"];
  if (status === "aprobada") return ["enviada", "publicada", "descartada"];
  if (status === "enviada") return ["publicada", "descartada"];
  return [];
}

/** Evidencias guardadas por el lote: se descartan las que no tienen la forma esperada. */
export function parseEvidence(value: unknown): ContentEvidence[] {
  if (!Array.isArray(value)) return [];
  return value.flatMap((e) => {
    const x = e as Partial<ContentEvidence>;
    return typeof x?.post_ref === "string" &&
      typeof x.metric === "string" &&
      typeof x.value === "number"
      ? [
          {
            post_ref: x.post_ref,
            post_id: typeof x.post_id === "string" ? x.post_id : null,
            metric: x.metric,
            value: x.value,
          },
        ]
      : [];
  });
}

const WEEK_RE = /^\d{4}-\d{2}-\d{2}$/;

/** Semana pedida en la URL si es un lunes válido; si no, null (la última). */
export function parseWeekParam(value: string | string[] | undefined): string | null {
  const v = Array.isArray(value) ? value[0] : value;
  if (!v || !WEEK_RE.test(v)) return null;
  const d = new Date(`${v}T12:00:00Z`);
  return !Number.isNaN(d.getTime()) &&
    d.toISOString().slice(0, 10) === v &&
    d.getUTCDay() === 1
    ? v
    : null;
}

/** Resumen por semana para el historial: decisiones y costo. */
export function summarizeWeeks(
  briefs: { id: string; week_start: string; status: string }[],
  proposals: { brief_id: string; status: ProposalStatus }[],
  runs: { week_start: string; cost_usd: number }[]
): WeekSummary[] {
  return briefs.map((b) => {
    const mine = proposals.filter((p) => p.brief_id === b.id);
    const count = (s: ProposalStatus) => mine.filter((p) => p.status === s).length;
    return {
      week_start: b.week_start,
      status: b.status,
      approved: count("aprobada"),
      sent: count("enviada"),
      discarded: count("descartada"),
      published: count("publicada"),
      pending: count("propuesta"),
      cost: runs
        .filter((r) => r.week_start === b.week_start)
        .reduce((s, r) => s + Number(r.cost_usd), 0),
    };
  });
}

/**
 * Lo gastado en la IA y los topes, como los mira la base al frenar: la
 * semana real de Quito y, desde la fila 1.8, el mes calendario de Quito.
 */
export interface AiBudget {
  spent: number;
  cap: number;
  monthSpent: number;
  monthCap: number;
}

/**
 * La respuesta de `ai_budget_status` (lo gastado en la semana real y en el
 * mes de Quito y los topes ya recortados, docs/16 §8): `null` si no es
 * `{ok: true}` con los cuatro números (por ejemplo, alguien del equipo que no
 * es el dueño, o una base sin la migración del tope mensual).
 */
export function parseBudgetStatus(value: unknown): AiBudget | null {
  const v = value as {
    ok?: unknown;
    spent?: unknown;
    cap?: unknown;
    month_spent?: unknown;
    month_cap?: unknown;
  } | null;
  if (!v || typeof v !== "object" || v.ok !== true) return null;
  // Un numeric de Postgres llega como número o como texto; null no es 0.
  const amount = (x: unknown) =>
    typeof x === "number" || (typeof x === "string" && x.trim() !== "")
      ? Number(x)
      : Number.NaN;
  const budget = {
    spent: amount(v.spent),
    cap: amount(v.cap),
    monthSpent: amount(v.month_spent),
    monthCap: amount(v.month_cap),
  };
  return Object.values(budget).every(Number.isFinite) ? budget : null;
}

const MINUTE_MS = 60_000;
/**
 * Lo más que una reserva de `ai_reserve` puede seguir viva: los mismos 10
 * minutos de `ai_spent_since` (`c_followup_hold`, migración
 * `20261015060000`), más que un worker de la Edge Function (150 s) y que una
 * llamada de `npm run ai:week` (240 s). Una reserva más vieja quedó huérfana.
 */
export const RESERVATION_ALIVE_MS = 10 * MINUTE_MS;

/**
 * Por qué se detuvo la IA en su última corrida de la semana y cuándo: el
 * motivo que anotó (`ai_runs.note`), o que la corrida se cortó sin anotar su
 * costo (una reserva huérfana, que sigue contando a su peor caso).
 */
export type RunNote =
  { kind: "note"; note: string; at: string } | { kind: "cut"; at: string };

/** Una corrida de la semana tal como la lee el panel. */
export interface RunForNote {
  note: string | null;
  status: string;
  created_at: string;
}

/**
 * La nota de la última corrida de la semana (fila 1.8): si la última se frenó
 * o no sirvió (un tope, el tiempo, la IA), su motivo; si salió bien o sigue
 * en curso (una reserva de menos de `RESERVATION_ALIVE_MS`), nada, aunque
 * una anterior se haya frenado: así el panel no muestra un freno que ya se
 * resolvió. Una reserva más vieja no la cierra nadie (la función murió a
 * mitad de una llamada): la semana dice que esa corrida se cortó, en vez de
 * quedar sin motivo para siempre.
 */
export function lastRunNote(runs: readonly RunForNote[], nowMs: number): RunNote | null {
  const last = runs.reduce<RunForNote | null>(
    (latest, run) =>
      !latest || Date.parse(run.created_at) > Date.parse(latest.created_at)
        ? run
        : latest,
    null
  );
  if (!last) return null;
  // F-03: un paso omitido (no hacía falta la IA) no es un freno; la semana
  // ya dice «sin publicaciones».
  if (last.status === "omitido") return null;
  if (last.status === "reserva")
    return nowMs - Date.parse(last.created_at) > RESERVATION_ALIVE_MS
      ? { kind: "cut", at: last.created_at }
      : null;
  const note = last.note?.trim();
  return note ? { kind: "note", note, at: last.created_at } : null;
}
