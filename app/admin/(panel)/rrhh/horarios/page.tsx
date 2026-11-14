import { getTranslations } from "next-intl/server";
import { loadEmployeeSchedule, loadEmployeesOverview } from "@/lib/rrhh";
import { toEcuadorDateKey } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import RrhhTabGate from "@/components/admin/rrhh/RrhhTabGate";
import RrhhNotice from "@/components/admin/rrhh/RrhhNotice";
import EmployeePicker from "@/components/admin/rrhh/EmployeePicker";
import MonthPicker from "@/components/admin/rrhh/MonthPicker";
import TimeEntriesPanel from "@/components/admin/rrhh/TimeEntriesPanel";
import ShiftsAndLeavesPanel from "@/components/admin/rrhh/ShiftsAndLeavesPanel";
import RestDaysForm from "@/components/admin/rrhh/RestDaysForm";

export const dynamic = "force-dynamic";

/**
 * RRHH → Horarios (G11): el mes de una persona con sus horas separadas como
 * pide la ley (ordinarias, nocturnas, suplementarias y extraordinarias), los
 * turnos planeados y las novedades. La clasificación la hace la base.
 */
export default async function HorariosPage({
  searchParams,
}: {
  searchParams: Promise<{ empleado?: string; mes?: string }>;
}) {
  const { empleado, mes } = await searchParams;
  return (
    <RrhhTabGate slug="horarios">
      <Horarios employeeId={empleado ?? null} month={mes ?? null} />
    </RrhhTabGate>
  );
}

async function Horarios({
  employeeId,
  month,
}: {
  employeeId: string | null;
  month: string | null;
}) {
  const monthKey =
    month && /^\d{4}-\d{2}$/.test(month)
      ? `${month}-01`
      : `${toEcuadorDateKey(new Date()).slice(0, 7)}-01`;
  const [t, staff, schedule] = await Promise.all([
    getTranslations("admin.hr.schedule"),
    loadEmployeesOverview(),
    employeeId ? loadEmployeeSchedule(employeeId, monthKey) : null,
  ]);
  if (!staff.data)
    return staff.error ? <RrhhNotice error={staff.error} /> : <LoadErrorAlert />;
  return (
    <div className="space-y-6" data-testid="schedule-page">
      {(staff.degraded || schedule?.degraded) && <LoadErrorAlert />}
      <p className="text-sm text-ojo-cream/70">{t("intro")}</p>
      <div className="flex flex-wrap gap-4">
        <EmployeePicker
          employees={staff.data.employees}
          selected={employeeId}
          basePath="/admin/rrhh/horarios"
        />
        <MonthPicker
          month={monthKey}
          basePath="/admin/rrhh/horarios"
          employeeId={employeeId}
        />
      </div>
      {schedule?.error && <RrhhNotice error={schedule.error} />}
      {employeeId && schedule?.data && (
        <>
          <RestDaysForm
            key={`${employeeId}-${schedule.data.rest_days.join()}`}
            employeeId={employeeId}
            restDays={schedule.data.rest_days}
            canManage={schedule.data.can_manage}
          />
          <TimeEntriesPanel employeeId={employeeId} data={schedule.data} />
          <ShiftsAndLeavesPanel employeeId={employeeId} data={schedule.data} />
        </>
      )}
    </div>
  );
}
