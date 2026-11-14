/**
 * La traducción en el servidor vista desde el panel (B7.8): lo que devuelve
 * `translation_queue_status`, ya leído (un número que no lo es cuenta 0), y
 * el tope del mes que escribe el dueño. Módulo puro, para probarlo sin React.
 */
export type TranslationEngine = "browser_free" | "ai";

export interface TranslationQueueStatus {
  engine: TranslationEngine;
  /** Textos en la cola o traduciéndose. */
  pending: number;
  /** Textos que fallaron tres veces. */
  failed: number;
  /** Textos traducidos este mes (hora de Quito). */
  doneMonth: number;
  /** El último motivo de un texto que no se pudo traducir (la clave que falta, el tope…). */
  lastError: string | null;
  monthSpent: number;
  monthCap: number;
}

/** Lo más que se puede fijar como tope del mes: el de la base (`ai_translation_cap_max`). */
export const TRANSLATION_CAP_MAX_USD = 0.5;
const CENTS = 100;

const amount = (value: unknown): number => {
  const n = Number(value);
  return Number.isFinite(n) && n >= 0 ? n : 0;
};

/** El estado de la cola, o null si la base no lo dio (error o sin permiso). */
export function parseQueueStatus(data: unknown): TranslationQueueStatus | null {
  if (!data || typeof data !== "object") return null;
  const d = data as Record<string, unknown>;
  if (d.ok !== true) return null;
  return {
    engine: d.engine === "ai" ? "ai" : "browser_free",
    pending: amount(d.pending),
    failed: amount(d.failed),
    doneMonth: amount(d.done_month),
    lastError: typeof d.last_error === "string" && d.last_error ? d.last_error : null,
    monthSpent: amount(d.month_spent),
    monthCap: amount(d.month_cap),
  };
}

/** El tope que escribió el dueño (punto o coma), con centavos; null si no va de 0 a 0,50. */
export function parseCapInput(text: string): number | null {
  const trimmed = text.trim().replace(",", ".");
  if (!/^\d+(\.\d+)?$/.test(trimmed)) return null;
  const n = Number(trimmed);
  if (!Number.isFinite(n) || n > TRANSLATION_CAP_MAX_USD) return null;
  return Math.round(n * CENTS) / CENTS;
}
