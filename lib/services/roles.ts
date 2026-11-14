import type { Json } from "@/lib/database.types";
import { callRpc } from "@/lib/services/rpc";

/**
 * Gerencia → Roles (G03): las escrituras pasan por RPC que piden
 * `staff.manage`, no dejan dar permisos de más, registran en la bitácora y
 * responden {ok, id} o {ok:false, error, message}.
 */

/** Rol propio nuevo o editado (nombre y permisos). */
export const saveRole = (p: Json) => callRpc("save_role", { p });
/** Borra un rol propio que nadie tiene asignado. */
export const deleteRole = (id: string) => callRpc("delete_role", { p_id: id });
/** Asigna un rol a una cuenta (por correo), con alcance y vigencia. */
export const assignStaffRole = (p: Json) => callRpc("assign_staff_role", { p });
/** Quita una asignación. */
export const revokeStaffRole = (id: string) => callRpc("revoke_staff_role", { p_id: id });
