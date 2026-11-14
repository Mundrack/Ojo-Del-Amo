import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { Json } from "@/lib/database.types";
import type { ServiceResult } from "@/lib/services/settings";
import type { RpcResult } from "@/lib/types";

/**
 * RRHH (bloque 11b): cada cambio es una RPC que valida en la base el módulo,
 * el permiso, el acuerdo de confidencialidad y las reglas de la ley.
 */
async function call(fn: string, args: Record<string, Json>): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc(fn as "save_employee", args as never);
  return { result: (data as RpcResult | null) ?? null, error };
}

/** Acepta el acuerdo de confidencialidad vigente (LOPDP art. 47.10). */
export const acceptConfidentiality = () => call("accept_confidentiality", {});
/** Alta o edición de una ficha (niveles 1 y 2). */
export const saveEmployee = (p: Json) => call("save_employee", { p });
/** Reingreso: la misma ficha, con una nueva fecha de ingreso (G13). */
export const rehireEmployee = (p: Json) => call("rehire_employee", { p });
/** Las cargas familiares de una persona (se reemplazan todas). */
export const saveEmployeeDependents = (p: Json) =>
  call("save_employee_dependents", { p });
/** Salud, discapacidad y récord policial (hr.sensitive). */
export const saveEmployeeSensitive = (p: Json) => call("save_employee_sensitive", { p });
/** Leer el tercer nivel: pide un motivo y deja huella. */
export const readEmployeeSensitive = (p: Json) => call("read_employee_sensitive", { p });
/** Un cargo nuevo («crear nueva opción»). */
export const saveJobPosition = (p: Json) => call("save_job_position", { p });
/** La región laboral de una sucursal (cambia el décimo cuarto). */
export const setBranchLaborRegion = (p: Json) => call("set_branch_labor_region", { p });
/** Responder la solicitud de corrección de una persona. */
export const answerEmployeeRequest = (p: Json) => call("answer_employee_request", { p });
/** Autoservicio: pedir una corrección de la propia ficha. */
export const requestEmployeeCorrection = (p: Json) =>
  call("request_employee_correction", { p });
/** Marcar entrada o salida de la propia ficha (G11). */
export const clockInOut = () => call("clock_in_out", {});
/** Marcación a mano (RRHH), con motivo. */
export const saveTimeEntry = (p: Json) => call("save_time_entry", { p });
/** Los días de descanso de la persona (lo trabajado en ellos es extraordinario). */
export const saveEmployeeRestDays = (p: Json) => call("save_employee_rest_days", { p });
/** Un turno planeado. */
export const saveWorkShift = (p: Json) => call("save_work_shift", { p });
/** Borra un turno planeado. */
export const deleteWorkShift = (id: string) => call("delete_work_shift", { p_id: id });
/** Una novedad: vacaciones, permiso, licencia… (sin diagnóstico). */
export const saveEmployeeLeave = (p: Json) => call("save_employee_leave", { p });
/** Borra una novedad. */
export const deleteEmployeeLeave = (id: string) =>
  call("delete_employee_leave", { p_id: id });
/** Abre la nómina de un mes y la calcula (G12, payroll.review). */
export const createPayrollRun = (period: string) =>
  call("create_payroll_run", { p: { period } });
/** Recalcula un borrador con los parámetros vigentes. */
export const calculatePayroll = (runId: string) =>
  call("calculate_payroll", { p: { run_id: runId } });
/** Borra un borrador abierto por error. */
export const deletePayrollRun = (runId: string) =>
  call("delete_payroll_run", { p_id: runId });
/** Bono, anticipo, descuento autorizado o multa (recalcula). */
export const savePayrollAdjustment = (p: Json) => call("save_payroll_adjustment", { p });
/** Quita un ajuste (recalcula). */
export const deletePayrollAdjustment = (id: string) =>
  call("delete_payroll_adjustment", { p_id: id });
/** Revisar, aprobar, cerrar o devolver (con motivo) una nómina. */
export const advancePayrollRun = (p: Json) => call("advance_payroll_run", { p });
/**
 * El rol general de una nómina para el contador (D54): con permiso de
 * nómina y un motivo, que queda en la bitácora; trae cada rol con su
 * `month_costs` (`PayrollRunExport`).
 */
export const exportPayrollRun = (runId: string, reason: string) =>
  call("payroll_run_export", { p: { run_id: runId, reason } });
/** Sube al SBU proporcional a quien quedó por debajo (hr.manage) y recalcula. */
export const raiseSalariesToMinimum = (runId: string) =>
  call("raise_salaries_to_minimum", { p: { run_id: runId } });
/** Fecha del reglamento interno aprobado de un RUC (vacía, la quita). */
export const setInternalRegulation = (p: Json) => call("set_internal_regulation", { p });
/** Confirma un aviso de parámetro legal como RRHH («hr») o contabilidad («accounting»). */
export const confirmLegalNotice = (noticeId: string, as: "hr" | "accounting") =>
  call("confirm_legal_notice", { p: { notice_id: noticeId, as } });
