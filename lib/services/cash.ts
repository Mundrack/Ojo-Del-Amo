import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { Json } from "@/lib/database.types";
import type { ServiceResult } from "@/lib/services/settings";
import type { RpcResult } from "@/lib/types";

/**
 * Gerencia → Caja (G05): cada acción es una RPC que valida el permiso de
 * caja en la sucursal y responde {ok, …} o {ok:false, error, message}.
 */
async function call(fn: string, args: Record<string, Json>): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc(fn as "open_cash_session", args as never);
  return { result: (data as RpcResult | null) ?? null, error };
}

/** Abre el turno propio en una caja con su fondo inicial. */
export const openCashSession = (p: Json) => call("open_cash_session", { p });
/** Entrada, salida, retiro o devolución de efectivo en el turno propio. */
export const registerCashMovement = (p: Json) => call("register_cash_movement", { p });
/** Autoriza o rechaza un movimiento grande de otra persona. */
export const decideCashMovement = (p: Json) => call("decide_cash_movement", { p });
/** Conteo ciego del turno propio (hasta dos intentos). */
export const submitCashCount = (p: Json) => call("submit_cash_count", { p });
/** Cierre forzado de un turno ajeno que quedó abierto. */
export const closeCashSession = (p: Json) => call("close_cash_session", { p });
/** Revisión de la diferencia de un turno cerrado. */
export const reviewCashSession = (p: Json) => call("review_cash_session", { p });
/** Marca revisada una alerta de caja, con lo que se conversó (G05b). */
export const reviewCashAlert = (p: Json) => call("review_cash_alert", { p });
/** Permiso temporal de caja (G03). */
export const grantTemporaryPermission = (p: Json) =>
  call("grant_temporary_permission", { p });
/** Termina un permiso temporal antes de tiempo. */
export const revokeTemporaryPermission = (id: string) =>
  call("revoke_temporary_permission", { p_id: id });
