import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import type { ProfileDishOption, ProfileRow } from "@/lib/marketing-profile-pure";

export interface MarketingProfileRead {
  /** La fila guardada, o null si el dueño todavía no llenó el perfil. */
  row: ProfileRow | null;
  dishes: ProfileDishOption[];
  /** true si una lectura falló: el formulario vacío NO es el perfil real (regla C11). */
  degraded: boolean;
}

/**
 * El perfil de marca y los platos de la carta sin archivar, para elegir los
 * insignia (F-344, D87; solo servidor). `marketing_profile` solo la lee el
 * dueño (RLS). Nunca lanza: si una lectura falla se anota y la página avisa.
 */
export async function loadMarketingProfile(): Promise<MarketingProfileRead> {
  const supabase = await createClient();
  const [profile, dishes] = await Promise.all([
    supabase
      .from("marketing_profile")
      .select(
        "voice, audience, niche, pillars, never_say, goals, active_networks, signature_dishes, team"
      )
      .maybeSingle(),
    supabase.from("menu_items").select("id, name").is("archived_at", null).order("name"),
  ]);
  if (profile.error) logError("configuracion.marketing.perfil", profile.error);
  if (dishes.error) logError("configuracion.marketing.platos", dishes.error);
  return {
    row: profile.data ?? null,
    dishes: dishes.data ?? [],
    degraded: !!profile.error || !!dishes.error,
  };
}
