/**
 * Las fichas de la competencia en Marketing → Competencia (D87): el
 * formulario y sus reglas. La base vuelve a validar todo
 * (`save_competitor_profile`, regla B12); aquí solo se arma lo que se manda
 * y se avisa antes del viaje. Sin búsqueda web, sin scraping y sin IA
 * (DR24): el dueño escribe lo que ve.
 */

export const PRICE_RANGES = ["bajo", "medio", "alto"] as const;
export type PriceRange = (typeof PRICE_RANGES)[number];

export const RATING_SOURCES = [
  "google",
  "tripadvisor",
  "facebook",
  "instagram",
  "otro",
] as const;
export type RatingSource = (typeof RATING_SOURCES)[number];

/**
 * Gemelas de las constantes de `save_competitor_profile` (migración
 * 20261030032000); `competencia-perfil.test.ts` las compara con la migración.
 */
export const COMPETITOR_PROFILE_LIMITS = {
  /** El sector y la cocina. */
  label: { max: 120 },
  positioning: { max: 300 },
  notes: { max: 1000 },
  price: { max: 500, scale: 2 },
  dishes: { items: 10, nameMax: 80 },
  apps: { items: 5, min: 2, max: 40 },
  rating: { min: 1, max: 5, scale: 1 },
  ratingCount: { max: 10_000_000 },
} as const;

/** La fila de `competitor_profiles` como la lee el panel (las listas llegan como JSON). */
export interface CompetitorProfileRow {
  competitor_id: string;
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
  notes: string | null;
  observed_on: string;
  updated_at: string;
}

/** Un plato destacado en el formulario: nombre y precio (texto, puede ir vacío). */
export interface CompetitorDishRow {
  name: string;
  price: string;
}

export interface CompetitorProfileForm {
  sector: string;
  cuisine: string;
  price_range: "" | PriceRange;
  typical_price: string;
  dishes: CompetitorDishRow[];
  /** Las apps de domicilio, separadas por coma. */
  apps: string;
  rating: string;
  rating_count: string;
  rating_source: "" | RatingSource;
  positioning: string;
  notes: string;
  /** AAAA-MM-DD (el `<input type="date">`). */
  observed_on: string;
}

/** Lo que recibe `save_competitor_profile`. Un `type`: así vale como `Json`. */
export type CompetitorProfilePayload = {
  competitor_id: string;
  sector: string;
  cuisine: string;
  price_range: string | null;
  typical_price_usd: number | null;
  signature_dishes: { name: string; price_usd: number | null }[];
  delivery_apps: string[];
  rating: number | null;
  rating_count: number | null;
  rating_source: string | null;
  positioning: string;
  notes: string;
  observed_on: string;
};

/** Un aviso del formulario: el campo y la clave del texto con sus valores. */
export interface CompetitorProfileFormError {
  field: string;
  key: string;
  values?: Record<string, number>;
}

/** Largo en caracteres como lo cuenta la base (`char_length`), no en UTF-16. */
const length = (s: string): number => [...s].length;

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

const texts = (value: unknown): string[] =>
  Array.isArray(value) ? value.filter((v): v is string => typeof v === "string") : [];

const record = (value: unknown): Record<string, unknown> =>
  value && typeof value === "object" && !Array.isArray(value)
    ? (value as Record<string, unknown>)
    : {};

const numberText = (value: unknown): string =>
  value === null || value === undefined || value === "" ? "" : String(value);

/** Un número escrito a mano («9,50» o «9.50»); null si está vacío; NaN si no es un número. */
function parseAmount(text: string): number | null {
  const t = text.trim().replace(",", ".");
  if (t === "") return null;
  return /^-?\d+(\.\d+)?$/.test(t) ? Number(t) : Number.NaN;
}

/** ¿Tiene a lo sumo `scale` decimales? (como `round(x, scale) = x` en la base). */
const fitsScale = (n: number, scale: number): boolean =>
  Math.abs(Math.round(n * 10 ** scale) - n * 10 ** scale) < 1e-6;

/** Las apps escritas «separadas por coma», sin espacios a los lados ni vacías. */
function splitApps(text: string): string[] {
  return text
    .split(",")
    .map((a) => a.trim())
    .filter(Boolean);
}

/** El formulario a partir de la ficha guardada, o vacío con la fecha de hoy. */
export function profileFormFrom(
  row: CompetitorProfileRow | null,
  today: string
): CompetitorProfileForm {
  const rawDishes: unknown = row?.signature_dishes;
  const dishes = (Array.isArray(rawDishes) ? rawDishes : [])
    .map(record)
    .filter((d) => typeof d.name === "string")
    .map((d) => ({ name: d.name as string, price: numberText(d.price_usd) }));
  const range = (PRICE_RANGES as readonly string[]).includes(row?.price_range ?? "")
    ? (row?.price_range as PriceRange)
    : "";
  const source = (RATING_SOURCES as readonly string[]).includes(row?.rating_source ?? "")
    ? (row?.rating_source as RatingSource)
    : "";
  return {
    sector: row?.sector ?? "",
    cuisine: row?.cuisine ?? "",
    price_range: range,
    typical_price: numberText(row?.typical_price_usd),
    dishes,
    apps: texts(row?.delivery_apps).join(", "),
    rating: numberText(row?.rating),
    rating_count: numberText(row?.rating_count),
    rating_source: source,
    positioning: row?.positioning ?? "",
    notes: row?.notes ?? "",
    observed_on: row?.observed_on ?? today,
  };
}

/** Lo que se manda: textos recortados, platos con nombre y los números ya convertidos. */
export function profileFormToPayload(
  competitorId: string,
  form: CompetitorProfileForm
): CompetitorProfilePayload {
  const amount = (text: string): number | null => {
    const n = parseAmount(text);
    return n === null || Number.isNaN(n) ? null : n;
  };
  return {
    competitor_id: competitorId,
    sector: form.sector.trim(),
    cuisine: form.cuisine.trim(),
    price_range: form.price_range || null,
    typical_price_usd: amount(form.typical_price),
    signature_dishes: form.dishes
      .filter((d) => d.name.trim())
      .map((d) => ({ name: d.name.trim(), price_usd: amount(d.price) })),
    delivery_apps: splitApps(form.apps),
    rating: amount(form.rating),
    rating_count: amount(form.rating_count),
    rating_source: form.rating_source || null,
    positioning: form.positioning.trim(),
    notes: form.notes.trim(),
    observed_on: form.observed_on.trim(),
  };
}

/** ¿Hay dos iguales sin mirar mayúsculas (como la base)? */
const hasRepeated = (items: string[]): boolean =>
  new Set(items.map((i) => i.toLowerCase())).size !== items.length;

/** El precio de un campo: vacío sirve; si no, de 0 al máximo con sus decimales. */
function priceError(field: string, text: string): CompetitorProfileFormError | null {
  const n = parseAmount(text);
  const L = COMPETITOR_PROFILE_LIMITS.price;
  if (n === null) return null;
  return Number.isNaN(n) || n < 0 || n > L.max || !fitsScale(n, L.scale)
    ? { field, key: "errors.price", values: { ...L } }
    : null;
}

/** Los avisos del rating, sus opiniones y su fuente, como los rechazaría la base. */
function ratingError(form: CompetitorProfileForm): CompetitorProfileFormError | null {
  const L = COMPETITOR_PROFILE_LIMITS;
  const rating = parseAmount(form.rating);
  const count = parseAmount(form.rating_count);
  if (
    rating !== null &&
    (Number.isNaN(rating) ||
      rating < L.rating.min ||
      rating > L.rating.max ||
      !fitsScale(rating, L.rating.scale))
  )
    return { field: "rating", key: "errors.rating", values: { ...L.rating } };
  if ((rating === null) !== (form.rating_source === ""))
    return {
      field: rating === null ? "rating" : "rating_source",
      key: "errors.rating_pair",
    };
  if (
    count !== null &&
    (rating === null ||
      Number.isNaN(count) ||
      count < 0 ||
      count > L.ratingCount.max ||
      !Number.isInteger(count))
  )
    return {
      field: "rating_count",
      key: "errors.rating_count",
      values: { ...L.ratingCount },
    };
  return null;
}

/** El primer campo que la base rechazaría, para avisar antes del viaje; null si todo sirve. */
export function firstProfileFormError(
  form: CompetitorProfileForm,
  today: string
): CompetitorProfileFormError | null {
  const L = COMPETITOR_PROFILE_LIMITS;
  const p = profileFormToPayload("", form);
  const tooLong = (
    field: string,
    value: string,
    max: number
  ): CompetitorProfileFormError | null =>
    length(value) > max ? { field, key: "errors.too_long", values: { max } } : null;
  const names = p.signature_dishes.map((d) => d.name);
  const apps = p.delivery_apps;
  const date = form.observed_on.trim();
  const empty =
    !p.sector &&
    !p.cuisine &&
    !p.price_range &&
    !form.typical_price.trim() &&
    names.length === 0 &&
    apps.length === 0 &&
    !form.rating.trim() &&
    !p.positioning &&
    !p.notes;
  return (
    tooLong("sector", p.sector, L.label.max) ??
    tooLong("cuisine", p.cuisine, L.label.max) ??
    priceError("typical_price", form.typical_price) ??
    (names.length > L.dishes.items || hasRepeated(names)
      ? { field: "dishes", key: "errors.dishes", values: { items: L.dishes.items } }
      : null) ??
    form.dishes
      .map((d, i) =>
        d.name.trim()
          ? (tooLong(`dish_name_${i}`, d.name.trim(), L.dishes.nameMax) ??
            priceError(`dish_price_${i}`, d.price))
          : null
      )
      .find(Boolean) ??
    (apps.length > L.apps.items ||
    hasRepeated(apps) ||
    apps.some((a) => length(a) < L.apps.min || length(a) > L.apps.max)
      ? { field: "apps", key: "errors.apps", values: { ...L.apps } }
      : null) ??
    ratingError(form) ??
    tooLong("positioning", p.positioning, L.positioning.max) ??
    tooLong("notes", p.notes, L.notes.max) ??
    (date !== "" && (!DATE_RE.test(date) || date > today)
      ? { field: "observed_on", key: "errors.observed_on" }
      : null) ??
    (empty ? { field: "sector", key: "errors.empty" } : null)
  );
}
