import type { Json } from "@/lib/database.types";
import { callRpc } from "@/lib/services/rpc";

/**
 * Contabilidad (G16a y G16b, docs/36): cada cambio es una RPC que valida en
 * la base el permiso para todo el negocio, el módulo, el acuerdo de
 * confidencialidad y las reglas de la partida doble (cuadrar, mes abierto,
 * cuatro ojos). Lo automático nace en borrador: generar y simular no
 * aprueban nada.
 */

/** La fecha de inicio de los libros, el método de inventario y el plan validado (el dueño). */
export const saveAccountingSettings = (p: Json) => callRpc("acct_save_settings", { p });
/** Crear o cambiar una cuenta del plan. */
export const saveLedgerAccount = (p: Json) => callRpc("acct_save_account", { p });
/** La cuenta de un rol del sistema. */
export const setRoleAccount = (p: Json) => callRpc("acct_set_role_account", { p });
/** Un asiento manual (o el de apertura) en borrador. */
export const saveManualEntry = (p: Json) => callRpc("acct_save_manual_entry", { p });
/** Borrar un borrador manual. */
export const deleteDraftEntry = (id: string) =>
  callRpc("acct_delete_draft", { p_id: id });
/** Aprobar uno o varios asientos (devuelve los aprobados y los rechazados con su motivo). */
export const approveEntries = (ids: string[]) =>
  callRpc("acct_approve_entries", { p: { ids } });
/** Revertir un asiento manual aprobado (otra persona aprueba la reversión). */
export const reverseEntry = (p: Json) => callRpc("acct_reverse_entry", { p });
/** Cerrar o reabrir un mes. */
export const setPeriodStatus = (p: Json) => callRpc("acct_set_period_status", { p });
/** Generar los borradores automáticos de un rango (G16b), una tanda; `after` es el cursor de la anterior. */
export const generateEntries = (from: string, to: string, after: string | null = null) =>
  callRpc("acct_generate", { p: { from, to, after } });
/** Simular un rango sin escribir nada (G16b). */
export const previewEntries = (from: string, to: string) =>
  callRpc("acct_preview", { p: { from, to } });
/** A qué cuenta va un gasto fijo, un movimiento de caja o una compra (G16b). */
export const classifySource = (p: Json) => callRpc("acct_classify_source", { p });
/** El borrador del cierre del ejercicio (G16b). */
export const closeYear = (p: Json) => callRpc("acct_close_year", { p });
