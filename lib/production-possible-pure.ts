/**
 * «Producción posible» (D48; F-307, pedido 5a del dueño): lo que devuelve
 * `inventory_production_possible`, ya leído, y la cobertura de la tarjeta de
 * Finanzas. Módulo puro: la regla (la mezcla de ventas, el agotamiento y el
 * precio sin IVA) vive en la base (docs/04, docs/38 §8); aquí solo se lee.
 */

/** Las semanas de la mezcla de ventas: el mismo valor por defecto que la función SQL. */
export const PRODUCTION_DEFAULT_WEEKS = 8;

/** Las pestañas de Inventario: la portada (el stock), los movimientos y la producción posible. */
export const INVENTORY_TABS = [
  { key: "stock", slug: "" },
  { key: "movements", slug: "movimientos" },
  { key: "possible", slug: "produccion" },
] as const;

/** Un plato activo con receta. */
export interface PossibleDish {
  id: string;
  name: string;
  /** Si todo el stock fuera para este plato (la receta del plato); null si no se pudo calcular. */
  possibleAlone: number | null;
  /** Lo que sale de él siguiendo la mezcla de ventas (porciones enteras). */
  achievable: number;
  /** Sin IVA: el promedio de lo alcanzable o, sin porciones, el de la carta. */
  unitPriceNet: number;
  /** Venta alcanzable sin IVA. */
  net: number;
}

export interface ProductionPossible {
  weeks: number;
  sample: {
    from: string;
    to: string;
    portions: number;
    /** Lo vendido en la ventana de platos que hoy no se pueden preparar. */
    unavailablePortions: number;
    /** Sin ventas en la ventana: partes iguales entre los platos. */
    fallbackEqualShares: boolean;
  };
  achievable: { portions: number; net: number };
  firstToRunOut: { id: string; name: string; unit: string; quantity: number } | null;
  /** Días hasta que se acaba el primero, al ritmo de venta; null sin ventas. */
  daysCovered: number | null;
  dishes: PossibleDish[];
}

type Obj = Record<string, unknown>;

const isObj = (v: unknown): v is Obj =>
  typeof v === "object" && v !== null && !Array.isArray(v);
const num = (v: unknown): number | null => {
  const n =
    typeof v === "number"
      ? v
      : typeof v === "string" && v.trim() !== ""
        ? Number(v)
        : NaN;
  return Number.isFinite(n) ? n : null;
};
const text = (v: unknown): string | null => (typeof v === "string" ? v : null);

function parseDish(v: unknown): PossibleDish | null {
  if (!isObj(v)) return null;
  const id = text(v.id);
  const name = text(v.name);
  const achievable = num(v.achievable);
  const unitPriceNet = num(v.unit_price_net);
  const net = num(v.net);
  if (
    !id ||
    name === null ||
    achievable === null ||
    unitPriceNet === null ||
    net === null
  )
    return null;
  return {
    id,
    name,
    possibleAlone: num(v.possible_alone),
    achievable,
    unitPriceNet,
    net,
  };
}

function parseFirst(v: unknown): ProductionPossible["firstToRunOut"] | undefined {
  if (v === null || v === undefined) return null;
  if (!isObj(v)) return undefined;
  const id = text(v.id);
  const name = text(v.name);
  const unit = text(v.unit);
  const quantity = num(v.quantity);
  if (!id || name === null || unit === null || quantity === null) return undefined;
  return { id, name, unit, quantity };
}

/**
 * La respuesta de la base, ya con números; `null` si no tiene la forma
 * esperada (la pantalla lo trata como un fallo de lectura, regla C11).
 */
export function parseProductionPossible(raw: unknown): ProductionPossible | null {
  if (!isObj(raw) || raw.ok !== true) return null;
  const { sample, achievable } = raw;
  if (!isObj(sample) || !isObj(achievable) || !Array.isArray(raw.dishes)) return null;
  const weeks = num(raw.weeks);
  const portions = num(sample.portions);
  const unavailable = num(sample.unavailable_portions);
  const from = text(sample.from);
  const to = text(sample.to);
  const totalPortions = num(achievable.portions);
  const totalNet = num(achievable.net);
  const first = parseFirst(raw.first_to_run_out);
  const dishes = raw.dishes.map(parseDish);
  if (
    weeks === null ||
    portions === null ||
    unavailable === null ||
    !from ||
    !to ||
    totalPortions === null ||
    totalNet === null ||
    first === undefined ||
    dishes.some((d) => d === null)
  ) {
    return null;
  }
  return {
    weeks,
    sample: {
      from,
      to,
      portions,
      unavailablePortions: unavailable,
      fallbackEqualShares: sample.fallback_equal_shares === true,
    },
    achievable: { portions: totalPortions, net: totalNet },
    firstToRunOut: first,
    daysCovered: num(raw.days_covered),
    dishes: dishes as PossibleDish[],
  };
}

/**
 * Cuántas veces la venta alcanzable cubre los gastos fijos del restaurante
 * más la nómina del mes (F-307: el hogar no entra, ETI-07); `null` si no hay
 * costos que cubrir.
 */
export function productionCoverage(
  net: number,
  fixedMonthly: number,
  payrollMonthly: number
): number | null {
  const costs = fixedMonthly + payrollMonthly;
  return costs > 0 ? net / costs : null;
}
