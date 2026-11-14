"use client";

import { useLocale, useTranslations } from "next-intl";
import { formatDate, formatTime } from "@/lib/utils";
import { saveTimeEntry } from "@/lib/services/rrhh";
import { ecuadorLocalToIso, type ScheduleOverview } from "@/lib/rrhh-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";
import HoursSummary from "@/components/admin/rrhh/HoursSummary";

/**
 * Las marcaciones del mes (G11), cada una con sus horas clasificadas. RRHH
 * agrega o corrige a mano con un motivo, que queda con quién lo hizo.
 */
export default function TimeEntriesPanel({
  employeeId,
  data,
}: {
  employeeId: string;
  data: ScheduleOverview;
}) {
  const t = useTranslations("admin.hr.schedule");
  const locale = useLocale();
  const { busy, run } = useRpcRunner();

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="time-entries"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("entries_title")}</h2>
      <HoursSummary hours={data.totals} />
      {data.totals.blockers.map((b, i) => (
        <p
          key={`b-${i}-${b}`}
          className="rounded-xl border border-ojo-ember/50 px-3 py-2 text-xs text-ojo-ember"
        >
          {b}
        </p>
      ))}
      {data.totals.warnings.map((w, i) => (
        <p key={`w-${i}-${w}`} className="text-xs text-ojo-ember">
          {w}
        </p>
      ))}
      {data.entries.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("entries_empty")}</p>
      ) : (
        <ul className="divide-y divide-ojo-line/60 text-sm">
          {data.entries.map((e) => (
            <li key={e.id} className="py-2">
              <span className="text-ojo-cream/85">
                {formatDate(e.clock_in, locale)} · {formatTime(e.clock_in, locale)} –{" "}
                {e.clock_out ? formatTime(e.clock_out, locale) : t("open")}
                {e.source === "manual" && ` · ${t("manual")}: ${e.note ?? ""}`}
                {!e.inside && ` · ${t("outside")}`}
              </span>
              <span className="block">
                <HoursSummary hours={e.hours} compact />
              </span>
            </li>
          ))}
        </ul>
      )}
      {data.can_manage && (
        <form
          className="grid gap-3 sm:grid-cols-4 border-t border-ojo-line/60 pt-4"
          onSubmit={(ev) => {
            ev.preventDefault();
            const form = ev.currentTarget;
            const d = new FormData(form);
            const out = String(d.get("clock_out") ?? "");
            void run(
              saveTimeEntry({
                employee_id: employeeId,
                clock_in: ecuadorLocalToIso(String(d.get("clock_in") ?? "")),
                clock_out: out ? ecuadorLocalToIso(out) : null,
                note: String(d.get("note") ?? ""),
              }),
              t("entry_saved")
            ).then((r) => r && form.reset());
          }}
        >
          <label className="text-xs text-ojo-cream/70">
            {t("clock_in")}
            <input name="clock_in" type="datetime-local" required className={FIELD} />
          </label>
          <label className="text-xs text-ojo-cream/70">
            {t("clock_out")}
            <input name="clock_out" type="datetime-local" className={FIELD} />
          </label>
          <label className="text-xs text-ojo-cream/70">
            {t("note")}
            <input name="note" required minLength={3} className={FIELD} />
          </label>
          <button
            type="submit"
            disabled={busy}
            className="self-end h-10 rounded-full border border-ojo-gold/50 text-sm text-ojo-gold disabled:opacity-50"
          >
            {t("add_entry")}
          </button>
        </form>
      )}
    </section>
  );
}
