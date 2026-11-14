import { useTranslations } from "next-intl";
import { loadAccountingOverview, loadChart, loadLedger } from "@/lib/accounting";
import { postableAccounts, type LedgerAccount } from "@/lib/accounting-pure";
import { monthEnd, monthStart } from "@/lib/accounting-reports-pure";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AccountingTabGate from "@/components/admin/accounting/AccountingTabGate";
import AccountingNotice from "@/components/admin/accounting/AccountingNotice";
import LedgerReport from "@/components/admin/accounting/LedgerReport";
import RangeForm from "@/components/admin/accounting/RangeForm";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";

export const dynamic = "force-dynamic";

const DATE = /^\d{4}-\d{2}-\d{2}$/;
const UUID = /^[0-9a-f-]{36}$/i;

type Search = {
  cuenta?: string;
  desde?: string;
  hasta?: string;
  ruc?: string;
  sucursal?: string;
};

/** Contabilidad → Mayor (G16a): los movimientos de una cuenta con su saldo. */
export default async function MayorPage({
  searchParams,
}: {
  searchParams: Promise<Search>;
}) {
  const search = await searchParams;
  return (
    <AccountingTabGate slug="mayor">
      <Mayor search={search} />
    </AccountingTabGate>
  );
}

async function Mayor({ search }: { search: Search }) {
  const [overview, chart] = await Promise.all([loadAccountingOverview(), loadChart()]);
  if (!overview.data || !chart.data) {
    const failed = overview.data ? chart : overview;
    return failed.error ? (
      <AccountingNotice error={failed.error} message={failed.message} />
    ) : (
      <LoadErrorAlert />
    );
  }
  const o = overview.data;
  const accounts = postableAccounts(chart.data.accounts);
  const from = DATE.test(search.desde ?? "") ? search.desde! : monthStart(o.today);
  const to = DATE.test(search.hasta ?? "") ? search.hasta! : monthEnd(o.today);
  const entityId = UUID.test(search.ruc ?? "") ? search.ruc! : null;
  const branchId = UUID.test(search.sucursal ?? "") ? search.sucursal! : null;
  const accountId = UUID.test(search.cuenta ?? "") ? search.cuenta! : null;
  const ledger = accountId
    ? await loadLedger(accountId, from, to, entityId, branchId)
    : null;
  return (
    <div className="space-y-6" data-testid="ledger-page">
      {(overview.degraded || ledger?.degraded) && <LoadErrorAlert />}
      <RangeForm
        action="/admin/contabilidad/mayor"
        from={from}
        to={to}
        entities={o.entities}
        entityId={ledger?.data?.legal_entity_id ?? entityId}
        branches={o.branches}
        branchId={branchId}
      >
        <AccountSelect accounts={accounts} value={accountId} />
      </RangeForm>
      {ledger?.data && <LedgerReport data={ledger.data} />}
      {ledger?.error && (
        <AccountingNotice error={ledger.error} message={ledger.message} />
      )}
    </div>
  );
}

function AccountSelect({
  accounts,
  value,
}: {
  accounts: LedgerAccount[];
  value: string | null;
}) {
  const t = useTranslations("admin.accounting.ledger");
  return (
    <label className={`${LABEL} min-w-[16rem]`}>
      {t("account")}
      <select name="cuenta" defaultValue={value ?? ""} required className={FIELD}>
        <option value="">{t("choose_account")}</option>
        {accounts.map((a) => (
          <option key={a.id} value={a.id}>
            {a.code} {a.name}
          </option>
        ))}
      </select>
    </label>
  );
}
