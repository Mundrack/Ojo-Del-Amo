/**
 * El tablero de la semana que recibe el modelo (H22). Solo agregados y
 * publicaciones públicas de marcas, con referencias cortas (`p01`) en vez de
 * ids: el modelo cita esas referencias y el sistema las comprueba (B1).
 */
import { sanitizeText } from "./privacy.ts";
import {
  competitorsForModel,
  type CompetitorProfileInput,
  type PayloadCompetitor,
} from "./competitors.ts";

/** Publicación del tablero tal como la devuelve `mkt_competitor_board` (H21). */
export interface BoardPost {
  id: string;
  competitor: string;
  platform: string;
  is_own: boolean;
  post_type: string;
  published_at: string;
  views: number | null;
  likes: number;
  comments: number;
  shares: number | null;
  saves: number | null;
  topic: string | null;
  hook_type: string | null;
  tone: string | null;
  engagement: number;
  is_outlier: boolean | null;
  caption_public?: string | null;
}

/** Lo mínimo para comprobar una evidencia (B1): las métricas guardadas. */
export type PostMetrics = Pick<BoardPost, "views" | "likes" | "comments" | "engagement">;

export interface DishSales {
  menu_item_id: string | null;
  name: string;
  units: number;
  revenue: number;
}

export interface CoverageItem {
  inventory_item_id: string;
  name: string;
  unit: string;
  stock_now: number;
  daily_demand: number;
  coverage_days: number | null;
  suggested_qty: number;
  trend: string;
}

export interface PayloadPost {
  ref: string;
  account: string;
  platform: string;
  own: boolean;
  format: string;
  published: string;
  views: number | null;
  likes: number;
  comments: number;
  shares: number | null;
  saves: number | null;
  engagement: number;
  outlier: boolean | null;
  topic: string | null;
  hook: string | null;
  tone: string | null;
  caption: string;
}

/**
 * El perfil de marca tal como está en `marketing_profile` (H21; el nicho,
 * las redes activas y los platos insignia, D87). Lo escribe solo
 * `update_marketing_profile`, desde Configuración → Marketing.
 */
export interface MarketingProfile {
  voice?: Record<string, unknown> | null;
  audience?: string | null;
  niche?: string | null;
  pillars?: unknown[] | null;
  never_say?: unknown[] | null;
  goals?: unknown[] | null;
  active_networks?: unknown[] | null;
  signature_dishes?: unknown[] | null;
  team?: unknown[] | null;
}

/** ¿Hay algún texto escrito, también dentro de listas y objetos? */
function hasText(value: unknown): boolean {
  if (typeof value === "string") return value.trim() !== "";
  if (Array.isArray(value)) return value.some(hasText);
  if (value && typeof value === "object") return Object.values(value).some(hasText);
  return false;
}

/**
 * F-344: ¿el dueño escribió algo en el perfil? Basta un campo (la voz, el
 * público, el nicho, una lista o un plato insignia). Un texto no es un
 * perfil: es la nota «perfil vacío» de `ai/business-profile.md`. Lo usan el
 * lote semanal y Configuración → Marketing (la misma regla en los dos).
 */
export function isProfileFilled(profile: unknown): boolean {
  return (
    typeof profile === "object" &&
    profile !== null &&
    !Array.isArray(profile) &&
    hasText(profile)
  );
}

/** Cada texto, limpio como las publicaciones (sin correos ni números largos) y sin recortar. */
function cleanTexts(value: unknown): unknown {
  if (typeof value === "string") return sanitizeText(value, Infinity);
  if (Array.isArray(value)) return value.map(cleanTexts);
  if (value && typeof value === "object")
    return Object.fromEntries(Object.entries(value).map(([k, v]) => [k, cleanTexts(v)]));
  return value;
}

/**
 * El perfil como lo ve el modelo (en el payload y en el prompt del sistema):
 * los platos insignia sin el id de la carta (no le sirve, y un uuid puede
 * traer 7 dígitos seguidos, que la guardia de `personalDataIn` toma por un
 * teléfono y frena la semana entera) y cada texto limpio, como las
 * publicaciones: un teléfono o un correo escrito en el perfil no sale.
 */
export function profileForModel(profile: MarketingProfile): MarketingProfile {
  const dishes = profile.signature_dishes?.map((d) =>
    d && typeof d === "object" && !Array.isArray(d)
      ? Object.fromEntries(Object.entries(d).filter(([k]) => k !== "menu_item_id"))
      : d
  );
  return cleanTexts(
    dishes ? { ...profile, signature_dishes: dishes } : profile
  ) as MarketingProfile;
}

export interface WeeklyPayload {
  week_start: string;
  profile: unknown;
  posts: PayloadPost[];
  /** D87: las fichas de la competencia (hasta `MAX_COMPETITORS`, con los textos limpios). */
  competitors: PayloadCompetitor[];
  top_dishes: { name: string; units: number; revenue: number }[];
  stock_alerts: {
    name: string;
    unit: string;
    coverage_days: number | null;
    trend: string;
  }[];
  /**
   * La calidad del dato que ve el modelo. `profile` dice si el perfil de
   * marca está lleno o si llegó la nota «perfil vacío» (F-344).
   */
  data_quality: {
    posts: number;
    outliers: number;
    own_posts: number;
    profile: "lleno" | "vacio";
    /** D87: cuántas fichas de la competencia van en `competitors`. */
    competitor_profiles: number;
  };
}

const MAX_POSTS = 120;
const MAX_DISHES = 10;
const MAX_STOCK_ALERTS = 10;
/** Arma el payload y el mapa `ref → id` para comprobar la evidencia. */
export function buildPayload(input: {
  weekStart: string;
  /** El perfil de la base (lleno) o la nota «perfil vacío» (`profileOrFallback`). */
  profile: MarketingProfile | string;
  posts: BoardPost[];
  dishes: DishSales[];
  coverage: CoverageItem[];
  /** D87: las fichas de `ai_week_input` v5 (una base sin ella no las manda). */
  competitors?: CompetitorProfileInput[];
}): { payload: WeeklyPayload; refs: Map<string, BoardPost> } {
  const refs = new Map<string, BoardPost>();
  const posts = input.posts.slice(0, MAX_POSTS).map((p, i) => {
    const ref = `p${String(i + 1).padStart(2, "0")}`;
    refs.set(ref, p);
    return {
      ref,
      account: sanitizeText(p.competitor, 80),
      platform: p.platform,
      own: p.is_own,
      format: p.post_type,
      published: p.published_at.slice(0, 16),
      views: p.views,
      likes: p.likes,
      comments: p.comments,
      shares: p.shares,
      saves: p.saves,
      engagement: Number(p.engagement),
      outlier: p.is_outlier,
      topic: p.topic,
      hook: p.hook_type,
      tone: p.tone,
      caption: sanitizeText(p.caption_public),
    };
  });
  const stockAlerts = input.coverage
    .filter((c) => Number(c.suggested_qty) > 0 || c.trend === "sube")
    .slice(0, MAX_STOCK_ALERTS)
    .map((c) => ({
      name: c.name,
      unit: c.unit,
      coverage_days: c.coverage_days == null ? null : Number(c.coverage_days),
      trend: c.trend,
    }));
  const competitors = competitorsForModel(input.competitors ?? []);
  return {
    refs,
    payload: {
      week_start: input.weekStart,
      profile:
        typeof input.profile === "string"
          ? input.profile
          : profileForModel(input.profile),
      posts,
      top_dishes: input.dishes.slice(0, MAX_DISHES).map((d) => ({
        name: d.name,
        units: Number(d.units),
        revenue: Number(d.revenue),
      })),
      stock_alerts: stockAlerts,
      competitors,
      data_quality: {
        posts: posts.length,
        outliers: posts.filter((p) => p.outlier).length,
        own_posts: posts.filter((p) => p.own).length,
        profile: isProfileFilled(input.profile) ? "lleno" : "vacio",
        competitor_profiles: competitors.length,
      },
    },
  };
}

/** Mapa `ref → métricas` desde el propio payload (casos de evaluación). */
export function refsFromPayload(payload: WeeklyPayload): Map<string, PostMetrics> {
  return new Map(
    payload.posts.map((p) => [
      p.ref,
      { views: p.views, likes: p.likes, comments: p.comments, engagement: p.engagement },
    ])
  );
}
