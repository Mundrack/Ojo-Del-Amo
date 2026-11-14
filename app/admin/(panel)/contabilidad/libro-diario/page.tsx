import { loadAccountingOverview, loadJournal } from "@/lib/accounting";
import { monthEnd, monthStart } from "@/lib/accounting-reports-pure";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AccountingTabGate from "@/components/admin/accounting/AccountingTabGate";
import AccountingNotice from "@/components/admin/accounting/AccountingNotice";
import JournalReport from "@/components/admin/accounting/JournalReport";
import RangeForm from "@/components/admin/accounting/RangeForm";

export const dynamic = "force-dynamic";

const DATE = /^\d{4}-\d{2}-\d{2}$/;
const UUID = /^[0-9a-f-]{36}$/i;

/**
 * Contabilidad → Libro diario (G16a): lo aprobado de un RUC en un rango (por
 * defecto, el mes en curso), para imprimir o bajar en CSV.
 */
export default async function LibroDiarioPage({
  searchParams,
}: {
  searchParams: Promise<{ desde?: string; hasta?: string; ruc?: string }>;
}) {
  const search = await searchParams;
  return (
    <AccountingTabGate slug="libro-diario">
      <LibroDiario search={search} />
    </AccountingTabGate>
  );
}

async function LibroDiario({
  search,
}: {
  search: { desde?: string; hasta?: string; ruc?: string };
}) {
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
  const journal = await loadJournal(from, to, entityId);
  const shownEntity = journal.data?.legal_entity_id ?? entityId;
  return (
    <div className="space-y-6" data-testid="journal-page">
      {(overview.degraded || journal.degraded) && <LoadErrorAlert />}
      <RangeForm
        action="/admin/contabilidad/libro-diario"
        from={from}
        to={to}
        entities={o.entities}
        entityId={shownEntity}
      />
      {journal.data ? (
        <JournalReport
          data={journal.data}
          entityName={o.entities.find((e) => e.id === shownEntity)?.legal_name ?? ""}
        />
      ) : (
        journal.error && (
          <AccountingNotice error={journal.error} message={journal.message} />
        )
      )}
    </div>
  );
}
