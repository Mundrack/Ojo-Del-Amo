import type { CartLine } from "@/lib/cart-store";
import type { MenuVariant, OrderType } from "@/lib/types";
import { parseUuid } from "@/lib/validation";

/**
 * Platos agotados al elegir (28-oct): lo que lee el panel de
 * `menu_portions_available()`. Cada opción de un plato trae las porciones
 * enteras que alcanzan ahora sin combo (`base`) y en combo (`combo`, si el
 * plato lo tiene); null = sin límite (la opción no tiene receta). Desde
 * F-244 (web, 29-oct) la carta pública lee `menu_sold_out()`, que con la
 * misma regla da solo qué platos están agotados, sin cantidades
 * (`parseSoldOut`, `soldOutLimiter`). Solo informa: `create_order` vuelve a
 * revisar el stock al guardar y decide.
 */
export interface PortionOption {
  base: number | null;
  combo?: number | null;
}
export interface DishPortions extends PortionOption {
  /** Por clave de variante: su receta propia o, si no tiene, la del plato (F-133). */
  variants?: Record<string, PortionOption>;
}
/** Por id del plato. Un plato que no está no tiene receta: sin límite. */
export type MenuPortions = Record<string, DishPortions>;

/** Lo que llega de la base, ya revisado: null si no sirve (el panel sigue como antes). */
export function parseMenuPortions(raw: unknown): MenuPortions | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as { ok?: unknown; portions?: unknown };
  if (r.ok !== true || !r.portions || typeof r.portions !== "object") return null;
  return r.portions as MenuPortions;
}

function countOf(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) ? Math.max(0, value) : null;
}

/** Las porciones de una opción (plato, variante, combo); null = sin límite. */
export function optionPortions(
  portions: MenuPortions | null,
  itemId: string,
  variantKey: string | null,
  combo: boolean
): number | null {
  const dish = portions?.[itemId];
  if (!dish) return null;
  // Una variante que no está (la carta cambió después de leer): sin límite.
  const option = variantKey ? dish.variants?.[variantKey] : dish;
  if (!option) return null;
  return countOf(combo && option.combo !== undefined ? option.combo : option.base);
}

/** Las unidades que ya van en esta orden de ese plato y esa variante (con o sin combo). */
export function unitsInLines(
  lines: CartLine[],
  itemId: string,
  variantKey: string | null
): number {
  return lines
    .filter((l) => l.menu_item_id === itemId && (l.variant_key ?? null) === variantKey)
    .reduce((sum, l) => sum + l.quantity, 0);
}

/** Cuántas unidades más se pueden agregar de esa opción; null = sin límite. */
export function unitsLeft(
  portions: MenuPortions | null,
  lines: CartLine[],
  itemId: string,
  variantKey: string | null,
  combo: boolean
): number | null {
  const total = optionPortions(portions, itemId, variantKey, combo);
  if (total === null) return null;
  return Math.max(0, total - unitsInLines(lines, itemId, variantKey));
}

/** El plato no da para una unidad más en ninguna de sus opciones (sin combo). */
export function dishSoldOut(
  portions: MenuPortions | null,
  lines: CartLine[],
  item: { id: string; variants?: MenuVariant[] | null }
): boolean {
  const keys = (item.variants ?? []).map((v) => v.key).filter(Boolean);
  const options = keys.length > 0 ? keys : [null];
  return options.every((key) => unitsLeft(portions, lines, item.id, key, false) === 0);
}

/**
 * Si los topes valen para este tipo de pedido. Una reserva nunca se bloquea:
 * `create_order` no aparta su stock al reservarla, se descuenta el día que la
 * cocina la empieza (4.4, docs/03).
 */
export function portionLimitsApply(orderType: OrderType | null): boolean {
  return orderType !== null && orderType !== "reserva";
}

/**
 * F-244 (web): los ids de los platos agotados de `menu_sold_out()`
 * (`{ok: true, sold_out: [uuid…]}`). Un id que no es uuid se descarta; si la
 * respuesta no tiene esa forma (rechazo, tope de intentos, otra cosa), null:
 * la web sigue como antes y `create_order` decide (regla S11).
 */
export function parseSoldOut(raw: unknown): Set<string> | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as { ok?: unknown; sold_out?: unknown };
  if (r.ok !== true || !Array.isArray(r.sold_out)) return null;
  const ids = r.sold_out
    .map((id) => (typeof id === "string" ? parseUuid(id) : null))
    .filter((id): id is string => id !== null);
  return new Set(ids);
}

/**
 * D117: cada sucursal lleva su propio stock. `menu_portions_available` y
 * `menu_sold_out` dan lo de la principal (`portions`, `sold_out`, como
 * antes) y lo de cada sucursal (`by_branch`); la pantalla usa lo de la
 * sucursal del pedido (`forBranch`).
 */
export interface ByBranch<T> {
  main: T;
  byBranch: Record<string, T>;
}

/** Las entradas de `by_branch` con un id de sucursal válido y un valor que `parse` acepta. */
function branchEntries<T>(
  raw: unknown,
  parse: (value: unknown) => T | null
): Record<string, T> {
  const by =
    raw && typeof raw === "object" ? (raw as { by_branch?: unknown }).by_branch : null;
  const out: Record<string, T> = {};
  if (!by || typeof by !== "object" || Array.isArray(by)) return out;
  for (const [id, value] of Object.entries(by)) {
    const key = parseUuid(id);
    const parsed = parse(value);
    if (key && parsed !== null) out[key] = parsed;
  }
  return out;
}

/** Las porciones de la principal y de cada sucursal; null si la respuesta no sirve. */
export function parseBranchPortions(raw: unknown): ByBranch<MenuPortions> | null {
  const main = parseMenuPortions(raw);
  if (!main) return null;
  return {
    main,
    byBranch: branchEntries(raw, (value) =>
      value && typeof value === "object" && !Array.isArray(value)
        ? (value as MenuPortions)
        : null
    ),
  };
}

/** Lo agotado en la principal y en cada sucursal; null si la respuesta no sirve. */
export function parseBranchSoldOut(raw: unknown): ByBranch<Set<string>> | null {
  const main = parseSoldOut(raw);
  if (!main) return null;
  return {
    main,
    byBranch: branchEntries(raw, (value) => parseSoldOut({ ok: true, sold_out: value })),
  };
}

/**
 * Lo de la sucursal del pedido; sin ella (a domicilio la web no sabe todavía
 * qué local entrega) o si la base no la trajo, lo de la principal.
 */
export function forBranch<T>(
  value: ByBranch<T> | null,
  branchId?: string | null
): T | null {
  if (!value) return null;
  return (branchId ? value.byBranch[branchId] : undefined) ?? value.main;
}

/**
 * Para la pantalla del plato de la web: un plato agotado no da ninguna
 * unidad en ninguna opción (0), así la hoja dice «Agotado» y no deja
 * agregarlo, como en el panel; los demás, sin tope (undefined).
 */
export function soldOutLimiter(
  soldOut: ReadonlySet<string>,
  itemId: string
): ((variantKey: string | null, combo: boolean) => number | null) | undefined {
  return soldOut.has(itemId) ? () => 0 : undefined;
}
