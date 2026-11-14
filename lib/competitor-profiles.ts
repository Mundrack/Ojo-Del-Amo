import { createClient } from "@/lib/supabase/server";
import { rowsOrDegraded, type RowsResult } from "@/lib/query-result";
import type { CompetitorProfileRow } from "@/lib/competitor-profile-pure";

/**
 * Las fichas de la competencia (D87; solo servidor). `competitor_profiles`
 * solo la lee el dueño (RLS) y se escribe con `save_competitor_profile`.
 * Nunca lanza: si la lectura falla se anota y la página avisa (regla C11).
 */
export async function fetchCompetitorProfiles(): Promise<
  RowsResult<CompetitorProfileRow>
> {
  const supabase = await createClient();
  const res = await supabase
    .from("competitor_profiles")
    .select(
      "competitor_id, sector, cuisine, price_range, typical_price_usd, signature_dishes, delivery_apps, rating, rating_count, rating_source, positioning, notes, observed_on, updated_at"
    )
    .order("observed_on", { ascending: false });
  return rowsOrDegraded("marketing.competencia.fichas", res);
}
