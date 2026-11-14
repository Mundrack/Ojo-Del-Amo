/**
 * D89 (F-317, F-318): las reglas de una compra que «Nueva compra» repite para
 * avisar en su campo antes de llamar (el espejo de B12). La base las vuelve a
 * validar y manda: `register_purchase` v6 (migración 20261030040000).
 */
import { DAY_MS } from "@/lib/time-pure";

/** Además del mes en curso, cuántos días hacia atrás puede ir la fecha. */
export const PURCHASE_BACK_DAYS = 7;

const DAY_KEY_LENGTH = 10;
const MONTH_KEY_LENGTH = 7;

/** Un día `YYYY-MM-DD` menos `days` días de calendario. */
function minusDays(dayKey: string, days: number): string {
  const at = Date.parse(`${dayKey}T00:00:00Z`) - days * DAY_MS;
  return new Date(at).toISOString().slice(0, DAY_KEY_LENGTH);
}

/**
 * La ventana de la fecha de una compra (días de Quito): nunca futura y, hacia
 * atrás, hasta el primer día del mes en curso o hasta 7 días, lo que sea más
 * antiguo. Lo de antes se registra con el contador, como un ajuste.
 */
export function purchaseDateWindow(todayKey: string): { minDay: string; maxDay: string } {
  const monthStart = `${todayKey.slice(0, MONTH_KEY_LENGTH)}-01`;
  const back = minusDays(todayKey, PURCHASE_BACK_DAYS);
  return { minDay: back < monthStart ? back : monthStart, maxDay: todayKey };
}

/** ¿El día `YYYY-MM-DD` (de Quito) cae dentro de la ventana de hoy? */
export function purchaseDayAllowed(dayKey: string, todayKey: string): boolean {
  const { minDay, maxDay } = purchaseDateWindow(todayKey);
  return dayKey >= minDay && dayKey <= maxDay;
}

/** Un insumo con su unidad y, desde D128, su unidad de compra (el paquete) y cuánto trae. */
export interface PurchaseItemUnits {
  unit: string;
  purchase_unit?: string | null;
  purchase_factor?: number | null;
}

/**
 * D128: las unidades en que se compra un insumo: la suya y, si la tiene, la
 * de compra («paquete»). Sin insumo, null: la unidad es libre.
 */
export function purchaseUnitOptions(item: PurchaseItemUnits | null): string[] | null {
  if (!item) return null;
  return item.purchase_unit && item.purchase_factor
    ? [item.purchase_unit, item.unit]
    : [item.unit];
}

/**
 * La unidad de la compra: ligada a un insumo, la elegida si es una de las
 * suyas (D128) y si no, la del insumo (D89: 3 «unidad» no son 3 kg).
 */
export function purchaseUnitFor(item: PurchaseItemUnits | null, chosen: string): string {
  const options = purchaseUnitOptions(item);
  if (!options) return chosen;
  return options.includes(chosen) ? chosen : options[options.length - 1];
}

/**
 * D128: cuánto entra al stock, en la unidad del insumo: en la unidad de
 * compra, la cantidad por su factor (2 paquetes de 12 lonjas, 24). La base
 * hace la misma cuenta (`register_purchase` v8) y la congela en la compra.
 */
export function stockQuantityFor(
  item: PurchaseItemUnits | null,
  unit: string,
  quantity: number
): number {
  return item?.purchase_unit && item.purchase_factor && unit === item.purchase_unit
    ? quantity * item.purchase_factor
    : quantity;
}

/** Los campos de «Nueva compra» que puede señalar la base con su código (D89). */
export type PurchaseServerField = "date" | "unit";

/** El campo donde va el mensaje de la base, o null si va como aviso flotante. */
export function purchaseErrorField(code: string): PurchaseServerField | null {
  if (code === "invalid_date") return "date";
  if (code === "invalid_unit") return "unit";
  return null;
}

/** D128: el tope del factor (el de `inventory_items_purchase_factor_range`). */
export const PURCHASE_FACTOR_MAX = 100000;

/**
 * D128: lo que se guarda de la unidad de compra de un insumo, o el campo que
 * no sirve: sin unidad de compra, las dos en null; con ella, un factor mayor
 * que 0 (hasta el tope) y una unidad distinta de la del insumo. La base
 * repite la regla (`inventory_items_purchase_unit_check`).
 */
export function purchaseUnitPayload(
  unit: string,
  purchaseUnit: string,
  factorText: string
):
  | { ok: true; purchase_unit: string | null; purchase_factor: number | null }
  | { ok: false; field: "purchase_unit" | "purchase_factor" } {
  const pack = purchaseUnit.trim();
  if (!pack) return { ok: true, purchase_unit: null, purchase_factor: null };
  if (pack === unit) return { ok: false, field: "purchase_unit" };
  const factor = Number(factorText.replace(",", "."));
  if (!Number.isFinite(factor) || factor <= 0 || factor > PURCHASE_FACTOR_MAX)
    return { ok: false, field: "purchase_factor" };
  return { ok: true, purchase_unit: pack, purchase_factor: factor };
}
