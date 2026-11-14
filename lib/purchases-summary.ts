import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";

export interface PurchasesSummary {
  /** Todas las compras del restaurante, no solo las que muestra la lista. */
  count: number;
  /** Lo comprado este mes, sumado en la base (`daily_points`). */
  monthTotal: number;
  degraded: boolean;
}

/**
 * Cifras de Gastos → Stock (H33, solo servidor). Antes salían de la lista de
 * las últimas 200 compras: «Total registros» se quedaba en 200 para siempre y
 * «Este mes» dejaba afuera lo que no entraba en la ventana (PERF-06 de
 * docs/11). Ahora se cuentan y se suman en la base (regla B9).
 */
export async function loadPurchasesSummary(
  monthStartKey: string,
  todayKey: string
): Promise<PurchasesSummary> {
  const supabase = await createClient();
  const [count, daily] = await Promise.all([
    supabase
      .from("purchases")
      .select("id", { count: "exact", head: true })
      .eq("scope", "restaurante")
      .is("voided_at", null),
    supabase.rpc("daily_points", { p_from: monthStartKey, p_to: todayKey }),
  ]);
  if (count.error) logError("compras.total", count.error);
  if (daily.error) logError("compras.mes", daily.error);
  return {
    count: count.count ?? 0,
    monthTotal: (daily.data ?? []).reduce((s, d) => s + Number(d.purchases ?? 0), 0),
    degraded: !!count.error || !!daily.error,
  };
}
