/**
 * Las fichas de la competencia que recibe el modelo (D87): las escribe el
 * dueño a mano en Marketing → Competencia (`save_competitor_profile`), las
 * manda `ai_week_input` v5 sin las notas y aquí se limpian y se recortan como
 * las publicaciones del tablero. Lo usa `buildPayload` (`payload.ts`).
 */
import { sanitizeText } from "./privacy.ts";

/**
 * La ficha de una cuenta de la competencia tal como la manda `ai_week_input`
 * v5 (D87): la escribe el dueño a mano en Marketing → Competencia, sin las
 * notas (no salen de la base).
 */
export interface CompetitorProfileInput {
  name: string;
  platform: string;
  sector: string | null;
  cuisine: string | null;
  price_range: string | null;
  typical_price_usd: number | null;
  signature_dishes: unknown;
  delivery_apps: unknown;
  rating: number | null;
  rating_count: number | null;
  rating_source: string | null;
  positioning: string | null;
  observed_on: string;
}

/** La ficha como la ve el modelo: `account` es el mismo nombre que en `posts`. */
export interface PayloadCompetitor {
  account: string;
  platform: string;
  sector: string | null;
  cuisine: string | null;
  price_range: string | null;
  typical_price_usd: number | null;
  dishes: { name: string; price_usd: number | null }[];
  apps: string[];
  rating: number | null;
  rating_count: number | null;
  rating_source: string | null;
  positioning: string | null;
  /** El día en que el dueño lo vio (AAAA-MM-DD); no pasa por `sanitizeText`, que lo tomaría por un número. */
  observed_on: string;
}

/**
 * D87: las fichas de la competencia que ve el modelo, y lo que lleva cada
 * una. Al integrar el lote 2a (3-nov) bajó de 10 a 8: con el esquema y la
 * skill más largos de D85, un lote con el perfil, las 10 fichas y el tablero
 * al máximo dejaba el peor caso del resumen en el modelo de respaldo en
 * 0,5028 USD, sobre `PER_CALL_CAP_USD` (`competencia-perfil.test.ts`); con 8
 * queda en 0,4957.
 */
const MAX_COMPETITORS = 8;
const MAX_COMPETITOR_DISHES = 5;
const MAX_COMPETITOR_APPS = 5;
/** El largo de cada texto de una ficha en el payload (caracteres). */
const COMPETITOR_TEXT = {
  account: 80,
  label: 80,
  dish: 60,
  app: 40,
  positioning: 300,
} as const;

/** Un número de la base (numeric llega como número o como texto), o null. */
function numberOrNull(value: unknown): number | null {
  const n =
    typeof value === "number" ? value : typeof value === "string" ? Number(value) : NaN;
  return Number.isFinite(n) ? n : null;
}

/** Un texto limpio y recortado, o null si queda vacío. */
const cleanOrNull = (value: unknown, max: number): string | null =>
  typeof value === "string" ? sanitizeText(value, max) || null : null;

/** ¿Es un plato destacado con nombre? */
const isNamedDish = (d: unknown): d is { name: string; price_usd?: unknown } =>
  !!d && typeof d === "object" && typeof (d as { name?: unknown }).name === "string";

/**
 * D87: las fichas como las ve el modelo, con los textos limpios como las
 * publicaciones (sin correos ni números largos) y recortados.
 */
export function competitorsForModel(rows: CompetitorProfileInput[]): PayloadCompetitor[] {
  return rows.slice(0, MAX_COMPETITORS).map((c) => ({
    account: sanitizeText(c.name, COMPETITOR_TEXT.account),
    platform: c.platform,
    sector: cleanOrNull(c.sector, COMPETITOR_TEXT.label),
    cuisine: cleanOrNull(c.cuisine, COMPETITOR_TEXT.label),
    price_range: c.price_range,
    typical_price_usd: numberOrNull(c.typical_price_usd),
    dishes: (Array.isArray(c.signature_dishes) ? c.signature_dishes : [])
      .filter(isNamedDish)
      .slice(0, MAX_COMPETITOR_DISHES)
      .map((d) => ({
        name: sanitizeText(d.name, COMPETITOR_TEXT.dish),
        price_usd: numberOrNull(d.price_usd),
      })),
    apps: (Array.isArray(c.delivery_apps) ? c.delivery_apps : [])
      .filter((a): a is string => typeof a === "string")
      .slice(0, MAX_COMPETITOR_APPS)
      .map((a) => sanitizeText(a, COMPETITOR_TEXT.app)),
    rating: numberOrNull(c.rating),
    rating_count: numberOrNull(c.rating_count),
    rating_source: c.rating_source,
    positioning: cleanOrNull(c.positioning, COMPETITOR_TEXT.positioning),
    observed_on: c.observed_on,
  }));
}
