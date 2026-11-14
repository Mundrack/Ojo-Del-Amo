/**
 * Módulo de IA, parte de datos (H21, docs/16): las listas cerradas con las
 * que se etiqueta cada publicación (las mismas de
 * `ai/skills/competitor-analysis` y de los CHECK de la migración), el rango
 * del tablero, la ventana de la cobertura y las reglas que sugieren las
 * etiquetas a partir del texto (DR24: sin IA; la persona confirma).
 */

export const PLATFORMS = ["instagram", "tiktok", "youtube"] as const;
export const POST_TYPES = [
  "video_corto",
  "video_largo",
  "carrusel",
  "foto",
  "en_vivo",
  "texto",
] as const;
export const TOPICS = [
  "producto",
  "proceso",
  "personas",
  "comunidad",
  "lugar",
  "promocion",
  "otro",
] as const;
export const HOOK_TYPES = [
  "pregunta",
  "opinion_dividida",
  "antojo_visual",
  "proceso_en_marcha",
  "reto",
  "etiqueta",
  "detras_de_camaras",
  "oferta",
  "tendencia_audio",
  "sin_gancho",
] as const;
export const TONES = [
  "cercano",
  "humor",
  "premium",
  "informativo",
  "urgente",
  "nostalgico",
] as const;

export type Platform = (typeof PLATFORMS)[number];
export type PostType = (typeof POST_TYPES)[number];
export type Topic = (typeof TOPICS)[number];
export type HookType = (typeof HOOK_TYPES)[number];
export type Tone = (typeof TONES)[number];

export interface Competitor {
  id: string;
  name: string;
  platform: Platform;
  handle: string;
  is_own: boolean;
  active: boolean;
  /** R6b-2: archivada (no se borra; sus publicaciones se guardan). */
  archived_at?: string | null;
}

/** Decimales con que se muestra el engagement (los conteos son enteros). */
export const ENGAGEMENT_DECIMALS = 3;

/** Fila de `mkt_competitor_board` (engagement y outlier calculados en SQL). */
export interface BoardRow {
  id: string;
  competitor_id: string;
  competitor: string;
  platform: Platform;
  is_own: boolean;
  url: string;
  post_type: PostType;
  published_at: string;
  views: number | null;
  likes: number;
  comments: number;
  shares: number | null;
  saves: number | null;
  topic: Topic | null;
  hook_type: HookType | null;
  tone: Tone | null;
  engagement: number;
  baseline_mean: number | null;
  baseline_sd: number | null;
  baseline_n: number;
  /** null = menos de 5 publicaciones del competidor en 8 semanas: no se decide. */
  is_outlier: boolean | null;
}

/** Fila de `mkt_inventory_coverage`. */
export interface CoverageRow {
  inventory_item_id: string;
  name: string;
  unit: string;
  stock_now: number;
  min_quantity: number | null;
  daily_demand: number;
  coverage_days: number | null;
  lead_time_days: number;
  safety_margin_days: number;
  suggested_qty: number;
  trend: "sube" | "baja" | "estable";
  forecast_confidence: "alta" | "media" | "baja";
  dishes: string[];
}

const DEFAULT_BOARD_DAYS = 7;
const MAX_BOARD_DAYS = 366;
export const COVERAGE_WEEKS = { min: 1, max: 12, default: 4 } as const;

type Params = Record<string, string | string[] | undefined>;
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

function first(value: string | string[] | undefined): string | undefined {
  return Array.isArray(value) ? value[0] : value;
}

function ecuadorDateKey(date: Date): string {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Guayaquil",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(date);
}

function shiftDays(key: string, days: number): string {
  const [y, m, d] = key.split("-").map(Number);
  return new Date(Date.UTC(y, m - 1, d + days)).toISOString().slice(0, 10);
}

function validKey(value: string | undefined): string | undefined {
  if (!value || !DATE_RE.test(value)) return undefined;
  return shiftDays(value, 0) === value ? value : undefined;
}

/** Rango del tablero desde la URL: por defecto, los últimos 7 días en Ecuador. */
export function parseBoardRange(
  params: Params,
  now = new Date()
): { from: string; to: string } {
  let to = validKey(first(params.to)) ?? ecuadorDateKey(now);
  let from = validKey(first(params.from)) ?? shiftDays(to, -(DEFAULT_BOARD_DAYS - 1));
  if (from > to) [from, to] = [to, from];
  const minFrom = shiftDays(to, -(MAX_BOARD_DAYS - 1));
  if (from < minFrom) from = minFrom;
  return { from, to };
}

/** Ventana de la cobertura desde la URL (`?semanas=`), de 1 a 12; por defecto 4. */
export function parseCoverageWeeks(params: Params): number {
  const n = Number(first(params.semanas));
  return Number.isInteger(n) && n >= COVERAGE_WEEKS.min && n <= COVERAGE_WEEKS.max
    ? n
    : COVERAGE_WEEKS.default;
}

export interface LabelSuggestion {
  topic?: Topic;
  hook_type?: HookType;
  tone?: Tone;
}

/**
 * Reglas simples sobre el texto público (DR24, sin IA): solo sugieren; la
 * persona elige en el formulario. Ninguna regla mira datos de quien comenta.
 */
export function suggestLabels(caption: string): LabelSuggestion {
  const text = caption.toLowerCase();
  const out: LabelSuggestion = {};
  if (/2x1|descuento|promo|oferta|%|gratis/.test(text)) {
    out.topic = "promocion";
    out.hook_type = "oferta";
  } else if (/receta|prepar|parrilla|cocin|paso a paso/.test(text)) {
    out.topic = "proceso";
    out.hook_type = "proceso_en_marcha";
  } else if (/detr[aá]s de|nuestro equipo|chef|cocineros/.test(text)) {
    out.topic = "personas";
    out.hook_type = "detras_de_camaras";
  }
  if (/etiqueta a|menciona a/.test(text)) out.hook_type = "etiqueta";
  else if (/\breto\b|challenge/.test(text)) out.hook_type = "reto";
  else if (!out.hook_type && text.includes("?")) out.hook_type = "pregunta";
  if (/solo hoy|[uú]ltimo d[ií]a|hasta agotar/.test(text)) out.tone = "urgente";
  else if (/jaja|😂|🤣/.test(text)) out.tone = "humor";
  else if (/abuel|tradici|como antes|de siempre/.test(text)) out.tone = "nostalgico";
  return out;
}

/** Formulario de captura tal como lo escribe la persona (todo texto). */
export interface PostForm {
  competitorId: string;
  url: string;
  postType: PostType;
  /** `<input type="datetime-local">` en hora de Ecuador. */
  publishedAt: string;
  views: string;
  likes: string;
  comments: string;
  shares: string;
  saves: string;
  caption: string;
  topic: Topic | "";
  hookType: HookType | "";
  tone: Tone | "";
}

export const EMPTY_POST_FORM: PostForm = {
  competitorId: "",
  url: "",
  postType: "video_corto",
  publishedAt: "",
  views: "",
  likes: "",
  comments: "",
  shares: "",
  saves: "",
  caption: "",
  topic: "",
  hookType: "",
  tone: "",
};

export type PostFormError =
  "competitor_required" | "url_invalid" | "date_required" | "number_invalid";

const METRICS = ["views", "likes", "comments", "shares", "saves"] as const;
const COUNT_RE = /^\d{1,9}$/;

/** Primer problema del formulario (la base vuelve a validar todo). */
export function postFormError(f: PostForm): PostFormError | null {
  if (!f.competitorId) return "competitor_required";
  if (!/^https:\/\/\S+$/.test(f.url.trim())) return "url_invalid";
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(f.publishedAt)) return "date_required";
  for (const key of METRICS) {
    const v = f[key].trim();
    if (v !== "" && !COUNT_RE.test(v)) return "number_invalid";
  }
  return null;
}

const count = (v: string): number | null => (v.trim() === "" ? null : Number(v.trim()));

/** Fila para `competitor_posts`; la hora local de Ecuador va con su desfase (-05:00). */
export function postFromForm(f: PostForm) {
  return {
    competitor_id: f.competitorId,
    url: f.url.trim(),
    post_type: f.postType,
    published_at: `${f.publishedAt}:00-05:00`,
    views: count(f.views),
    likes: count(f.likes) ?? 0,
    comments: count(f.comments) ?? 0,
    shares: count(f.shares),
    saves: count(f.saves),
    caption_public: f.caption.trim() || null,
    topic: f.topic || null,
    hook_type: f.hookType || null,
    tone: f.tone || null,
  };
}

/** Cuenta leída de la base: solo con una red de la lista (la base ya lo exige). */
export function toCompetitor(row: {
  id: string;
  name: string;
  platform: string;
  handle: string;
  is_own: boolean;
  active: boolean;
}): Competitor | null {
  const platform = PLATFORMS.find((p) => p === row.platform);
  return platform ? { ...row, platform } : null;
}

/** Una corrida del recolector de fuentes oficiales (H24), como la guarda `source_runs`. */
export interface SourceRun {
  id: string;
  platform: "instagram" | "youtube";
  status: "ok" | "fallido" | "sin_clave";
  competitors: number;
  fetched: number;
  inserted: number;
  updated: number;
  note: string | null;
  triggered_by: "cron" | "manual";
  started_at: string;
}
