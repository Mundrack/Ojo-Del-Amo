import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import { sortStaff, type StaffMember } from "@/lib/staff-pure";

const STAFF_SELECT =
  "id, user_id, full_name, cedula, email, phone, status, must_change_password, hired_on, terminated_on";

/**
 * Las fichas del personal (G04). La base deja leerlas a quien administra o
 * restablece cuentas (y a RRHH); un fallo deja `degraded` (regla C11).
 */
export async function loadStaffMembers(): Promise<{
  members: StaffMember[];
  degraded: boolean;
}> {
  const supabase = await createClient();
  const { data, error } = await supabase.from("staff_members").select(STAFF_SELECT);
  if (error) logError("gerencia.personal", error);
  return { members: sortStaff((data ?? []) as StaffMember[]), degraded: !!error };
}

/**
 * ¿Quien está en sesión aceptó el acuerdo de confidencialidad? (sin él, la
 * base no le muestra las fichas del personal; el dueño no lo necesita).
 */
export async function loadHasConfidentiality(): Promise<boolean> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("has_confidentiality");
  if (error) logError("gerencia.confidencialidad", error);
  return data === true;
}

/**
 * La ficha propia de la sesión, para el layout del panel: con la contraseña
 * temporal sin cambiar o la cuenta suspendida, el panel no se abre. Sin ficha
 * (el dueño o una cuenta asignada por correo en G03), null.
 */
export async function loadOwnStaffMember(
  userId: string
): Promise<Pick<StaffMember, "status" | "must_change_password"> | null> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("staff_members")
    .select("status, must_change_password")
    .eq("user_id", userId)
    .maybeSingle();
  return (data as Pick<StaffMember, "status" | "must_change_password"> | null) ?? null;
}
