import { loadAccountingOverview, loadStatements } from "@/lib/accounting";
import { monthEnd, monthStart } from "@/lib/accounting-reports-pure";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AccountingTabGate from "@/components/admin/accounting/AccountingTabGate";
import AccountingNotice from "@/components/admin/accounting/AccountingNotice";
import RangeForm from "@/components/admin/accounting/RangeForm";
import StatementsReport from "@/components/admin/accounting/StatementsReport";

export const dynamic = "force-dynamic";

const DATE = /^\d{4}-\d{2}-\d{2}$/;
const UUID = /^[0-9a-f-]{36}$/i;

type Search = { desde?: string; hasta?: string; ruc?: string };

/** Contabilidad → Estados financieros (G16b): resultados del rango y situación al cierre. */
export default async function EstadosPage({
  searchParams,
}: {
  searchParams: Promise<Search>;
}) {
  const search = await searchParams;
  return (
    <AccountingTabGate slug="estados">
      <Estados search={search} />
    </AccountingTabGate>
  );
}

async function Estados({ search }: { search: Search }) {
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
  const statements = await loadStatements(from, to, entityId);
  const shownEntity = statements.data?.legal_entity_id ?? entityId;
  return (
    <div className="space-y-6" data-testid="statements-page">
      {(overview.degraded || statements.degraded) && <LoadErrorAlert />}
      <RangeForm
        action="/admin/contabilidad/estados"
        from={from}
        to={to}
        entities={o.entities}
        entityId={shownEntity}
      />
      {statements.data ? (
        <StatementsReport
          data={statements.data}
          entityName={o.entities.find((e) => e.id === shownEntity)?.legal_name ?? ""}
        />
      ) : (
        statements.error && (
          <AccountingNotice error={statements.error} message={statements.message} />
        )
      )}
    </div>
  );
}
