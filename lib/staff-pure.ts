/**
 * Gerencia → Personal (G04): tipos y reglas puras de la pantalla. La base y
 * la Edge Function `staff-accounts` vuelven a validar todo.
 */

/** Estado de la cuenta del personal (`staff_members.status`). */
export type StaffStatus = "pending" | "active" | "suspended" | "terminated";

/** La ficha de una persona del personal. */
export interface StaffMember {
  id: string;
  user_id: string | null;
  full_name: string;
  cedula: string | null;
  email: string;
  phone: string | null;
  status: StaffStatus;
  must_change_password: boolean;
  hired_on: string;
  terminated_on: string | null;
}

/** Acciones de la Edge Function `staff-accounts`. */
export type StaffAccountAction =
  "create" | "reset_password" | "suspend" | "reactivate" | "terminate" | "first_password";

/** Lo que responde la función: `temporary_password` solo al crear o restablecer. */
export interface StaffAccountResult {
  ok: boolean;
  error?: string;
  message?: string;
  member_id?: string;
  temporary_password?: string;
}

const STATUS_ORDER: Record<StaffStatus, number> = {
  active: 0,
  pending: 1,
  suspended: 2,
  terminated: 3,
};

/** Activas primero, después suspendidas y dadas de baja; por nombre. */
export function sortStaff(members: readonly StaffMember[]): StaffMember[] {
  return [...members].sort(
    (a, b) =>
      STATUS_ORDER[a.status] - STATUS_ORDER[b.status] ||
      a.full_name.localeCompare(b.full_name, "es")
  );
}

/** Cédula a la vista: solo los últimos 3 dígitos (minimización, docs/00 D10). */
export function maskCedula(cedula: string | null): string {
  if (!cedula) return "";
  return `•••••••${cedula.slice(-3)}`;
}

/** Qué botones tiene cada estado: la base vuelve a decidir. */
export function staffActions(status: StaffStatus): {
  reset: boolean;
  suspend: boolean;
  reactivate: boolean;
  terminate: boolean;
} {
  return {
    reset: status === "active",
    suspend: status === "active",
    reactivate: status === "suspended",
    terminate: status === "active" || status === "suspended",
  };
}
