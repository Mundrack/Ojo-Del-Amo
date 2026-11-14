import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import { parseModuleSwitches } from "@/lib/modules-pure";
import {
  DEFAULT_DELIVERY_TEMPLATE,
  dispatchState,
  type DispatchContext,
  type DispatchDriver,
  type DispatchState,
} from "@/lib/dispatch-pure";

/**
 * El despacho para la página de órdenes (H17, solo servidor). `enabled`
 * dice si `module_envios` está encendido, para todos: con él, un domicilio
 * sale a «En camino» solo con el panel de envío y la tarjeta del personal ya
 * no ofrece el botón de cocina (D118; la base tampoco lo deja por la API).
 * `context` (los motorizados, también los desactivados, para nombrar a quien
 * ya llevó un pedido, y la plantilla del mensaje) es solo del dueño:
 * `dispatch_order` valida `is_admin()`; si su lectura falla, `degraded` (la
 * tarjeta le muestra el error de carga, no el aviso del personal). Si la
 * lectura del interruptor falla, apagado: la tarjeta sigue como antes y la
 * base vuelve a decidir.
 */
export async function loadDispatchState(admin: boolean): Promise<DispatchState> {
  const supabase = await createClient();
  const switches = await supabase.rpc("get_module_switches");
  const payload = switches.data as { ok?: boolean; data?: unknown } | null;
  const enabled = !switches.error && parseModuleSwitches(payload?.data).module_envios;
  if (!enabled) return dispatchState(false, admin, null);
  return dispatchState(true, admin, admin ? await loadDispatchContext(supabase) : null);
}

/** Los motorizados y la plantilla del panel de envío (el dueño); null si la lectura falla. */
async function loadDispatchContext(
  supabase: Awaited<ReturnType<typeof createClient>>
): Promise<DispatchContext | null> {
  const [drivers, template] = await Promise.all([
    supabase.from("delivery_drivers").select("id, alias, phone, active").order("alias"),
    supabase
      .from("app_settings")
      .select("value")
      .eq("key", "delivery_message_template")
      .maybeSingle(),
  ]);
  if (drivers.error) {
    logError("ordenes.motorizados", drivers.error);
    return null;
  }
  const value = template.data?.value;
  return {
    drivers: (drivers.data ?? []) as DispatchDriver[],
    template: typeof value === "string" ? value : DEFAULT_DELIVERY_TEMPLATE,
  };
}

/** Configuración → Envíos (H31b): todos los motorizados, activos o no, por alias. */
export async function loadDrivers(
  scope: string
): Promise<{ drivers: DispatchDriver[]; degraded: boolean }> {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("delivery_drivers")
    .select("id, alias, phone, active")
    .order("alias");
  if (error) logError(scope, error);
  return { drivers: (data ?? []) as DispatchDriver[], degraded: !!error };
}
