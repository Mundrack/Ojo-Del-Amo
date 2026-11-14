import {
  formatOrdersCursor,
  parseOrdersCursor,
  parseOrdersFilter,
  type OrdersCursor,
  type OrdersFilter,
} from "@/lib/admin-orders-pure";
import type {
  OrderItem,
  OrderStatus,
  OrderType,
  PaymentMethod,
  PaymentStatus,
} from "@/lib/types";
import { ORDER_TYPES } from "@/lib/types";
import { ecuadorLocalToUTC } from "@/lib/utils";
import { parseDateKey, parseUuid } from "@/lib/validation";
import { DAY_MS } from "@/lib/time-pure";

/**
 * Gerencia → Órdenes (2.3): el historial completo de los pedidos, con filtros
 * en la dirección y de 50 en 50 por `created_at` (y el id, si empatan), como
 * Órdenes (H33). Lo abre quien tiene `orders.history` (el dueño y
 * Contabilidad); la base vuelve a decidir qué filas ve cada uno. Desde B6.6
 * (Q-B6.7) lo lee de la vista `order_history`, que solo trae estas columnas
 * (sin teléfono, dirección, factura ni comprobante): con `orders.history` ya
 * no se lee la fila entera de un pedido viejo, y su tarjeta en Órdenes la
 * abre solo el dueño. Puro: lo usan la página, el formulario de filtros y las
 * pruebas.
 */

/** Ruta de la pestaña. */
export const ORDER_HISTORY_PATH = "/admin/gerencia/ordenes";

/** Largo máximo del nombre que se busca (el de la base es 120; con 60 basta para buscar). */
export const HISTORY_CUSTOMER_MAX = 60;

/** Lo que el buscador del nombre no deja pasar: comodines de LIKE y de PostgREST. */
const LIKE_WILDCARDS = /[%_*\\]/g;
const SPACES = /\s+/g;

/** Filtros de la dirección, ya validados (regla S11): lo que no sirve queda en null. */
export interface OrderHistoryFilters {
  /** Primer día, `AAAA-MM-DD` de Quito. */
  from: string | null;
  /** Último día, incluido. */
  to: string | null;
  status: OrdersFilter;
  type: OrderType | null;
  /** Parte del nombre del cliente, sin comodines. */
  customer: string | null;
  /** D116: la sucursal (`sucursal`, un uuid); sin ella, todas las que ve. */
  branch?: string | null;
  /** Cursor: la hora y el id de la última orden de la página anterior. */
  before: OrdersCursor | null;
}

/** Una fila del historial: lo que se lista (la pantalla no lista datos de contacto). */
export interface HistoryOrder {
  id: string;
  created_at: string;
  customer_name: string;
  order_type: OrderType;
  status: OrderStatus;
  payment_status: PaymentStatus | null;
  payment_method: PaymentMethod | null;
  total: number;
  reservation_at: string | null;
  people_count: number | null;
  table_number: number | null;
  /** B6.6 (R1): se cerró como «No retirado» (pagado y nunca retirado). */
  not_picked_up_at: string | null;
  /** D116: la sucursal del pedido (la vista la trae desde 20261104110000). */
  branch_id?: string | null;
  branch_name?: string | null;
  items?: Pick<OrderItem, "name" | "variant_label" | "quantity" | "modifiers_label">[];
}

/** Columnas que pide el historial: las de la vista `order_history`, sin `items`. */
export const HISTORY_FIELDS = [
  "id",
  "created_at",
  "customer_name",
  "order_type",
  "status",
  "payment_status",
  "payment_method",
  "total",
  "reservation_at",
  "people_count",
  "table_number",
  "not_picked_up_at",
  "branch_id",
  "branch_name",
] as const satisfies readonly (keyof HistoryOrder)[];

/** El tipo pedido, o null (todos) si no es uno de los cuatro. */
export function parseHistoryType(value: string | null | undefined): OrderType | null {
  return (ORDER_TYPES as readonly string[]).includes(value ?? "")
    ? (value as OrderType)
    : null;
}

/**
 * La parte del nombre que se busca: sin espacios de más, sin comodines (`%`,
 * `_`, `*`, `\`) y como mucho `HISTORY_CUSTOMER_MAX` caracteres; vacía, null.
 */
export function parseCustomerQuery(value: string | null | undefined): string | null {
  const clean = (value ?? "").replace(LIKE_WILDCARDS, " ").replace(SPACES, " ").trim();
  return clean ? clean.slice(0, HISTORY_CUSTOMER_MAX).trim() : null;
}

/**
 * Los filtros de la dirección (`desde`, `hasta`, `estado`, `tipo`, `cliente`,
 * `sucursal` y `antes`). Un valor raro se ignora; un rango al revés (desde después de
 * hasta) se ignora entero.
 */
export function parseOrderHistoryFilters(
  params: Record<string, string | string[] | undefined>
): OrderHistoryFilters {
  const one = (key: string) => {
    const v = params[key];
    return typeof v === "string" ? v : null;
  };
  let from = parseDateKey(one("desde"));
  let to = parseDateKey(one("hasta"));
  if (from && to && from > to) {
    from = null;
    to = null;
  }
  const branch = parseUuid(one("sucursal") ?? "");
  return {
    from,
    to,
    status: parseOrdersFilter(one("estado"), "todas"),
    type: parseHistoryType(one("tipo")),
    customer: parseCustomerQuery(one("cliente")),
    ...(branch ? { branch } : {}),
    before: parseOrdersCursor(one("antes")),
  };
}

/** El día siguiente a `AAAA-MM-DD` (calendario, sin horas). */
function nextDayKey(key: string): string {
  const [y, m, d] = key.split("-").map(Number);
  return new Date(Date.UTC(y, m - 1, d) + DAY_MS).toISOString().slice(0, 10);
}

/**
 * Los límites del rango en instantes: desde las 00:00 de Quito del primer día
 * (incluido) hasta las 00:00 del día siguiente al último (excluido), como
 * cuentan las funciones de la base.
 */
export function historyDateBounds(
  from: string | null,
  to: string | null
): { gte: string | null; lt: string | null } {
  return {
    gte: from ? ecuadorLocalToUTC(`${from}T00:00`) : null,
    lt: to ? ecuadorLocalToUTC(`${nextDayKey(to)}T00:00`) : null,
  };
}

/** true si hay algún filtro puesto (para decir «no hay órdenes con estos filtros»). */
export function hasHistoryFilters(f: OrderHistoryFilters): boolean {
  return !!(f.from || f.to || f.type || f.customer || f.branch || f.status !== "todas");
}

/**
 * La dirección del historial con estos filtros (sin los valores por defecto).
 * `before` sirve para la página siguiente; cambiar un filtro vuelve a la
 * primera.
 */
export function historyHref(f: OrderHistoryFilters): string {
  const entries: [string, string | null][] = [
    ["desde", f.from],
    ["hasta", f.to],
    ["estado", f.status === "todas" ? null : f.status],
    ["tipo", f.type],
    ["cliente", f.customer],
    ["sucursal", f.branch ?? null],
    ["antes", f.before ? formatOrdersCursor(f.before) : null],
  ];
  const query = new URLSearchParams(
    entries.filter((e): e is [string, string] => !!e[1])
  ).toString();
  return query ? `${ORDER_HISTORY_PATH}?${query}` : ORDER_HISTORY_PATH;
}

/** «2 × Lomo (Doble) · 1 × Coca-Cola»: el resumen de los platos de una fila. */
export function itemsSummary(items: HistoryOrder["items"]): string {
  return (items ?? [])
    .map((i) => {
      const variant = i.variant_label ? ` (${i.variant_label})` : "";
      const mods = i.modifiers_label ? ` [${i.modifiers_label}]` : "";
      return `${i.quantity} × ${i.name}${variant}${mods}`;
    })
    .join(" · ");
}
