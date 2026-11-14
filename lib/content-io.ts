import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import { ioEntries, type IoEntry } from "@/lib/content-io-pure";

/**
 * Las corridas de Claude anotadas a una semana que tienen la copia de lo que
 * se mandó y lo que volvió (D85; F-343; solo servidor): `ai_runs` de la
 * semana y su fila en `ai_run_io`, sin el contenido (se lee al abrir cada
 * una, `loadRunIoCopy`). La RLS deja leerla solo al dueño y mientras no
 * vence. Nunca lanza: si la lectura falla (la web publicada antes que su
 * migración, o un error pasajero), se registra y la página carga sin ellas.
 */
export async function loadRunIo(weekStart: string): Promise<IoEntry[]> {
  try {
    const supabase = await createClient();
    const runs = await supabase
      .from("ai_runs")
      .select("id, step, model, status, cost_usd, created_at")
      .eq("week_start", weekStart)
      .eq("provider", "anthropic");
    if (runs.error) throw runs.error;
    const ids = (runs.data ?? []).map((r) => r.id);
    if (ids.length === 0) return [];
    const copies = await supabase
      .from("ai_run_io")
      .select("run_id, expires_at")
      .in("run_id", ids);
    if (copies.error) throw copies.error;
    return ioEntries(runs.data ?? [], copies.data ?? []);
  } catch (err) {
    logError("marketing.contenido.io", err);
    return [];
  }
}
