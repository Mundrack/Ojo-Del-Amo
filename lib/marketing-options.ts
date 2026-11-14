import { createClient } from "@/lib/supabase/server";
import { rowsOrDegraded, type RowsResult } from "@/lib/query-result";
import { fetchCustomerInsights } from "@/lib/marketing";
import { personOption } from "@/lib/marketing-pure";

/**
 * Las opciones de los filtros de Marketing que no son una lista fija (mapa
 * por sectores, 2026-10-15): platos, personas con consentimiento y sectores.
 * Cada pestaña muestra como campo lo que filtra sus cifras, para que nada
 * filtre sin verse. Nunca lanzan: si la consulta falla, lista vacía con
 * `degraded`, y la barra conserva lo elegido («Plato elegido»…). Solo
 * servidor.
 */
type Option = { value: string; label: string };

/** Los platos de la carta, también los que ya no se venden (pueden tener ventas en el rango). */
export async function fetchMenuItemOptions(): Promise<RowsResult<Option>> {
  const supabase = await createClient();
  const res = await supabase.from("menu_items").select("id, name").order("name");
  const rows = rowsOrDegraded("marketing.opciones.platos", res);
  return {
    rows: rows.rows.map((i) => ({ value: i.id, label: i.name })),
    degraded: rows.degraded,
  };
}

/**
 * Las personas con el consentimiento de cliente frecuente vigente que
 * pidieron en el rango (H19, `mkt_customer_insights`). Solo se llama con el
 * programa encendido.
 */
export async function fetchPersonOptions(
  from: string,
  to: string
): Promise<RowsResult<Option>> {
  const res = await fetchCustomerInsights({ from, to });
  return { rows: res.data.map(personOption), degraded: res.degraded };
}

/** Los sectores de entrega (las parroquias del DMQ, H15a), por nombre. */
export async function fetchZoneOptions(): Promise<RowsResult<Option>> {
  const supabase = await createClient();
  const res = await supabase.from("delivery_zones").select("id, name").order("name");
  const rows = rowsOrDegraded("marketing.opciones.sectores", res);
  return {
    rows: rows.rows.map((z) => ({ value: z.id, label: z.name })),
    degraded: rows.degraded,
  };
}
