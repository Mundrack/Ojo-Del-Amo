import {
  loadAccountingOverview,
  loadChart,
  loadEntries,
  loadEntry,
} from "@/lib/accounting";
import {
  ENTRY_FAMILIES,
  postableAccounts,
  type EntryFamily,
} from "@/lib/accounting-pure";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AccountingTabGate from "@/components/admin/accounting/AccountingTabGate";
import AccountingNotice from "@/components/admin/accounting/AccountingNotice";
import EntriesFilters from "@/components/admin/accounting/EntriesFilters";
import EntriesList from "@/components/admin/accounting/EntriesList";
import EntryDetailView from "@/components/admin/accounting/EntryDetailView";
import ManualEntryEditor from "@/components/admin/accounting/ManualEntryEditor";

export const dynamic = "force-dynamic";

type Search = {
  estado?: string;
  familia?: string;
  desde?: string;
  hasta?: string;
  ruc?: string;
  antes?: string;
  asiento?: string;
  nuevo?: string;
  editar?: string;
};

const DATE = /^\d{4}-\d{2}-\d{2}$/;
const UUID = /^[0-9a-f-]{36}$/i;
const CURSOR = /^(\d{4}-\d{2}-\d{2})\.(\d{1,18})$/;

/**
 * Contabilidad → Asientos (G16a): la lista con sus filtros, un asiento con
 * sus líneas y sus acciones, y el editor de un asiento manual o de apertura.
 */
export default async function AsientosPage({
  searchParams,
}: {
  searchParams: Promise<Search>;
}) {
  const search = await searchParams;
  return (
    <AccountingTabGate slug="asientos">
      <Asientos search={search} />
    </AccountingTabGate>
  );
}

async function Asientos({ search }: { search: Search }) {
  const status =
    search.estado === "draft" || search.estado === "posted" ? search.estado : null;
  const family = ENTRY_FAMILIES.includes(search.familia as EntryFamily)
    ? (search.familia as EntryFamily)
    : null;
  const from = DATE.test(search.desde ?? "") ? search.desde! : null;
  const to = DATE.test(search.hasta ?? "") ? search.hasta! : null;
  const entityId = UUID.test(search.ruc ?? "") ? search.ruc! : null;
  const cursor = CURSOR.exec(search.antes ?? "");
  const editing = UUID.test(search.editar ?? "") ? search.editar! : null;
  const selected = UUID.test(search.asiento ?? "") ? search.asiento! : null;
  const creating = search.nuevo === "manual" || search.nuevo === "apertura";
  const [overview, page, detail, chart, edit] = await Promise.all([
    loadAccountingOverview(),
    loadEntries({
      status,
      family,
      from,
      to,
      legal_entity_id: entityId,
      before: cursor ? { date: cursor[1], seq: Number(cursor[2]) } : null,
    }),
    selected ? loadEntry(selected) : null,
    creating || editing ? loadChart() : null,
    editing ? loadEntry(editing) : null,
  ]);
  if (!overview.data)
    return overview.error ? (
      <AccountingNotice error={overview.error} message={overview.message} />
    ) : (
      <LoadErrorAlert />
    );
  const query = new URLSearchParams(
    Object.entries({
      estado: status,
      familia: family,
      desde: from,
      hasta: to,
      ruc: entityId,
    })
      .filter(([, v]) => v)
      .map(([k, v]) => [k, v as string])
  ).toString();
  const o = overview.data;
  return (
    <div className="space-y-6" data-testid="entries-page">
      {(overview.degraded || page.degraded) && <LoadErrorAlert />}
      <EntriesFilters
        status={status}
        family={family}
        from={from}
        to={to}
        entityId={entityId}
        entities={o.entities}
        canManage={o.can_manage}
        query={query}
      />
      {chart?.data && (creating || edit?.data) && (
        <ManualEntryEditor
          key={edit?.data?.entry.id ?? search.nuevo}
          accounts={postableAccounts(chart.data.accounts)}
          branches={o.branches}
          entities={o.entities}
          initial={edit?.data ?? null}
          defaultDate={
            search.nuevo === "apertura" && o.settings.start_date
              ? o.settings.start_date
              : o.today
          }
          family={search.nuevo === "apertura" ? "opening" : "manual"}
          query={query}
        />
      )}
      {detail?.error && (
        <AccountingNotice error={detail.error} message={detail.message} />
      )}
      {detail?.data && (
        <EntryDetailView
          key={detail.data.entry.id}
          data={detail.data}
          query={query}
          today={o.today}
        />
      )}
      {page.data ? (
        <EntriesList page={page.data} query={query} selected={selected} />
      ) : (
        page.error && <AccountingNotice error={page.error} message={page.message} />
      )}
    </div>
  );
}
