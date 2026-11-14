import {
  loadComplianceCalendar,
  loadComplianceOverview,
  loadComplianceTemplates,
  loadFiling,
  loadFilings,
} from "@/lib/compliance";
import { loadEmployeesOverview } from "@/lib/rrhh";
import {
  FILING_KIND_BY_VIEW,
  FILINGS_VIEWS,
  type ComplianceOverview,
  type FilingKind,
  type FilingsView,
} from "@/lib/compliance-pure";
import { MDT_REGISTRATIONS, type MdtRegistration } from "@/lib/tax-filings-pure";
import RrhhTabGate from "@/components/admin/rrhh/RrhhTabGate";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import FilingsNotice from "@/components/admin/rrhh/filings/FilingsNotice";
import FilingsSubNav from "@/components/admin/rrhh/filings/FilingsSubNav";
import ObligationsCalendar from "@/components/admin/rrhh/filings/ObligationsCalendar";
import ComplianceSettingsForm from "@/components/admin/rrhh/filings/ComplianceSettingsForm";
import EntityDomicileList from "@/components/admin/rrhh/filings/EntityDomicileList";
import FilingsPanel from "@/components/admin/rrhh/filings/FilingsPanel";
import MdtTemplatesForm from "@/components/admin/rrhh/filings/MdtTemplatesForm";
import TaxYearForm from "@/components/admin/rrhh/filings/TaxYearForm";
import RegistrationNav from "@/components/admin/rrhh/filings/RegistrationNav";

export const dynamic = "force-dynamic";

const FIRST_YEAR = 2016;
const LAST_YEAR = 2100;

type Search = {
  vista?: string;
  anio?: string;
  ruc?: string;
  declaracion?: string;
  periodo?: string;
  registro?: string;
  region?: string;
};

/**
 * RRHH → Declaraciones (G14a, R27 y R39): el calendario de obligaciones de
 * cada RUC con su casilla «hecho», el resumen del 103 y el cuadre de la
 * planilla del IESS con cuatro ojos, y los ajustes. Presentar, firmar y
 * pagar siguen siendo de las personas; las fechas, las sumas y los
 * permisos los decide la base.
 */
export default async function DeclaracionesPage({
  searchParams,
}: {
  searchParams: Promise<Search>;
}) {
  const search = await searchParams;
  return (
    <RrhhTabGate slug="declaraciones">
      <Declaraciones search={search} />
    </RrhhTabGate>
  );
}

async function Declaraciones({ search }: { search: Search }) {
  const read = await loadComplianceOverview();
  if (!read.data) return <FilingsNotice error={read.error} message={read.message} />;
  const overview = read.data;
  const view = FILINGS_VIEWS.find((v) => v === search.vista) ?? "calendario";
  // El año pedido; si no, el del periodo que llega del calendario; si no, el
  // de hoy. El anexo RDEP, el del ejercicio que terminó: el de este año
  // todavía no se puede presentar (rdep-10).
  const asked = Number(search.anio ?? search.periodo?.slice(0, 4));
  const year =
    Number.isInteger(asked) && asked >= FIRST_YEAR && asked <= LAST_YEAR
      ? asked
      : Number(overview.today.slice(0, 4)) - (view === "rdep" ? 1 : 0);
  const needsStart = !overview.settings.start_on;
  return (
    <div className="space-y-6" data-testid="filings-page">
      {read.degraded && <LoadErrorAlert />}
      <FilingsSubNav current={view} counts={overview.counts} />
      {(needsStart || view === "ajustes") && (
        <ComplianceSettingsForm
          overview={overview}
          suggestedStart={`${overview.today.slice(0, 7)}-01`}
        />
      )}
      {view === "ajustes" && <EntityDomicileList overview={overview} />}
      {view === "ajustes" && <Templates overview={overview} />}
      {view === "calendario" && !needsStart && (
        <Calendario overview={overview} year={year} entityId={search.ruc ?? null} />
      )}
      {(view === "retenciones" ||
        view === "iess" ||
        view === "rdep" ||
        view === "salarios") && (
        <Filings overview={overview} view={view} year={year} search={search} />
      )}
      {view === "rdep" && <TaxYears year={year} />}
    </div>
  );
}

async function Calendario({
  overview,
  year,
  entityId,
}: {
  overview: ComplianceOverview;
  year: number;
  entityId: string | null;
}) {
  const read = await loadComplianceCalendar(year, entityId);
  if (!read.data) return <FilingsNotice error={read.error} message={read.message} />;
  return (
    <ObligationsCalendar
      overview={overview}
      calendar={read.data}
      year={year}
      entityId={entityId}
    />
  );
}

/** El mes anterior al de hoy (YYYY-MM): lo que se declara este mes. */
function previousMonth(today: string): string {
  const [y, m] = today.split("-").map(Number);
  return m === 1 ? `${y - 1}-12` : `${y}-${String(m - 1).padStart(2, "0")}`;
}

async function Filings({
  overview,
  view,
  year,
  search,
}: {
  overview: ComplianceOverview;
  view: "retenciones" | "iess" | "rdep" | "salarios";
  year: number;
  search: Search;
}) {
  const registration: MdtRegistration =
    (Object.keys(MDT_REGISTRATIONS) as MdtRegistration[]).find(
      (r) => r === search.registro
    ) ?? "d13";
  const kind: FilingKind =
    view === "salarios" ? MDT_REGISTRATIONS[registration] : FILING_KIND_BY_VIEW[view];
  const list = await loadFilings(kind, year);
  if (!list.data) return <FilingsNotice error={list.error} message={list.message} />;
  // Desde el calendario llega el periodo y el RUC: se abre su última versión.
  const fromCalendar =
    search.periodo && search.ruc
      ? list.data.filings.find(
          (f) =>
            f.period_start.slice(0, 7) === search.periodo &&
            f.legal_entity_id === search.ruc &&
            (!search.region || f.region === search.region)
        )
      : undefined;
  const id = search.declaracion ?? fromCalendar?.id ?? null;
  const detail = id ? await loadFiling(id) : null;
  return (
    <>
      {view === "salarios" && <RegistrationNav current={registration} year={year} />}
      {detail?.error && <FilingsNotice error={detail.error} message={detail.message} />}
      <FilingsPanel
        overview={overview}
        kind={kind}
        view={view as FilingsView}
        list={list.data}
        detail={detail?.data ?? null}
        year={year}
        presetMonth={search.periodo ?? previousMonth(overview.today)}
        presetMonthFromUrl={!!search.periodo}
        presetEntity={search.ruc ?? null}
        presetRegion={search.region ?? null}
      />
    </>
  );
}

/** G14b: los encabezados del CSV de Salarios en Línea (Ajustes). */
async function Templates({ overview }: { overview: ComplianceOverview }) {
  const templates = await loadComplianceTemplates();
  return (
    <MdtTemplatesForm
      templates={templates}
      canSave={overview.can_approve || overview.is_owner}
    />
  );
}

/** G14b: los datos del IR de cada persona para el anexo del ejercicio. */
async function TaxYears({ year }: { year: number }) {
  const read = await loadEmployeesOverview();
  const employees = (read.data?.employees ?? [])
    .filter((e) => !e.terminated_on || e.terminated_on >= `${year}-01-01`)
    .map((e) => ({ id: e.id, name: `${e.last_names}, ${e.first_names}` }));
  if (employees.length === 0) return null;
  return <TaxYearForm employees={employees} year={year} />;
}
