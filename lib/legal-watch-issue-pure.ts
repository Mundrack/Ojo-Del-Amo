/**
 * El aviso al desarrollador (G08, R32): un issue de GitHub con QUÉ, POR QUÉ,
 * CUÁNDO, A QUIÉN, EVIDENCIA y ACCIÓN, y el resumen semanal de lo menos
 * urgente. GitHub lo manda por correo a quien vigila el repositorio: el
 * sistema no guarda ningún correo. Sin datos personales: solo agregados, y
 * el extracto de la norma (que puede traer nombres) se queda en la consola.
 * Lo que llega de afuera (el título de un enlace del SRI) se escapa: no
 * puede meter Markdown, menciones ni la marca de otro aviso.
 */
import { severityRank, type Severity } from "./legal-watch-pure.ts";

/** Los tipos de detección (legal_change_detections.kind). */
export type DetectionKind =
  "new_norm" | "value_mismatch" | "expected_missing" | "source_broken" | "formula_change";

/** Una detección como la manda la base para avisar (legal_watch_pending_alerts). */
export interface AlertDetection {
  id?: string;
  dedupe_key: string;
  kind: DetectionKind;
  severity: Severity;
  topic: string;
  title: string;
  norm_number: string | null;
  published_on: string | null;
  sources: string[];
  /** Las claves de G07 con su nombre y unidad. */
  keys: { key: string; label: string; unit: string }[];
  scope: string;
  current_value: unknown;
  suggested_value: unknown;
  suggested_applies_from: string | null;
  rule_id: string | null;
  evidence_url: string | null;
  evidence_excerpt: string | null;
  evidence_page: number | null;
  evidence_sha256: string | null;
  has_copy: boolean;
  validation: { check: string; expected: number; published: number; ok: boolean } | null;
  impact: {
    affects: string[];
    rrhh_tenants: number;
    active_employees: number;
    open_payroll_runs: number;
  } | null;
}

const SEVERITY_TITLE: Record<Severity, string> = {
  critical: "CRÍTICO",
  high: "ALTO",
  medium: "MEDIO",
  info: "INFO",
};
const SEVERITY_LABEL: Record<Severity, string> = {
  critical: "critico",
  high: "alto",
  medium: "medio",
  info: "info",
};
const KIND_LABEL: Record<DetectionKind, string> = {
  new_norm: "norma-nueva",
  value_mismatch: "dato-inesperado",
  expected_missing: "evento-faltante",
  source_broken: "fuente-caida",
  formula_change: "cambio-de-formula",
};

/** La marca escondida que evita abrir dos issues de la misma detección. */
function issueMarker(dedupeKey: string): string {
  return `<!-- vigilante:${dedupeKey.replace(/-->/g, "")} -->`;
}

/**
 * Texto de afuera, seguro dentro de un issue: sin HTML ni comentarios, sin
 * Markdown que arme enlaces o imágenes y sin menciones (@usuario).
 */
export function escapeIssueText(raw: string): string {
  return raw
    .replace(/[\\`*_[\]|~#]/g, (c) => `\\${c}`)
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/@/g, "@​")
    .replace(/\s+/g, " ")
    .trim();
}

/** Una huella corta y estable de una lista (FNV-1a de 32 bits, en hexadecimal). */
function shortHash(items: readonly string[]): string {
  let h = 0x811c9dc5;
  for (const ch of [...items].sort().join("\n")) {
    h ^= ch.charCodeAt(0);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h.toString(16).padStart(8, "0");
}

/** Un valor para leer: los números con dos decimales, lo demás en JSON corto. */
function show(v: unknown): string {
  if (v === null || v === undefined) return "—";
  if (typeof v === "number")
    return v.toLocaleString("es-EC", { maximumFractionDigits: 4 });
  return JSON.stringify(v).slice(0, 200);
}

/** Qué hay que hacer, según el tipo. */
function action(kind: DetectionKind): string {
  if (kind === "formula_change") {
    return "Hace falta código: versionar el cálculo por fecha (por ejemplo, overtime@AAAA-MM-DD); aprobar un parámetro no basta. Abre una tarea de desarrollo.";
  }
  if (kind === "source_broken") {
    return "Revisa la fuente (¿cambió de dirección o de forma?) y ajusta scripts/vigilante; mientras tanto, revísala a mano.";
  }
  return "Consola /admin/plataforma → Bandeja → «Pasar a borrador» → teclea el valor → simula → aprueba. Repite la aprobación en cada copia de la plantilla (docs/34).";
}

/** Lo que se le pide a GitHub: el issue y la marca que lo identifica. */
export interface RenderedIssue {
  title: string;
  body: string;
  labels: string[];
  /** La marca escondida (sale de la base, nunca del texto de afuera). */
  marker: string;
  /** La etiqueta de la severidad (para volver a avisar si sube). */
  severityLabel: string | null;
}

/** El issue de una detección: título, cuerpo, etiquetas y marca. */
export function renderIssue(
  d: AlertDetection,
  opts: { test?: boolean } = {}
): RenderedIssue {
  const what = escapeIssueText(
    d.keys.length ? d.keys.map((k) => k.label).join(", ") : d.title
  );
  // Lo que falta o una fuente caída: el asunto dice eso, no «rige desde».
  const missing = d.kind === "expected_missing" || d.kind === "source_broken";
  const when =
    d.suggested_applies_from && !missing ? ` (rige ${d.suggested_applies_from})` : "";
  const title = `${opts.test ? "[PRUEBA] " : ""}[${SEVERITY_TITLE[d.severity]}] ${
    missing ? escapeIssueText(d.title) : `${what}${when}`
  }`;
  const cuando = missing
    ? `CUÁNDO: ${d.kind === "expected_missing" ? `falta desde ${d.suggested_applies_from ?? "ya"}` : "desde la última revisión buena"}.`
    : `CUÁNDO: publicada ${d.published_on ?? "—"}; rige desde ${d.suggested_applies_from ?? "por confirmar"}.`;
  const suggested =
    d.suggested_value === null || d.suggested_value === undefined
      ? "sin valor sugerido"
      : `sugerido por la regla ${d.rule_id ?? "—"}: ${show(d.suggested_value)} (no vinculante: tecléalo tú)`;
  const check = d.validation
    ? `\nValidación ${d.validation.check}: esperado ${show(d.validation.expected)}, publicado ${show(d.validation.published)} (${d.validation.ok ? "cuadra" : "NO cuadra"}).`
    : "";
  const impact = d.impact
    ? `Afecta: ${d.impact.affects.join(", ") || "—"}. Negocios con RRHH: ${d.impact.rrhh_tenants}; personas activas: ${d.impact.active_employees}; nóminas abiertas desde esa fecha: ${d.impact.open_payroll_runs}.`
    : "Sin datos de impacto.";
  const marker = issueMarker(d.dedupe_key);
  const body = [
    `QUÉ: ${escapeIssueText(d.title)}. ${what} (${d.scope}): valor actual ${show(d.current_value)}; ${suggested}.${check}`,
    `POR QUÉ: ${d.norm_number ?? "sin número de norma"} · fuentes: ${d.sources.join(", ") || "—"}${d.evidence_page ? ` · página ${d.evidence_page}` : ""}. El extracto está en la consola (/admin/plataforma).`,
    cuando,
    `A QUIÉN: ${impact}`,
    `EVIDENCIA: ${d.evidence_url ?? "—"}${d.evidence_sha256 ? ` · SHA-256 ${d.evidence_sha256}` : ""}${d.has_copy ? " · copia privada en legal-evidence" : ""}.`,
    `ACCIÓN: ${action(d.kind)}`,
    marker,
  ].join("\n\n");
  const labels = ["vigilante", SEVERITY_LABEL[d.severity], KIND_LABEL[d.kind]];
  if (opts.test) labels.push("vigilante-prueba");
  return { title, body, labels, marker, severityLabel: SEVERITY_LABEL[d.severity] };
}

/**
 * El resumen semanal de lo medio e informativo, agrupado por tema. Su marca
 * sale de las detecciones que lista: otra corrida con otras detecciones
 * abre otro resumen (no reusa el del día sin decir nada).
 */
export function renderDigest(
  items: readonly AlertDetection[],
  weekOf: string
): RenderedIssue {
  const byTopic = new Map<string, AlertDetection[]>();
  for (const d of [...items].sort(
    (a, b) => severityRank(a.severity) - severityRank(b.severity)
  )) {
    byTopic.set(d.topic, [...(byTopic.get(d.topic) ?? []), d]);
  }
  const sections = [...byTopic.entries()].map(
    ([topic, list]) =>
      `### ${topic}\n${list
        .map(
          (d) =>
            `- [${SEVERITY_TITLE[d.severity]}] ${escapeIssueText(d.title)}${d.norm_number ? ` (${d.norm_number})` : ""}${d.suggested_applies_from ? `, rige ${d.suggested_applies_from}` : ""}`
        )
        .join("\n")}`
  );
  const marker = issueMarker(
    `digest:${weekOf}:${shortHash(items.map((d) => d.dedupe_key))}`
  );
  return {
    title: `[RESUMEN] Vigilante normativo · semana del ${weekOf}`,
    body: [
      `Lo medio e informativo de la semana (${items.length}). Lo crítico y lo alto ya llegó en su propio aviso.`,
      ...sections,
      marker,
    ].join("\n\n"),
    labels: ["vigilante", "resumen"],
    marker,
    severityLabel: null,
  };
}
