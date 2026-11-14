import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { Json } from "@/lib/database.types";
import type { ServiceResult } from "@/lib/services/settings";
import type { RpcResult } from "@/lib/types";

/**
 * Anual y salidas (G13): cada acción es una RPC que valida en la base el
 * módulo, el permiso, el acuerdo de confidencialidad, los cuatro ojos y las
 * reglas de la ley.
 */
async function call(fn: string, args: Record<string, Json>): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc(fn as "save_employee", args as never);
  return { result: (data as RpcResult | null) ?? null, error };
}

/** Registra (o corrige en borrador) la salida de una persona y calcula su liquidación. */
export const saveTermination = (p: Json) => call("save_termination", { p });
/** «¿Cuánto costaría?»: la liquidación sin guardar nada. */
export const simulateTermination = (p: Json) => call("simulate_termination", { p });
/** Recalcula una liquidación en borrador (por ejemplo, tras cerrar la nómina del mes). */
export const calculateTermination = (id: string) =>
  call("calculate_termination", { p: { termination_id: id } });
/** Otro ingreso o un descuento a mano, con su nota. */
export const saveTerminationLine = (p: Json) => call("save_termination_line", { p });
/** Quita una línea a mano. */
export const deleteTerminationLine = (id: string) =>
  call("delete_termination_line", { p_id: id });
/** Revisar, aprobar, pagar o devolver una liquidación. */
export const advanceTermination = (p: Json) => call("advance_termination", { p });
/** Cancela una salida (la ficha vuelve a como estaba). */
export const cancelTermination = (p: Json) => call("cancel_termination", { p });
/** Vacaciones al día hasta una fecha (lo de antes del sistema). */
export const saveVacationSettlement = (p: Json) =>
  call("save_vacation_settlement", { p });
/** Abre las utilidades de un RUC y un ejercicio y las calcula. */
export const createProfitSharingRun = (p: Json) =>
  call("create_profit_sharing_run", { p });
/** Recalcula las utilidades (con otra base o fuente, si se pasan). */
export const calculateProfitSharing = (p: Json) =>
  call("calculate_profit_sharing", { p });
/** Revisar, aprobar, pagar o devolver las utilidades. */
export const advanceProfitSharingRun = (p: Json) =>
  call("advance_profit_sharing_run", { p });
/** Borra unas utilidades en borrador. */
export const deleteProfitSharingRun = (id: string) =>
  call("delete_profit_sharing_run", { p_id: id });
