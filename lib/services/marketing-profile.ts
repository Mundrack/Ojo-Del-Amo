import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { ProfilePayload } from "@/lib/marketing-profile-pure";
import type { ServiceResult } from "@/lib/services/settings";
import {
  strongRpc,
  withStrongAuth,
  type StrongActionResult,
  type StrongCredentials,
} from "@/lib/services/strong-auth";
import type { RpcResult } from "@/lib/types";

/**
 * El perfil de marca desde Configuración → Marketing (F-344, D87). La base
 * valida todo y, si algo cambió, responde `reauth_required`: el formulario
 * abre entonces el cuadro y guarda con `updateMarketingProfileStrong`. Quien
 * llama muestra el `message` de la base tal cual.
 */
export async function updateMarketingProfile(p: ProfilePayload): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("update_marketing_profile", { p });
  return { result: (data as RpcResult | null) ?? null, error };
}

/** El mismo guardado con la reautenticación fuerte y el motivo (lo exige la base). */
export async function updateMarketingProfileStrong(
  p: ProfilePayload,
  reason: string,
  credentials: StrongCredentials
): Promise<StrongActionResult> {
  return withStrongAuth(credentials, (client) =>
    strongRpc(client, "update_marketing_profile", { p: { ...p, reason } })
  );
}
