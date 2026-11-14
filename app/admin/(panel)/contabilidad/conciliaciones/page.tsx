import { getTranslations } from "next-intl/server";
import { loadAccountingOverview, loadReconciliation } from "@/lib/accounting";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AccountingTabGate from "@/components/admin/accounting/AccountingTabGate";
import AccountingNotice from "@/components/admin/accounting/AccountingNotice";
import ReconciliationPanel from "@/components/admin/accounting/ReconciliationPanel";
import { BUTTON, FIELD, LABEL } from "@/components/admin/accounting/ui";

export const dynamic = "force-dynamic";

const MONTH = /^\d{4}-\d{2}$/;
const UUID = /^[0-9a-f-]{36}$/i;

type Search = { mes?: string; ruc?: string };

/** Contabilidad → Conciliaciones (G16b): los libros frente a lo que pasó en un mes. */
export default async function ConciliacionesPage({
  searchParams,
}: {
  searchParams: Promise<Search>;
}) {
  const search = await searchParams;
  return (
    <AccountingTabGate slug="conciliaciones">
      <Conciliaciones search={search} />
    </AccountingTabGate>
  );
}

async function Conciliaciones({ search }: { search: Search }) {
  const [overview, t] = await Promise.all([
    loadAccountingOverview(),
    getTranslations("admin.accounting.reconciliation"),
  ]);
  if (!overview.data)
    return overview.error ? (
      <AccountingNotice error={overview.error} message={overview.message} />
    ) : (
      <LoadErrorAlert />
    );
  const o = overview.data;
  const month = MONTH.test(search.mes ?? "") ? search.mes! : o.today.slice(0, 7);
  const entityId = UUID.test(search.ruc ?? "") ? search.ruc! : null;
  const rec = await loadReconciliation(month, entityId);
  const shownEntity = rec.data?.legal_entity_id ?? entityId;
  return (
    <div className="space-y-6" data-testid="reconciliation-page">
      {(overview.degraded || rec.degraded) && <LoadErrorAlert />}
      <form
        method="get"
        action="/admin/contabilidad/conciliaciones"
        className="flex flex-wrap items-end gap-3 print:hidden"
        data-testid="reconciliation-form"
      >
        <label className={LABEL}>
          {t("month")}
          <input
            type="month"
            name="mes"
            defaultValue={month}
            required
            className={FIELD}
          />
        </label>
        {o.entities.length > 1 && (
          <label className={LABEL}>
            {t("entity")}
            <select name="ruc" defaultValue={shownEntity ?? ""} className={FIELD}>
              {o.entities.map((e) => (
                <option key={e.id} value={e.id}>
                  {e.legal_name}
                </option>
              ))}
            </select>
          </label>
        )}
        <button type="submit" className={BUTTON}>
          {t("show")}
        </button>
      </form>
      {rec.data ? (
        <ReconciliationPanel
          data={rec.data}
          entityName={o.entities.find((e) => e.id === shownEntity)?.legal_name ?? ""}
        />
      ) : (
        rec.error && <AccountingNotice error={rec.error} message={rec.message} />
      )}
    </div>
  );
}
