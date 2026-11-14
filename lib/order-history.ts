import { createClient } from "@/lib/supabase/server";
import {
  applyOrdersCursor,
  applyOrdersFilter,
  ORDERS_PAGE_SIZE,
  toOrdersPage,
  type OrdersCursor,
} from "@/lib/admin-orders-pure";
import {
  HISTORY_FIELDS,
  historyDateBounds,
  type HistoryOrder,
  type OrderHistoryFilters,
} from "@/lib/order-history-pure";
import { parseOrderBranches, type OrderBranches } from "@/lib/order-branches-pure";
import { rowsOrDegraded, type RowsResult } from "@/lib/query-result";

/**
 * Lectura de Gerencia → Órdenes (2.3, solo servidor): una página del
 * historial con los filtros ya validados, de la vista `order_history` (B6.6:
 * solo las columnas de la lista, con los platos). La base decide qué pedidos
 * ve cada quien: el dueño todos; quien tiene `orders.history`, los de su
 * sucursal; sin ese permiso, ninguno (y la pestaña no se le abre). Un fallo
 * deja `degraded` (regla C11).
 */
const HISTORY_SELECT = `${HISTORY_FIELDS.join(", ")}, items`;

export interface OrderHistoryPage extends RowsResult<HistoryOrder> {
  /** Desde dónde siguen las más antiguas si hay otra página; si no, null. */
  nextCursor: OrdersCursor | null;
}

/**
 * Una página del historial, de la orden más nueva a la más vieja (por hora y,
 * si empatan, por id: el cursor no salta ninguna en el borde de una página).
 */
export async function loadOrderHistory(
  filters: OrderHistoryFilters
): Promise<OrderHistoryPage> {
  const supabase = await createClient();
  let query = applyOrdersFilter(
    supabase.from("order_history").select(HISTORY_SELECT),
    filters.status
  );
  const bounds = historyDateBounds(filters.from, filters.to);
  if (bounds.gte) query = query.gte("created_at", bounds.gte);
  if (bounds.lt) query = query.lt("created_at", bounds.lt);
  if (filters.type) query = query.eq("order_type", filters.type);
  if (filters.customer) query = query.ilike("customer_name", `%${filters.customer}%`);
  if (filters.branch) query = query.eq("branch_id", filters.branch);
  const result = await applyOrdersCursor(query, filters.before)
    .order("created_at", { ascending: false })
    .order("id", { ascending: false })
    .limit(ORDERS_PAGE_SIZE + 1);
  const page = rowsOrDegraded<HistoryOrder>("gerencia.ordenes", {
    data: result.data as HistoryOrder[] | null,
    error: result.error,
  });
  return { ...page, ...toOrdersPage(page.rows) };
}

/**
 * D116: las sucursales del historial (`my_order_branches`, su lista
 * `history`: las mismas que deja leer la vista `order_history`), para
 * mostrar y filtrar la sucursal cuando son dos o más. Vacía si la base no
 * respondió: la lista sigue sin la sucursal.
 */
export async function loadHistoryBranches(): Promise<OrderBranches["history"]> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("my_order_branches");
  return (error ? null : parseOrderBranches(data)?.history) ?? [];
}
