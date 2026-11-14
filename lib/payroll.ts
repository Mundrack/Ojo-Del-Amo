import { readRrhh } from "@/lib/rrhh";
import type {
  MyPayslip,
  PayrollLegalAlert,
  PayrollRunDetail,
  PayrollRunsOverview,
  PayslipDetail,
} from "@/lib/payroll-pure";

/** RRHH → Nómina (G12): la lista de nóminas por mes y los RUC con su reglamento. */
export const loadPayrollRuns = () =>
  readRrhh<PayrollRunsOverview>("payroll_runs_overview", undefined, "rrhh.nominas");

/** Lo que el vigilante normativo avisa que falta para la nómina (G08). */
export const loadPayrollLegalAlerts = () =>
  readRrhh<{ alerts: PayrollLegalAlert[] }>(
    "legal_watch_payroll_alerts",
    undefined,
    "rrhh.vigilante"
  );

/** Una nómina con sus roles, rubros, ajustes, bloqueos y avisos legales. */
export const loadPayrollRun = (runId: string) =>
  readRrhh<PayrollRunDetail>(
    "payroll_run_detail",
    { p: { run_id: runId } },
    "rrhh.nomina"
  );

/** Un rol para imprimir (RRHH y contabilidad, o la persona si está cerrado). */
export const loadPayslip = (slipId: string) =>
  readRrhh<PayslipDetail>("payslip_detail", { p: { slip_id: slipId } }, "rrhh.rol");

/** Mi ficha (G12): mis roles de nóminas cerradas. */
export const loadMyPayslips = () =>
  readRrhh<{ payslips: MyPayslip[] }>("my_payslips", undefined, "rrhh.mis_roles");
