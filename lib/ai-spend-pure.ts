/**
 * Configuración → IA, el gasto (B8.5, docs/16 §11): los seis montos de
 * `ai_budget_status` (Claude en la semana y en el mes, la traducción, las
 * imágenes, el video y el total del mes) y los últimos frenos de
 * `ai_recent_stops`, como los lee el panel. Una respuesta sin la forma
 * esperada (la web publicada antes que la migración, o alguien que no es el
 * dueño) no se muestra a medias: queda `null`. Módulo puro.
 */

/** Las líneas del gasto, en el orden en que se ven. */
export const SPEND_KEYS = [
  "claude_week",
  "claude_month",
  "translation",
  "images",
  "video",
  "total",
] as const;
export type SpendKey = (typeof SPEND_KEYS)[number];

/** Una línea: lo gastado y su tope (el total del mes no tiene: es la suma a la vista). */
export interface SpendLine {
  key: SpendKey;
  spent: number;
  cap: number | null;
}

/** Cuántos frenos muestra la pestaña (`ai_recent_stops` acepta de 1 a 50). */
export const STOPS_SHOWN = 10;

/** Un numeric de Postgres llega como número o como texto; null no es 0. */
const amount = (x: unknown) =>
  typeof x === "number" || (typeof x === "string" && x.trim() !== "")
    ? Number(x)
    : Number.NaN;

/** Las seis líneas de `ai_budget_status`, o `null` si la respuesta no las trae todas. */
export function parseSpend(value: unknown): SpendLine[] | null {
  const v = value as Record<string, unknown> | null;
  if (!v || typeof v !== "object" || v.ok !== true) return null;
  const lines: SpendLine[] = [
    { key: "claude_week", spent: amount(v.spent), cap: amount(v.cap) },
    { key: "claude_month", spent: amount(v.month_spent), cap: amount(v.month_cap) },
    {
      key: "translation",
      spent: amount(v.translation_spent),
      cap: amount(v.translation_cap),
    },
    { key: "images", spent: amount(v.image_spent), cap: amount(v.image_cap) },
    { key: "video", spent: amount(v.video_spent), cap: amount(v.video_cap) },
    { key: "total", spent: amount(v.total_month_spent), cap: null },
  ];
  return lines.every(
    (l) => Number.isFinite(l.spent) && (l.cap === null || Number.isFinite(l.cap))
  )
    ? lines
    : null;
}

const PERCENT = 100;

/**
 * Qué parte del tope va gastada, de 0 a 100, para la barra. Con el tope en 0
 * (apagado), llena si igual se gastó algo; sin tope (el total), nada.
 */
export function spendPercent(spent: number, cap: number | null): number | null {
  if (cap === null) return null;
  if (cap <= 0) return spent > 0 ? PERCENT : 0;
  return Math.min(PERCENT, Math.round((spent / cap) * PERCENT));
}

/** Un freno de la IA: cuándo, en qué paso, de quién y por qué. */
export interface AiStop {
  at: string;
  step: string;
  provider: "anthropic" | "google";
  status: string;
  note: string;
}

/** Los frenos de `ai_recent_stops`, o `null` si la respuesta no tiene la forma esperada. */
export function parseStops(value: unknown): AiStop[] | null {
  const v = value as { ok?: unknown; stops?: unknown } | null;
  if (!v || v.ok !== true || !Array.isArray(v.stops)) return null;
  return v.stops.flatMap((s) => {
    const x = s as Partial<AiStop> | null;
    return x &&
      typeof x.at === "string" &&
      typeof x.step === "string" &&
      (x.provider === "anthropic" || x.provider === "google") &&
      typeof x.status === "string" &&
      typeof x.note === "string"
      ? [{ at: x.at, step: x.step, provider: x.provider, status: x.status, note: x.note }]
      : [];
  });
}
