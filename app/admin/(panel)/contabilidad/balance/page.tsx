import { loadAccountingOverview, loadTrialBalance } from "@/lib/accounting";
import { monthEnd, monthStart } from "@/lib/accounting-reports-pure";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AccountingTabGate from "@/components/admin/accounting/AccountingTabGate";
import AccountingNotice from "@/components/admin/accounting/AccountingNotice";
import RangeForm from "@/components/admin/accounting/RangeForm";
import TrialBalanceReport from "@/components/admin/accounting/TrialBalanceReport";

export const dynamic = "force-dynamic";

const DATE = /^\d{4}-\d{2}-\d{2}$/;
const UUID = /^[0-9a-f-]{36}$/i;

type Search = { desde?: string; hasta?: string; ruc?: string; sucursal?: string };

/** Contabilidad → Balance de comprobación (G16a): sumas y saldos de un RUC. */
export default async function BalancePage({
  searchParams,
}: {
  searchParams: Promise<Search>;
}) {
  const search = await searchParams;
  return (
    <AccountingTabGate slug="balance">
      <Balance search={search} />
    </AccountingTabGate>
  );
}

async function Balance({ search }: { search: Search }) {
  const overview = await loadAccountingOverview();
  if (!overview.data)
    return overview.error ? (
      <AccountingNotice error={overview.error} message={overview.message} />
    ) : (
      <LoadErrorAlert />
    );
  const o = overview.data;
  const from = DATE.test(search.desde ?? "") ? search.desde! : monthStart(o.today);
  const to = DATE.test(search.hasta ?? "") ? search.hasta! : monthEnd(o.today);
  const entityId = UUID.test(search.ruc ?? "") ? search.ruc! : null;
  const branchId = UUID.test(search.sucursal ?? "") ? search.sucursal! : null;
  const trial = await loadTrialBalance(from, to, entityId, branchId);
  const shownEntity = trial.data?.legal_entity_id ?? entityId;
  return (
    <div className="space-y-6" data-testid="trial-page">
      {(overview.degraded || trial.degraded) && <LoadErrorAlert />}
      <RangeForm
        action="/admin/contabilidad/balance"
        from={from}
        to={to}
        entities={o.entities}
        entityId={shownEntity}
        branches={o.branches}
        branchId={branchId}
      />
      {trial.data ? (
        <TrialBalanceReport
          data={trial.data}
          entityName={o.entities.find((e) => e.id === shownEntity)?.legal_name ?? ""}
        />
      ) : (
        trial.error && <AccountingNotice error={trial.error} message={trial.message} />
      )}
    </div>
  );
}
