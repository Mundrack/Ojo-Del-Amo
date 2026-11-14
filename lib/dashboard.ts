import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import { rowsOrDegraded } from "@/lib/query-result";
import { fetchPointsBetween } from "@/lib/finance";
import type { DayPoint } from "@/lib/finance-periods-pure";
import type { Database } from "@/lib/database.types";
import type { OrderStatus } from "@/lib/types";

/**
 * Lectura del inicio del panel (H31b, solo servidor). Desde D71 las cifras de
 * dinero salen de los mismos puntos por día que Finanzas → Resumen
 * (`fetchPointsBetween`: `daily_points`, sumado en Postgres sin el tope de
 * 1 000 filas, más los gastos prorrateados), así la «Utilidad del mes» es la
 * misma cifra en las dos pantallas. Un fallo cualquiera deja `degraded` y la
 * página avisa que los ceros no son reales (regla C11).
 */

export type RecentOrder = Pick<
  Database["public"]["Tables"]["orders"]["Row"],
  "id" | "customer_name" | "order_type" | "status" | "total" | "created_at"
>;

const ACTIVE_STATUSES: OrderStatus[] = ["nueva", "preparando", "motorizado", "retirada"];
/** Pedidos recientes que muestra el inicio. */
const RECENT_LIMIT = 6;

export interface DashboardData {
  /** Un punto por día del rango, los mismos del Resumen de Finanzas (D71). */
  points: DayPoint[];
  activeCount: number;
  recent: RecentOrder[];
  /** Solo la lista de recientes falló: no se dice «sin pedidos». */
  recentDegraded: boolean;
  degraded: boolean;
}

/** Puntos por día, pedidos activos y los más recientes para el inicio del panel. */
export async function loadDashboard(
  fromKey: string,
  toKey: string
): Promise<DashboardData> {
  const supabase = await createClient();
  const [daily, active, recentResult] = await Promise.all([
    fetchPointsBetween(fromKey, toKey),
    supabase
      .from("orders")
      .select("id", { count: "exact", head: true })
      .in("status", ACTIVE_STATUSES),
    supabase
      .from("orders")
      .select("id, customer_name, order_type, status, total, created_at")
      .order("created_at", { ascending: false })
      .limit(RECENT_LIMIT),
  ]);
  const recent = rowsOrDegraded("panel.recientes", recentResult);
  if (active.error) logError("panel.activas", active.error);
  return {
    points: daily.points,
    activeCount: active.count ?? 0,
    recent: recent.rows,
    recentDegraded: recent.degraded,
    degraded: daily.degraded || recent.degraded || !!active.error,
  };
}
