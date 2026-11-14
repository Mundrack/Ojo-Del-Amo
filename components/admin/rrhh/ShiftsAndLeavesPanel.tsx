"use client";

import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { Trash2 } from "lucide-react";
import { formatDate, formatDateKey, formatNumber, formatTime } from "@/lib/utils";
import { deleteEmployeeLeave, deleteWorkShift, saveWorkShift } from "@/lib/services/rrhh";
import { ecuadorLocalToIso, type ScheduleOverview } from "@/lib/rrhh-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";
import LeaveForm from "@/components/admin/rrhh/LeaveForm";

const ICON = "p-1.5 text-ojo-cream/70 hover:text-ojo-ember disabled:opacity-50";
/** Duración de los avisos de la ley, para que se alcancen a leer. */
const WARNING_MS = 10_000;

/**
 * Los turnos planeados (con aviso si pasa de 5 días seguidos) y las
 * novedades del mes (G11): vacaciones, permisos, licencias y enfermedad,
 * sin diagnóstico. Los avisos de la ley llegan de la base. Borrar un turno
 * o una novedad pregunta antes, con su fecha (G02b).
 */
export default function ShiftsAndLeavesPanel({
  employeeId,
  data,
}: {
  employeeId: string;
  data: ScheduleOverview;
}) {
  const t = useTranslations("admin.hr.schedule");
  const locale = useLocale();
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const warn = (r: unknown) =>
    ((r as { warnings?: string[] } | null)?.warnings ?? []).forEach((w) =>
      toast.warning(w, { duration: WARNING_MS })
    );

  async function removeShift(id: string, startsAt: string) {
    const message = t("confirm_delete_shift", { date: formatDate(startsAt, locale) });
    if (!(await ask({ message, danger: true }))) return;
    await run(deleteWorkShift(id), t("deleted"));
  }

  async function removeLeave(id: string, startsOn: string) {
    const message = t("confirm_delete_leave", { date: formatDateKey(startsOn, locale) });
    if (!(await ask({ message, danger: true }))) return;
    await run(deleteEmployeeLeave(id), t("deleted"));
  }

  return (
    <div className="grid gap-6 lg:grid-cols-2">
      <section
        className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
        data-testid="shifts"
      >
        <h2 className="font-display text-xl text-ojo-cream">{t("shifts_title")}</h2>
        <ul className="divide-y divide-ojo-line/60 text-sm">
          {data.shifts.map((s) => (
            <li key={s.id} className="py-2 flex items-center gap-2">
              <span className="flex-1 text-ojo-cream/85">
                {formatDate(s.starts_at, locale)} · {formatTime(s.starts_at, locale)} –{" "}
                {formatTime(s.ends_at, locale)}
              </span>
              {data.can_manage && (
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => void removeShift(s.id, s.starts_at)}
                  className={ICON}
                  aria-label={t("delete")}
                >
                  <Trash2 className="w-4 h-4" />
                </button>
              )}
            </li>
          ))}
        </ul>
        {data.can_manage && (
          <form
            className="grid gap-2 sm:grid-cols-3"
            onSubmit={(ev) => {
              ev.preventDefault();
              const d = new FormData(ev.currentTarget);
              void run(
                saveWorkShift({
                  employee_id: employeeId,
                  starts_at: ecuadorLocalToIso(String(d.get("starts_at") ?? "")),
                  ends_at: ecuadorLocalToIso(String(d.get("ends_at") ?? "")),
                }),
                t("shift_saved")
              ).then(warn);
            }}
          >
            <input
              name="starts_at"
              type="datetime-local"
              required
              aria-label={t("starts_at")}
              className={FIELD}
            />
            <input
              name="ends_at"
              type="datetime-local"
              required
              aria-label={t("ends_at")}
              className={FIELD}
            />
            <button
              type="submit"
              disabled={busy}
              className="h-10 rounded-full border border-ojo-gold/50 text-xs text-ojo-gold disabled:opacity-50"
            >
              {t("add_shift")}
            </button>
          </form>
        )}
      </section>
      <section
        className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
        data-testid="leaves"
      >
        <h2 className="font-display text-xl text-ojo-cream">{t("leaves_title")}</h2>
        <ul className="divide-y divide-ojo-line/60 text-sm">
          {data.leaves.map((l) => (
            <li key={l.id} className="py-2 flex items-center gap-2">
              <span className="flex-1 text-ojo-cream/85">
                {t(`leave.${l.kind}`)} · {formatDateKey(l.starts_on, locale)} –{" "}
                {formatDateKey(l.ends_on, locale)}
                <span className="block text-xs text-ojo-cream/70">
                  {t(`paid.${l.paid_by}`)}
                  {l.paid_by === "mixto" &&
                    l.employer_pct != null &&
                    ` · ${t("employer_part", { pct: formatNumber(Number(l.employer_pct), locale) })}`}
                </span>
              </span>
              {data.can_manage && (
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => void removeLeave(l.id, l.starts_on)}
                  className={ICON}
                  aria-label={t("delete")}
                >
                  <Trash2 className="w-4 h-4" />
                </button>
              )}
            </li>
          ))}
        </ul>
        {data.can_manage && (
          <LeaveForm
            employeeId={employeeId}
            payers={data.leave_payers}
            maternityPct={data.maternity_employer_pct}
            sickDays={data.sick_employer_days}
          />
        )}
      </section>
    </div>
  );
}
