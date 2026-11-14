import { readRrhh } from "@/lib/rrhh";
import type {
  AccountingOverview,
  ChartData,
  EntriesPage,
  EntryDetail,
} from "@/lib/accounting-pure";
import type { ClassificationData } from "@/lib/accounting-auto-pure";
import type {
  JournalData,
  LedgerData,
  ReconciliationData,
  StatementsData,
  TrialBalanceData,
} from "@/lib/accounting-reports-pure";

/**
 * Contabilidad (G16a, docs/36): las lecturas del servidor. Cada una es una
 * RPC que devuelve {ok, …} o {ok:false, error, message}; la base pide el
 * permiso para todo el negocio, el módulo y el acuerdo de confidencialidad.
 */

/** El resumen: borradores, lo por clasificar, los meses y los ajustes. */
export const loadAccountingOverview = () =>
  readRrhh<AccountingOverview>("acct_overview", undefined, "contabilidad.resumen");

/** El plan de cuentas con la cuenta de cada rol del sistema. */
export const loadChart = () =>
  readRrhh<ChartData>("acct_chart", undefined, "contabilidad.plan");

/** Los asientos de un rango (de 50 en 50, del más nuevo al más viejo). */
export const loadEntries = (p: {
  from?: string | null;
  to?: string | null;
  status?: string | null;
  family?: string | null;
  legal_entity_id?: string | null;
  before?: { date: string; seq: number } | null;
}) => readRrhh<EntriesPage>("acct_entries_list", { p }, "contabilidad.asientos");

/** El libro diario de un RUC en un rango. */
export const loadJournal = (from: string, to: string, entityId: string | null) =>
  readRrhh<JournalData>(
    "acct_journal",
    { p: { from, to, legal_entity_id: entityId } },
    "contabilidad.diario"
  );

/** El mayor de una cuenta. */
export const loadLedger = (
  accountId: string,
  from: string,
  to: string,
  entityId: string | null,
  branchId: string | null
) =>
  readRrhh<LedgerData>(
    "acct_ledger",
    {
      p: {
        account_id: accountId,
        from,
        to,
        legal_entity_id: entityId,
        branch_id: branchId,
      },
    },
    "contabilidad.mayor"
  );

/** El balance de comprobación. */
export const loadTrialBalance = (
  from: string,
  to: string,
  entityId: string | null,
  branchId: string | null
) =>
  readRrhh<TrialBalanceData>(
    "acct_trial_balance",
    { p: { from, to, legal_entity_id: entityId, branch_id: branchId } },
    "contabilidad.balance"
  );

/** Un asiento con sus líneas. */
export const loadEntry = (id: string) =>
  readRrhh<EntryDetail>("acct_entry_detail", { p: { id } }, "contabilidad.asiento");

/** Los estados financieros de un RUC en un rango (G16b). */
export const loadStatements = (from: string, to: string, entityId: string | null) =>
  readRrhh<StatementsData>(
    "acct_statements",
    { p: { from, to, legal_entity_id: entityId } },
    "contabilidad.estados"
  );

/** Las conciliaciones de un mes (G16b). */
export const loadReconciliation = (month: string, entityId: string | null) =>
  readRrhh<ReconciliationData>(
    "acct_reconciliation",
    { p: { month, legal_entity_id: entityId } },
    "contabilidad.conciliaciones"
  );

/** Lo que espera clasificación: gastos fijos, movimientos de caja y compras (G16b). */
export const loadClassification = () =>
  readRrhh<ClassificationData>(
    "acct_classification_list",
    undefined,
    "contabilidad.clasificar"
  );
