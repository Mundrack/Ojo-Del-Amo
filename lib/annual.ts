import { readRrhh } from "@/lib/rrhh";
import type {
  ProfitSharingDetail,
  ProfitSharingOverview,
  TerminationDetail,
  TerminationsOverview,
  VacationBalance,
  VacationBalancesOverview,
} from "@/lib/annual-pure";

/** RRHH → Anual y salidas (G13): las salidas y las fichas activas. */
export const loadTerminations = () =>
  readRrhh<TerminationsOverview>("terminations_overview", undefined, "rrhh.salidas");

/** Una salida con su liquidación, su nómina del mes, sus documentos y su cuenta. */
export const loadTermination = (id: string) =>
  readRrhh<TerminationDetail>(
    "termination_detail",
    { p: { termination_id: id } },
    "rrhh.salida"
  );

/** Los saldos de vacaciones (el valor solo con permiso de nómina). */
export const loadVacationBalances = () =>
  readRrhh<VacationBalancesOverview>(
    "vacation_balances_overview",
    { p: {} },
    "rrhh.vacaciones"
  );

/** Mi ficha (G13): mi saldo de vacaciones. */
export const loadMyVacationBalance = () =>
  readRrhh<{ enabled: boolean; balance?: VacationBalance }>(
    "my_vacation_balance",
    undefined,
    "rrhh.mis_vacaciones"
  );

/** Las utilidades por RUC y ejercicio. */
export const loadProfitSharingRuns = () =>
  readRrhh<ProfitSharingOverview>(
    "profit_sharing_runs_overview",
    undefined,
    "rrhh.utilidades"
  );

/** Una corrida de utilidades con sus personas. */
export const loadProfitSharingRun = (id: string) =>
  readRrhh<ProfitSharingDetail>(
    "profit_sharing_run_detail",
    { p: { run_id: id } },
    "rrhh.utilidad"
  );
