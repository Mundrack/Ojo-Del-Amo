import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { Json } from "@/lib/database.types";
import type { ServiceResult } from "@/lib/services/settings";
import {
  strongRpc,
  withStrongAuth,
  type StrongCredentials,
} from "@/lib/services/strong-auth";
import type { RpcResult } from "@/lib/types";

/**
 * Gerencia → Sucursales (G02): las escrituras pasan por RPC del admin, que
 * validan, registran en la bitácora y responden {ok, id} o
 * {ok:false, error, message}.
 */
async function call(fn: string, args: Record<string, Json>): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc(fn as "save_branch", args as never);
  return { result: (data as RpcResult | null) ?? null, error };
}

/**
 * Entidad legal: régimen y contabilidad de la predeterminada, o una nueva. Si
 * el régimen de una que ya existe cambia, la base responde `reauth_required`
 * (2.5, SA-2: el régimen mueve el IVA de la factura) y se repite con
 * `saveLegalEntityStrong`.
 */
export const saveLegalEntity = (p: Json) => call("save_legal_entity", { p });
/** Lo mismo con la reautenticación fuerte y el motivo (`reason` dentro de `p`). */
export const saveLegalEntityStrong = (p: { [key: string]: Json }, c: StrongCredentials) =>
  withStrongAuth(c, (client) => strongRpc(client, "save_legal_entity", { p }));
/** Un nivel nuevo del árbol («crear nueva opción»). */
export const createOrgUnitKind = (name: string) =>
  call("create_org_unit_kind", { p_name: name });
/** Un nodo del árbol de la cadena. */
export const saveOrgUnit = (p: Json) => call("save_org_unit", { p });
/** Borra un nivel del árbol sin niveles ni sucursales debajo. */
export const deleteOrgUnit = (id: string) => call("delete_org_unit", { p_id: id });
/**
 * Sucursal nueva o editada. Si se mueve a otra entidad legal, la base
 * responde `reauth_required` (B9.1, S15: cambia quién factura) y se repite con
 * `saveBranchStrong`.
 */
export const saveBranch = (p: Json) => call("save_branch", { p });
/** Lo mismo con la reautenticación fuerte y el motivo (`reason` dentro de `p`). */
export const saveBranchStrong = (p: { [key: string]: Json }, c: StrongCredentials) =>
  withStrongAuth(c, (client) => strongRpc(client, "save_branch", { p }));

/**
 * 6.1 (22-oct): el punto de un local en el mapa (vacío lo quita). De ahí
 * sale el local más cercano a un domicilio; la base guarda hasta 6 decimales.
 */
export const setBranchLocation = (branchId: string, lat: string, lng: string) =>
  call("set_branch_location", {
    p: {
      branch_id: branchId,
      lat: lat.trim() === "" ? "" : Number(lat).toFixed(6),
      lng: lng.trim() === "" ? "" : Number(lng).toFixed(6),
    },
  });
/** Caja nueva o editada (nombre y activa/desactivada). */
export const saveCashRegister = (p: Json) => call("save_cash_register", { p });
/** Borra una caja que nunca se usó (nunca la web). */
export const deleteCashRegister = (id: string) =>
  call("delete_cash_register", { p_id: id });
/** Cuelga un nivel del árbol de otro, o lo deja arriba de todo. */
export const moveOrgUnit = (id: string, parentId: string | null) =>
  call("move_org_unit", { p: { id, parent_id: parentId } });
/** Cuelga una sucursal de un nivel, o la deja sin nivel. */
export const moveBranch = (id: string, unitId: string | null) =>
  call("move_branch", { p: { id, org_unit_id: unitId } });
/** Permiso de funcionamiento nuevo o editado. */
export const saveBranchPermit = (p: Json) => call("save_branch_permit", { p });
/** Borra un permiso de funcionamiento. */
export const deleteBranchPermit = (id: string) =>
  call("delete_branch_permit", { p_id: id });
