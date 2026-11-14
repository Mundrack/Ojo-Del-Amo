/**
 * La cabecera de Panel → Órdenes sin base (D50, F-260): cómo se lee la
 * respuesta de `orders_kpis`. La llamada vive en `lib/admin-orders.ts`; esto
 * se prueba solo (`tests/unit/admin-orders-pure.test.ts`).
 */

/**
 * Las cifras de la cabecera de Órdenes (D50, F-260). Las cuenta la base
 * (`orders_kpis`), en el día calendario de Quito: los conteos, de lo que la
 * lista le deja ver a quien mira; el dinero, como Finanzas y solo para quien
 * ve Finanzas.
 */
export interface OrdersKpis {
  /** Las de la pestaña «Activas». */
  active: number;
  /** Las de la pestaña «Sin pagar». */
  unpaid: number;
  /** Cuántos pedidos se cobraron hoy. */
  paidCountToday: number;
  /** «Ventas de hoy»: la cifra de Finanzas (sin el 10 %); null si quien mira no ve Finanzas. */
  salesToday: number | null;
  /** «Cobrado hoy»: lo que entró hoy, con el 10 % y los anticipos; null si no ve Finanzas. */
  collectedToday: number | null;
  /** La base no respondió o respondió otra cosa: los ceros no son reales (C11). */
  degraded: boolean;
}

/** Lo que se muestra si la base falla: ceros marcados como no reales. */
export const FAILED_ORDERS_KPIS: OrdersKpis = {
  active: 0,
  unpaid: 0,
  paidCountToday: 0,
  salesToday: null,
  collectedToday: null,
  degraded: true,
};

/** Un conteo válido (entero, 0 o más) o null. */
function countOf(value: unknown): number | null {
  return typeof value === "number" && Number.isInteger(value) && value >= 0
    ? value
    : null;
}

/** Un monto válido, null si la base no lo da (sin Finanzas) o undefined si no se puede leer. */
function moneyOf(value: unknown): number | null | undefined {
  if (value === null) return null;
  return typeof value === "number" && Number.isFinite(value) ? value : undefined;
}

/**
 * La respuesta de `orders_kpis` como la usa la página (C5): solo `{ok: true}`
 * con todas sus cifras legibles cuenta; `{ok: false}` (sin permiso) o una
 * forma desconocida dejan `degraded`.
 */
export function parseOrdersKpis(reply: unknown): OrdersKpis {
  if (typeof reply !== "object" || reply === null) return FAILED_ORDERS_KPIS;
  const r = reply as Record<string, unknown>;
  if (r.ok !== true) return FAILED_ORDERS_KPIS;
  const active = countOf(r.active);
  const unpaid = countOf(r.unpaid);
  const paidCountToday = countOf(r.paid_count_today);
  const salesToday = moneyOf(r.sales_today);
  const collectedToday = moneyOf(r.collected_today);
  if (
    active === null ||
    unpaid === null ||
    paidCountToday === null ||
    salesToday === undefined ||
    collectedToday === undefined
  )
    return FAILED_ORDERS_KPIS;
  return { active, unpaid, paidCountToday, salesToday, collectedToday, degraded: false };
}
