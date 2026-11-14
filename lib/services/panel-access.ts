import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { PanelAccess } from "@/lib/panel-sections-pure";

/**
 * Acceso en vivo (G03b), desde el navegador: preguntar a la base qué puede
 * hacer la sesión y escuchar la señal que avisa cuando eso cambia. La base
 * decide; esto solo pregunta y escucha.
 */

/** Cuánto espera el canal a que la base confirme la suscripción antes de darla por fallida. */
const SUBSCRIPTION_WAIT_MS = 8_000;

/** Lo que responde `my_permissions` visto desde el navegador. */
export type PermissionsReply =
  | { kind: "ok"; access: PanelAccess; nextChangeAt: string | null }
  /** Sin sesión válida (cuenta suspendida o cerrada). */
  | { kind: "forbidden" }
  /** Fallo de red o de la base: no se cambia nada (fallo ≠ vacío). */
  | { kind: "failed" };

/** Pregunta a la base los permisos de la sesión y cuándo cambian por reloj. */
export async function fetchMyPermissions(): Promise<PermissionsReply> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("my_permissions");
  const r = data as {
    ok?: boolean;
    error?: string;
    admin?: boolean;
    permissions?: string[];
    next_change_at?: string | null;
  } | null;
  if (error) return { kind: "failed" };
  if (!r?.ok)
    return r?.error === "forbidden" ? { kind: "forbidden" } : { kind: "failed" };
  return {
    kind: "ok",
    access: { admin: r.admin === true, permissions: r.permissions ?? [] },
    nextChangeAt: r.next_change_at ?? null,
  };
}

/**
 * Escucha por Realtime la señal de acceso de la persona (`panel_access_signals`,
 * solo su fila por RLS). `onSignal` corre con cada cambio. `onConnected(true)`
 * llega solo cuando la base confirmó la suscripción (no basta con que el
 * canal haya entrado); `onConnected(false)` si falló o se agotó la espera,
 * para que quien escucha ponga un sondeo de respaldo y vuelva a intentar.
 * `attempt` distingue cada intento (cada uno abre su propio canal). Devuelve
 * cómo dejar de escuchar.
 */
export async function watchAccessSignal(
  userId: string,
  attempt: number,
  onSignal: () => void,
  onConnected: (connected: boolean) => void
): Promise<() => void> {
  const supabase = await loadBrowserClient();
  const channel = supabase
    .channel(`panel-access-${userId}-${attempt}`, {
      config: { postgres_changes_options: { wait: true, timeout: SUBSCRIPTION_WAIT_MS } },
    })
    .on(
      "postgres_changes",
      {
        event: "*",
        schema: "public",
        table: "panel_access_signals",
        filter: `user_id=eq.${userId}`,
      },
      onSignal
    )
    .subscribe((status) => {
      if (status === "SUBSCRIBED") onConnected(true);
      else if (status === "CHANNEL_ERROR" || status === "TIMED_OUT") onConnected(false);
    });
  return () => void supabase.removeChannel(channel);
}
