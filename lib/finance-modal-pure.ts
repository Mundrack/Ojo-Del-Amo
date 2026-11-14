/**
 * Cuentas de los modales de Finanzas (H31a), sin Supabase ni React. Los
 * pedidos y las compras llegan ya agregados por `finance_range_breakdown` y
 * `finance_day_detail` (misma definición que `daily_points`: pedidos no
 * cancelados por fecha de Ecuador y compras del restaurante). Aquí solo se
 * reparten los gastos recurrentes día por día con `amountOnDay` y se arma el
 * neto. El hogar nunca entra (ETI-07): el servicio trae solo el restaurante.
 */
import { amountOnDay, type ExpenseTerms } from "@/lib/finance-pure";
import { dateKeysBetween } from "@/lib/finance-periods-pure";

export type FinanceMetric = "revenue" | "expenses" | "net";
export type GroupBy = "type" | "payment";

/** Gasto recurrente del restaurante con las columnas que usan los modales. */
export interface RecurringExpense extends ExpenseTerms {
  id: string;
  name: string;
}

/** Un grupo de pedidos (por tipo o por forma de pago) con su cantidad y su total. */
export interface OrderGroup {
  key: string;
  orders: number;
  total: number;
}

export interface RangeBreakdown {
  revenue: number;
  orders: number;
  byType: OrderGroup[];
  byPayment: OrderGroup[];
  stock: number;
  purchases: number;
}

/** Pedido del día tal como lo devuelve la RPC: sin contacto, factura ni alergias. */
export interface DayOrder {
  id: string;
  created_at: string;
  customer_name: string;
  table_number: number | null;
  order_type: string;
  payment_status: string;
  payment_method: string | null;
  status: string;
  total: number;
}

export interface DayPurchase {
  id: string;
  item_name: string;
  quantity: number;
  unit: string;
  total: number;
}

export interface DayDetail {
  orders: DayOrder[];
  purchases: DayPurchase[];
}

export interface DayGroup {
  key: string;
  orders: DayOrder[];
  total: number;
}

export interface ExpenseShare {
  expense: RecurringExpense;
  amount: number;
}

export interface RecurringTotals {
  total: number;
  /** Gastos que aportan algo en el rango, del mayor al menor. */
  items: ExpenseShare[];
}

export interface ModalTotals {
  revenue: number;
  stock: number;
  recurring: number;
  expenses: number;
  net: number;
}

/** Forma de pago de un pedido que todavía no la tiene. */
const UNSET_PAYMENT = "pendiente";
/** Por debajo de medio centavo un gasto no se lista (sí suma al total). */
const MIN_VISIBLE_AMOUNT = 0.005;
const PCT = 100;

type Raw = Record<string, unknown>;
const isRaw = (v: unknown): v is Raw => typeof v === "object" && v !== null;
const rows = (v: unknown): Raw[] => (Array.isArray(v) ? v.filter(isRaw) : []);
const num = (v: unknown): number => {
  const n = Number(v ?? 0);
  return Number.isFinite(n) ? n : 0;
};
const text = (v: unknown): string => (v == null ? "" : String(v));
const groups = (v: unknown): OrderGroup[] =>
  rows(v).map((g) => ({ key: text(g.key), orders: num(g.orders), total: num(g.total) }));

/** Respuesta de `finance_range_breakdown`, o `null` si no es un `{ok:true}` válido. */
export function parseRangeBreakdown(raw: unknown): RangeBreakdown | null {
  if (!isRaw(raw) || raw.ok !== true) return null;
  return {
    revenue: num(raw.revenue),
    orders: num(raw.orders),
    byType: groups(raw.by_type),
    byPayment: groups(raw.by_payment),
    stock: num(raw.stock),
    purchases: num(raw.purchases),
  };
}

/** Respuesta de `finance_day_detail`, o `null` si no es un `{ok:true}` válido. */
export function parseDayDetail(raw: unknown): DayDetail | null {
  if (!isRaw(raw) || raw.ok !== true) return null;
  return {
    orders: rows(raw.orders).map((o) => ({
      id: text(o.id),
      created_at: text(o.created_at),
      customer_name: text(o.customer_name),
      table_number: o.table_number == null ? null : num(o.table_number),
      order_type: text(o.order_type),
      payment_status: text(o.payment_status),
      payment_method: o.payment_method == null ? null : text(o.payment_method),
      status: text(o.status),
      total: num(o.total),
    })),
    purchases: rows(raw.purchases).map((p) => ({
      id: text(p.id),
      item_name: text(p.item_name),
      quantity: num(p.quantity),
      unit: text(p.unit),
      total: num(p.total),
    })),
  };
}

/** Gastos recurrentes aplicados día por día entre dos fechas (ambas incluidas). */
export function recurringBetween(
  expenses: RecurringExpense[],
  fromKey: string,
  toKey: string
): RecurringTotals {
  const keys = dateKeysBetween(fromKey, toKey);
  let total = 0;
  const items: ExpenseShare[] = [];
  for (const expense of expenses) {
    let amount = 0;
    for (const key of keys) {
      const day = amountOnDay(expense, key);
      amount += day;
      total += day;
    }
    if (amount > MIN_VISIBLE_AMOUNT) items.push({ expense, amount });
  }
  items.sort((a, b) => b.amount - a.amount);
  return { total, items };
}

/** Neto del modal: ingresos − (compras de stock + gastos recurrentes). */
export function modalTotals(
  revenue: number,
  stock: number,
  recurring: number
): ModalTotals {
  const expenses = stock + recurring;
  return { revenue, stock, recurring, expenses, net: revenue - expenses };
}

/** Pedidos del día agrupados por tipo o por forma de pago, del grupo mayor al menor. */
export function groupDayOrders(orders: DayOrder[], by: GroupBy): DayGroup[] {
  const map = new Map<string, DayOrder[]>();
  for (const o of orders) {
    const key = by === "type" ? o.order_type : (o.payment_method ?? UNSET_PAYMENT);
    map.set(key, [...(map.get(key) ?? []), o]);
  }
  return Array.from(map, ([key, list]) => ({
    key,
    orders: list,
    total: sumTotals(list),
  })).sort((a, b) => b.total - a.total);
}

/** Porcentaje de `part` sobre `whole` (0 si no hay base). */
export function sharePct(part: number, whole: number): number {
  return whole > 0 ? (part / whole) * PCT : 0;
}

/** Suma de la columna `total` de una lista (pedidos o compras). */
export function sumTotals(list: { total: number }[]): number {
  return list.reduce((s, row) => s + row.total, 0);
}
