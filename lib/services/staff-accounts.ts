import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { StaffAccountAction, StaffAccountResult } from "@/lib/staff-pure";

/** HTTP de la función que no está publicada en este proyecto de Supabase. */
const NOT_FOUND = 404;

/**
 * Llama a la Edge Function `staff-accounts` (G04) con la sesión del panel.
 * La función valida el permiso en la base antes de tocar Auth; aquí solo se
 * traduce su respuesta a `{ok, error, message}`, sin reescribir el mensaje.
 */
export async function staffAccount(
  action: StaffAccountAction,
  payload: Record<string, unknown>
): Promise<StaffAccountResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.functions.invoke("staff-accounts", {
    body: { action, payload },
  });
  if (!error)
    return (data as StaffAccountResult | null) ?? { ok: false, error: "server_error" };
  const response = (error as { context?: Response }).context;
  if (response?.status === NOT_FOUND) return { ok: false, error: "not_deployed" };
  const body = (await response?.json().catch(() => null)) as StaffAccountResult | null;
  return body ?? { ok: false, error: "network" };
}

/** Corregir nombre, cédula o teléfono de una ficha (RPC con staff.manage). */
export async function saveStaffMember(p: {
  id: string;
  full_name: string;
  cedula: string;
  phone: string | null;
}): Promise<StaffAccountResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("save_staff_member", { p });
  if (error) return { ok: false, error: "network" };
  return (data as StaffAccountResult | null) ?? { ok: false, error: "server_error" };
}
