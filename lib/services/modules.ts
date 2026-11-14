import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { ModuleKey } from "@/lib/modules-pure";
import type { RpcResult } from "@/lib/types";
import {
  strongRpc,
  withStrongAuth,
  type StrongCredentials,
} from "@/lib/services/strong-auth";

/**
 * Enciende o apaga un módulo desde el panel (H14): `set_module_switch`, solo
 * admin por dentro. La lectura de la web pública está en `module-switches.ts`,
 * para que no cargue la reautenticación fuerte (W6, D107).
 */
export async function setModuleSwitch(
  key: ModuleKey,
  enabled: boolean
): Promise<{ result: RpcResult | null; error: unknown }> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("set_module_switch", {
    p_key: key,
    p_enabled: enabled,
  });
  return { result: (data as RpcResult | null) ?? null, error };
}

/**
 * Lo mismo con la reautenticación fuerte y el motivo: apagar Facturación con
 * un emisor en producción lo pide (F-161, S15; la base responde
 * `reauth_required`).
 */
export const setModuleSwitchStrong = (
  key: ModuleKey,
  enabled: boolean,
  reason: string,
  c: StrongCredentials
) =>
  withStrongAuth(c, (client) =>
    strongRpc(client, "set_module_switch", {
      p_key: key,
      p_enabled: enabled,
      p_reason: reason,
    })
  );
