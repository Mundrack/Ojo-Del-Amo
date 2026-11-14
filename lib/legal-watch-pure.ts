/**
 * El vigilante normativo (G08, docs/21): lo puro que comparten el script de
 * GitHub Actions (`scripts/vigilante.mjs`) y las pruebas. Normaliza el texto
 * de una norma, su número (para no duplicar la misma norma vista en dos
 * fuentes), los montos en el formato de Ecuador y los extractos (sin datos
 * personales), y decide la cadencia. Sin red ni archivos: todo entra por
 * parámetro. Lo usa Node directo: solo importaciones relativas.
 */

/** Lo más largo que se guarda de un extracto alrededor de lo encontrado. */
const EXCERPT_MAX = 1500;
/** Minutos que deben pasar entre dos corridas (el cron puede repetirse). */
const MIN_MINUTES_BETWEEN_RUNS = 50;

/** Las severidades, de la más grave a la más leve. */
const SEVERITIES = ["critical", "high", "medium", "info"] as const;
export type Severity = (typeof SEVERITIES)[number];

/** El orden de una severidad: 0 es la más grave. */
export function severityRank(s: Severity): number {
  return SEVERITIES.indexOf(s);
}

/**
 * Texto comparable: mayúsculas, sin tildes (la Ñ queda N), con las palabras
 * cortadas por guion al final de una línea unidas y los espacios simples.
 */
export function normalizeText(text: string): string {
  return text
    .replace(/(\p{L})-[ \t]*\r?\n[ \t]*(\p{L})/gu, "$1$2")
    .normalize("NFD")
    .replace(/\p{M}/gu, "")
    .toUpperCase()
    .replace(/\s+/g, " ")
    .trim();
}

/** Rellena con ceros a la izquierda hasta tres cifras (155 → 155, 22 → 022). */
function pad3(n: string): string {
  return String(Number(n)).padStart(3, "0");
}

/** Cada forma de número de norma y cómo se escribe en su forma única. */
const NORM_PATTERNS: [RegExp, (m: RegExpExecArray) => string][] = [
  [/\b(MDT|MTDH)-(\d{4})-0*(\d{1,4})\b/g, (m) => `${m[1]}-${m[2]}-${pad3(m[3])}`],
  [/\bNAC-[A-Z]{4,10}\d{2}-\d{8}\b/g, (m) => m[0]],
  [/\bIESS-DG-\d{4}-\d{2,5}-[A-Z]\b/g, (m) => m[0]],
  [/\bC\.\s?D\.\s*(?:(?:NO|NRO|N)\.?\s*)?(\d{2,4})\b/g, (m) => `CD-${Number(m[1])}`],
  [
    /\bDECRETO EJECUTIVO\s+(?:(?:NO|NRO|N)\.?\s*)?(\d{1,4})\b/g,
    (m) => `DE-${Number(m[1])}`,
  ],
];

/** Los números de norma de un texto ya normalizado, con su posición, en orden. */
export function findNorms(text: string): { norm: string; index: number }[] {
  const out: { norm: string; index: number }[] = [];
  for (const [re, format] of NORM_PATTERNS) {
    for (const m of text.matchAll(re)) out.push({ norm: format(m), index: m.index ?? 0 });
  }
  return out.sort((a, b) => a.index - b.index);
}

/**
 * Un monto escrito como en Ecuador: «US$ 482,00» → 482; «1.035,47» →
 * 1035.47; «12.208» → 12208 (el punto separa miles). null si no es un monto.
 */
export function parseMoneyEc(raw: string): number | null {
  const s = raw.replace(/US\$|USD|\$/gi, "").replace(/\s/g, "");
  if (!/^\d[\d.,]*$/.test(s)) return null;
  let n: number;
  if (s.includes(",")) n = Number(s.replace(/\./g, "").replace(",", "."));
  else if (/^\d{1,3}(\.\d{3})+$/.test(s)) n = Number(s.replace(/\./g, ""));
  else n = Number(s);
  return Number.isFinite(n) ? n : null;
}

/**
 * Un extracto sin datos personales: sin correos ni cédulas o RUC de
 * personas (10 o 13 dígitos, también escritos con guion: 123456789-0,
 * 12-3456789-0, 1234567890-001), y de largo máximo `max`. Los nombres no se
 * pueden tapar así: por eso el extracto se queda en la consola privada y
 * no va al issue de GitHub.
 */
export function redactExcerpt(text: string, max: number = EXCERPT_MAX): string {
  const clean = text
    .replace(/[\w.+-]+@[\w-]+(\.[\w-]+)+/g, "[correo]")
    .replace(/\b\d{10}-\d{3}\b/g, "[número]")
    .replace(/\b\d{9}-\d\b/g, "[número]")
    .replace(/\b\d{2}-\d{7}-\d\b/g, "[número]")
    .replace(/\b\d{13}\b/g, "[número]")
    .replace(/\b\d{10}\b/g, "[número]")
    .replace(/\s+/g, " ")
    .trim();
  return clean.length > max ? `${clean.slice(0, max - 1)}…` : clean;
}

/** El trozo del texto alrededor de una posición (la mitad del máximo a cada lado). */
export function excerptAround(
  text: string,
  index: number,
  max: number = EXCERPT_MAX
): string {
  const half = Math.floor(max / 2);
  const from = Math.max(0, index - half);
  return redactExcerpt(text.slice(from, from + max), max);
}

/**
 * ¿Es la ventana crítica? Del 1 de diciembre al 15 de enero el SBU y la
 * tabla del IR salen y rigen: se revisa dos veces al día (docs/25 §5.6).
 */
export function inCriticalWindow(dayKey: string): boolean {
  const [, m, d] = dayKey.split("-").map(Number);
  return m === 12 || (m === 1 && d <= 15);
}

/** El día de Ecuador (UTC − 5) de una fecha ISO o de un pubDate de RSS. */
export function ecuadorDate(raw: string): string | null {
  const ms = Date.parse(raw);
  if (!Number.isFinite(ms)) return null;
  return new Date(ms - 5 * 3_600_000).toISOString().slice(0, 10);
}

/** Lo mínimo de una fuente para decidir si se revisa. */
interface SourcePick {
  id: string;
  cadence: string;
  last_run_at: string | null;
}

/**
 * Qué fuentes revisa una corrida. La semanal revisa todas, siempre (aunque
 * la diaria del mismo lunes acabe de correr). La diaria, fuera de la ventana
 * crítica, solo las diarias; y se salta cada fuente revisada hace menos de
 * 50 minutos (el cron puede repetirse), sin dejar de avisar lo pendiente.
 */
export function pickSources<T extends SourcePick>(
  sources: readonly T[],
  opts: { mode: string; today: string; nowIso: string; only?: string; force?: boolean }
): T[] {
  if (opts.only) return sources.filter((s) => s.id === opts.only);
  if (opts.mode === "semanal") return [...sources];
  const all = inCriticalWindow(opts.today);
  return sources.filter(
    (s) =>
      (all || s.cadence === "daily") &&
      (opts.force || !ranRecently(s.last_run_at, opts.nowIso))
  );
}

/** ¿La corrida anterior fue hace muy poco? (el cron de GitHub puede repetirse). */
export function ranRecently(
  lastRunIso: string | null,
  nowIso: string,
  minMinutes: number = MIN_MINUTES_BETWEEN_RUNS
): boolean {
  if (!lastRunIso) return false;
  const minutes = (Date.parse(nowIso) - Date.parse(lastRunIso)) / 60_000;
  return minutes >= 0 && minutes < minMinutes;
}

/**
 * Los elementos de un índice en una forma que no cambia con el orden: la
 * huella de una fuente es la de esta lista, no la del HTML (que cambia solo).
 */
export function canonicalItems(items: readonly string[]): string {
  return [...new Set(items.map((i) => i.trim()).filter(Boolean))].sort().join("\n");
}

/** Los elementos nuevos de un índice frente a los que ya se vieron. */
export function newItems(current: readonly string[], seen: readonly string[]): string[] {
  const old = new Set(seen);
  return [...new Set(current)].filter((i) => !old.has(i));
}
