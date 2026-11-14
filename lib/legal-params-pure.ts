/**
 * Parámetros legales con vigencia (G07, docs/21 y docs/25 §6.6): tipos y
 * formato para la consola de la plataforma y las pantallas de RRHH. La base
 * resuelve qué versión rige (legal_param); aquí solo se muestra.
 */
import { parseMoneyEc } from "@/lib/legal-watch-pure";
import type { RpcResult } from "@/lib/types";
import { DAY_MS } from "@/lib/time-pure";

export type LegalValueKind = "number" | "percent" | "money" | "table" | "dates" | "json";

export interface LegalVersion {
  id: string;
  scope: string;
  value: unknown;
  applies_from: string;
  applies_to: string | null;
  status: "draft" | "approved" | "rejected" | "superseded";
  provisional: boolean;
  legal_basis: string;
  source_url: string | null;
  current: boolean;
}

export interface LegalParameter {
  key: string;
  label: string;
  value_kind: LegalValueKind;
  unit: string | null;
  affects: string[];
  versions: LegalVersion[];
}

/** Ámbitos que entiende legal_param (de lo particular a lo general). */
export const LEGAL_SCOPES = [
  "EC",
  "EC-sierra",
  "EC-amazonia",
  "EC-costa",
  "EC-insular",
] as const;

/** «12.336» sin coma: en una norma de Ecuador es doce mil trescientos treinta y seis. */
const THOUSANDS_ONLY = /^\d{1,3}(\.\d{3})+$/;

/**
 * Lo que se escribe en el campo «valor» se convierte a JSON según el tipo.
 * Un monto se lee como lo escribe una norma de Ecuador (punto de miles y
 * coma decimal: «12.336» es 12336; «1.035,47» es 1035,47). En un número o un
 * porcentaje, «1.803» es ambiguo (¿mil ochocientos tres o uno coma
 * ochocientos tres?): no se adivina, se pide escribirlo sin punto de miles.
 */
export function parseLegalValue(kind: LegalValueKind, raw: string): unknown {
  const text = raw.trim();
  if (kind === "money") return text ? parseMoneyEc(text) : null;
  if (kind === "number" || kind === "percent") {
    if (THOUSANDS_ONLY.test(text)) return null;
    const n = Number(text.replace(",", "."));
    return text && Number.isFinite(n) ? n : null;
  }
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}

/** ¿Lo tecleado es un número ambiguo («1.803» en un número o un porcentaje)? */
export function isAmbiguousNumber(kind: LegalValueKind, raw: string): boolean {
  return (kind === "number" || kind === "percent") && THOUSANDS_ONLY.test(raw.trim());
}

/** Una decisión de la consola que espera la reautenticación fuerte (2.5). */
export interface PendingDecision {
  id: string;
  approve: boolean;
  confirmBig: boolean;
}

/**
 * Cómo sigue la decisión después de la respuesta de la base (REAUTH-03): si
 * pidió confirmar un cambio de más del 20 %, el próximo envío del mismo
 * cuadro va confirmado (antes repetía `confirm_big_change: false` sin fin);
 * con cualquier otra respuesta, sigue igual.
 */
export function afterDecision(
  d: PendingDecision,
  result: RpcResult | null
): PendingDecision {
  const asks = result?.ok === false && result.error === "needs_confirmation";
  return asks && d.approve ? { ...d, confirmBig: true } : d;
}

/**
 * Lo que va a `platform_param_decide`: rechazar lleva como nota el motivo
 * escrito en el cuadro (la base pide al menos 3 caracteres); aprobar, la nota
 * de la fila si la hay (sin ella, la bitácora guarda la base legal).
 */
export function decisionPayload(d: PendingDecision, rowNote: string, reason: string) {
  return {
    id: d.id,
    approve: d.approve,
    confirm_big_change: d.confirmBig,
    note: d.approve ? rowNote : reason,
  };
}

// ---- G08: la bandeja del vigilante normativo -----------------------------

/** Una detección del vigilante (lo que devuelve platform_watch_overview). */
export interface LegalDetection {
  id: string;
  kind:
    | "new_norm"
    | "value_mismatch"
    | "expected_missing"
    | "source_broken"
    | "formula_change";
  severity: "critical" | "high" | "medium" | "info";
  topic: string;
  title: string;
  norm_number: string | null;
  published_on: string | null;
  target_year: number | null;
  sources: string[];
  suspected_keys: string[];
  scope: string;
  current_value: unknown;
  suggested_value: unknown;
  /** La clave a la que se refiere el valor sugerido. */
  suggested_key: string | null;
  suggested_applies_from: string | null;
  rule_id: string | null;
  evidence_url: string | null;
  evidence_excerpt: string | null;
  evidence_page: number | null;
  evidence_sha256: string | null;
  has_copy: boolean;
  validation: { check: string; expected: number; published: number; ok: boolean } | null;
  status: "new" | "triaged" | "dismissed" | "converted";
  decision_note: string | null;
  version_id: string | null;
  issue_url: string | null;
  alerted_at: string | null;
  first_seen_at: string;
  last_seen_at: string;
  seen_count: number;
  /** Los borradores (y lo que pasó con ellos) que salieron de esta detección. */
  versions: { id: string; key: string; scope: string; status: LegalVersion["status"] }[];
  /** El valor sugerido es provisional (la canasta CFB frente a la CFBC). */
  provisional: boolean;
}

/** Las claves que la detección señala y todavía no tienen un borrador vivo. */
export function keysWithoutDraft(d: LegalDetection): string[] {
  const live = new Set(
    (d.versions ?? [])
      .filter((v) => v.status === "draft" || v.status === "approved")
      .map((v) => v.key)
  );
  return d.suspected_keys.filter((k) => !live.has(k));
}

/** Los conteos de la bandeja (los da la base, no la lista recortada). */
export interface LegalWatchCounts {
  new: number;
  triaged: number;
  critical_open: number;
  closed: number;
  /** Cuántas cerradas trae la lista (las más recientes). */
  closed_limit: number;
}

/** La salud de una fuente oficial. */
export interface LegalSourceHealth {
  id: string;
  label: string;
  url: string;
  kind: string;
  cadence: "daily" | "weekly" | "monthly";
  enabled: boolean;
  failing_since: string | null;
  shape_since: string | null;
  last_run_at: string | null;
  last_ok_at: string | null;
  consecutive_failures: number;
  last_item_count: number | null;
  last_error: string | null;
  shape_alert: boolean;
}

/** Lo que la detección llena del borrador (el valor NO: lo teclea el desarrollador). */
export interface DraftPrefill {
  detection_id: string;
  keys: string[];
  /** La clave a la que se refiere el valor sugerido (la que se preselecciona). */
  suggested_key: string | null;
  scope: string;
  applies_from: string;
  legal_basis: string;
  source_url: string;
  evidence_excerpt: string;
  evidence_hash: string;
  provisional: boolean;
  suggested: string | null;
}

/**
 * El borrador que sale de una detección (sin el valor, a propósito). La base
 * legal es la norma (con su fecha); sin norma (un hueco o un evento
 * esperado), queda vacía para que la escriba el desarrollador. Solo se
 * ofrecen las claves que todavía no tienen su borrador.
 */
export function draftPrefill(d: LegalDetection): DraftPrefill {
  const basis = d.norm_number
    ? `${d.norm_number}${d.published_on ? ` (${d.published_on})` : ""}`
    : "";
  const missing = keysWithoutDraft(d);
  return {
    detection_id: d.id,
    keys: missing.length ? missing : d.suspected_keys,
    suggested_key: d.suggested_key,
    scope: d.scope,
    applies_from: d.suggested_applies_from ?? "",
    legal_basis: basis,
    source_url: d.evidence_url ?? "",
    evidence_excerpt: d.evidence_excerpt ?? "",
    evidence_hash: d.evidence_sha256 ?? "",
    provisional: d.provisional === true || d.validation?.ok === false,
    suggested:
      d.suggested_value === null || d.suggested_value === undefined
        ? null
        : String(d.suggested_value),
  };
}

/** Días sin revisión correcta después de los que una fuente está atrasada. */
const LATE_DAYS: Record<LegalSourceHealth["cadence"], number> = {
  daily: 4,
  weekly: 15,
  monthly: 62,
};
const INDEX_KINDS = new Set(["rss", "html_index", "html_counter", "wp_media_json"]);

/**
 * El estado de una fuente para la pantalla: apagada, nunca revisada, que
 * cambió de forma (un índice sin elementos, aunque su alerta se descartara),
 * que falla, atrasada (sin una revisión correcta en dos ciclos de su
 * cadencia) o bien.
 */
export function sourceState(
  s: LegalSourceHealth,
  nowMs: number
): "off" | "never" | "shape" | "failing" | "late" | "ok" {
  if (!s.enabled) return "off";
  if (!s.last_run_at) return "never";
  if (s.shape_alert || (INDEX_KINDS.has(s.kind) && s.last_item_count === 0))
    return "shape";
  if (s.consecutive_failures > 0) return "failing";
  const okAt = s.last_ok_at ? Date.parse(s.last_ok_at) : NaN;
  if (!Number.isFinite(okAt) || nowMs - okAt > LATE_DAYS[s.cadence] * DAY_MS)
    return "late";
  return "ok";
}

/** Días hábiles (lunes a viernes) entre dos fechas AAAA-MM-DD. */
export function businessDaysBetween(fromKey: string, toKey: string): number {
  let n = 0;
  const d = new Date(`${fromKey}T12:00:00Z`);
  const end = new Date(`${toKey}T12:00:00Z`);
  while (d < end) {
    d.setUTCDate(d.getUTCDate() + 1);
    const wd = d.getUTCDay();
    if (wd !== 0 && wd !== 6) n++;
  }
  return n;
}
