import type { StaffAccountResult } from "@/lib/staff-pure";

/**
 * El texto de un fallo de `staff-accounts`: el mensaje del servidor tal cual
 * (convención de las RPC) y, si no hay, uno propio según el caso.
 */
export function staffFailure(
  result: StaffAccountResult,
  t: (key: "not_deployed" | "network") => string
): string {
  if (result.message) return result.message;
  return t(result.error === "not_deployed" ? "not_deployed" : "network");
}
