import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import type { SourceRun } from "@/lib/competition-pure";

/**
 * Las corridas del recolector de fuentes oficiales (H24, solo servidor):
 * la última por red, para Marketing → Competencia. RLS: solo el dueño. Un
 * fallo deja la lista vacía y queda en el log (regla C11).
 */
/** Con dos redes, las últimas 20 corridas alcanzan para encontrar la última de cada una. */
const LOOKBACK = 20;

/** La última corrida por red (YouTube, Instagram). */
export async function fetchSourceRuns(): Promise<SourceRun[]> {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("source_runs")
    .select(
      "id, platform, status, competitors, fetched, inserted, updated, note, triggered_by, started_at"
    )
    .order("started_at", { ascending: false })
    .limit(LOOKBACK);
  if (error) logError("marketing.fuentes", error);
  const latest = new Map<string, SourceRun>();
  for (const row of (data ?? []) as SourceRun[]) {
    if (!latest.has(row.platform)) latest.set(row.platform, row);
  }
  return [...latest.values()];
}
