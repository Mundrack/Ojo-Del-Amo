import { loadPanelAccess } from "@/lib/panel-access";
import { can } from "@/lib/panel-sections-pure";
import {
  loadProfitSharingRun,
  loadProfitSharingRuns,
  loadTermination,
  loadTerminations,
  loadVacationBalances,
} from "@/lib/annual";
import { ANNUAL_VIEWS, type AnnualView } from "@/lib/annual-pure";
import { toEcuadorDateKey } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import RrhhTabGate from "@/components/admin/rrhh/RrhhTabGate";
import RrhhNotice from "@/components/admin/rrhh/RrhhNotice";
import AnnualSubNav from "@/components/admin/rrhh/annual/AnnualSubNav";
import TerminationsList from "@/components/admin/rrhh/annual/TerminationsList";
import TerminationForm from "@/components/admin/rrhh/annual/TerminationForm";
import TerminationDetail from "@/components/admin/rrhh/annual/TerminationDetail";
import VacationBalancesTable from "@/components/admin/rrhh/annual/VacationBalancesTable";
import ProfitSharingRunsList from "@/components/admin/rrhh/annual/ProfitSharingRunsList";
import ProfitSharingDetail from "@/components/admin/rrhh/annual/ProfitSharingDetail";

export const dynamic = "force-dynamic";

type Search = {
  vista?: string;
  salida?: string;
  corrida?: string;
  nueva_salida?: string;
  empleado?: string;
};

/**
 * RRHH → Anual y salidas (G13): las salidas con su liquidación, los saldos
 * de vacaciones y las utilidades con el salario digno. Quien no tiene
 * permiso de nómina solo ve los días de vacaciones (sin su valor). Todo el
 * cálculo lo hace la base.
 */
export default async function AnualPage({
  searchParams,
}: {
  searchParams: Promise<Search>;
}) {
  const search = await searchParams;
  return (
    <RrhhTabGate slug="anual">
      <Anual search={search} />
    </RrhhTabGate>
  );
}

async function Anual({ search }: { search: Search }) {
  const access = await loadPanelAccess();
  const payroll = can(access, "payroll.review") || can(access, "payroll.approve");
  const views: readonly AnnualView[] = payroll ? ANNUAL_VIEWS : ["vacaciones"];
  const view = views.find((v) => v === search.vista) ?? views[0];
  const today = toEcuadorDateKey(new Date());
  return (
    <div className="space-y-6" data-testid="annual-page">
      <AnnualSubNav current={view} views={views} />
      {view === "salidas" && <Salidas search={search} today={today} />}
      {view === "vacaciones" && <Vacaciones today={today} />}
      {view === "utilidades" && (
        <Utilidades runId={search.corrida ?? null} today={today} />
      )}
    </div>
  );
}

async function Salidas({ search, today }: { search: Search; today: string }) {
  const id = search.salida ?? null;
  const [list, detail] = await Promise.all([
    loadTerminations(),
    id ? loadTermination(id) : null,
  ]);
  if (!list.data)
    return list.error ? (
      <RrhhNotice error={list.error} message={list.message} />
    ) : (
      <LoadErrorAlert />
    );
  return (
    <>
      {(list.degraded || detail?.degraded) && <LoadErrorAlert />}
      {search.nueva_salida && list.data.can_manage && (
        <TerminationForm
          data={list.data}
          preselected={search.empleado ?? null}
          today={today}
        />
      )}
      {detail?.error && <RrhhNotice error={detail.error} message={detail.message} />}
      {detail?.data && (
        <TerminationDetail
          key={detail.data.termination.id}
          data={detail.data}
          today={today}
        />
      )}
      <TerminationsList data={list.data} selected={id} />
    </>
  );
}

async function Vacaciones({ today }: { today: string }) {
  const read = await loadVacationBalances();
  if (!read.data)
    return read.error ? (
      <RrhhNotice error={read.error} message={read.message} />
    ) : (
      <LoadErrorAlert />
    );
  return <VacationBalancesTable data={read.data} today={today} />;
}

async function Utilidades({ runId, today }: { runId: string | null; today: string }) {
  const [list, detail] = await Promise.all([
    loadProfitSharingRuns(),
    runId ? loadProfitSharingRun(runId) : null,
  ]);
  if (!list.data)
    return list.error ? (
      <RrhhNotice error={list.error} message={list.message} />
    ) : (
      <LoadErrorAlert />
    );
  return (
    <>
      {(list.degraded || detail?.degraded) && <LoadErrorAlert />}
      <ProfitSharingRunsList
        data={list.data}
        selected={runId}
        thisYear={Number(today.slice(0, 4))}
      />
      {detail?.error && <RrhhNotice error={detail.error} message={detail.message} />}
      {detail?.data && (
        <ProfitSharingDetail key={detail.data.run.id} data={detail.data} today={today} />
      )}
    </>
  );
}
