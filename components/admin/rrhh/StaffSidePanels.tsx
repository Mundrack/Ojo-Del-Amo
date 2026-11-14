"use client";

import { useLocale, useTranslations } from "next-intl";
import { formatDateKey } from "@/lib/utils";
import { answerEmployeeRequest, setBranchLaborRegion } from "@/lib/services/rrhh";
import { LABOR_REGIONS, cantonLabel, type EmployeesOverview } from "@/lib/rrhh-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";
import JobPositionCodes from "@/components/admin/rrhh/JobPositionCodes";

/**
 * Lo que acompaña a RRHH → Personal (G09): la región laboral de cada
 * sucursal (cambia el décimo cuarto) y el cantón de sus feriados locales
 * (G11; solo los cantones con feriados cargados), y las solicitudes de
 * corrección que hacen las personas desde «Mi ficha», con su plazo legal,
 * y el código sectorial de cada cargo (Salarios en Línea).
 */
export default function StaffSidePanels({ data }: { data: EmployeesOverview }) {
  const t = useTranslations("admin.hr.side");
  const tr = useTranslations("admin.hr.staff");
  const locale = useLocale();
  const { busy, run } = useRpcRunner();
  if (!data.can_manage) return null;

  return (
    <div className="grid gap-6 lg:grid-cols-2">
      <section
        className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
        data-testid="labor-regions"
      >
        <h2 className="font-display text-xl text-ojo-cream">{t("regions_title")}</h2>
        <p className="text-xs text-ojo-cream/70">{t("regions_hint")}</p>
        {data.branches.map((b) => (
          <div
            key={b.id}
            className="flex flex-wrap items-center gap-3 text-sm text-ojo-cream/85"
          >
            <span className="flex-1">{b.name}</span>
            <select
              defaultValue={b.labor_region}
              disabled={busy}
              onChange={(e) =>
                void run(
                  setBranchLaborRegion({ branch_id: b.id, region: e.target.value }),
                  t("region_saved")
                )
              }
              aria-label={t("region_of", { branch: b.name })}
              className={`${FIELD} max-w-48`}
            >
              {LABOR_REGIONS.map((r) => (
                <option key={r} value={r}>
                  {tr(`regions.${r}`)}
                </option>
              ))}
            </select>
            <select
              defaultValue={b.holiday_canton ?? ""}
              disabled={busy}
              onChange={(e) =>
                void run(
                  setBranchLaborRegion({
                    branch_id: b.id,
                    region: b.labor_region,
                    holiday_canton: e.target.value,
                  }),
                  t("canton_saved")
                )
              }
              aria-label={t("canton_of", { branch: b.name })}
              className={`${FIELD} max-w-48`}
            >
              <option value="">{t("canton_none")}</option>
              {data.holiday_cantons
                .filter(
                  (c) => c.region === b.labor_region || c.canton === b.holiday_canton
                )
                .map((c) => (
                  <option key={`${c.region}-${c.canton}`} value={c.canton}>
                    {cantonLabel(c.canton)}
                  </option>
                ))}
            </select>
          </div>
        ))}
      </section>
      <section
        className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
        data-testid="employee-requests"
      >
        <h2 className="font-display text-xl text-ojo-cream">{t("requests_title")}</h2>
        {(data.requests ?? []).length === 0 ? (
          <p className="text-sm text-ojo-cream/70">{t("requests_empty")}</p>
        ) : (
          <ul className="divide-y divide-ojo-line/60 text-sm">
            {(data.requests ?? []).map((r) => (
              <li key={r.id} className="py-3 space-y-2">
                <p className="text-ojo-cream/85">
                  {r.employee}: {r.detail}
                  <span className="block text-xs text-ojo-cream/70">
                    {t("due", { date: formatDateKey(r.due_on, locale) })}
                  </span>
                </p>
                <form
                  className="flex gap-2"
                  onSubmit={(ev) => {
                    ev.preventDefault();
                    const answer = String(
                      new FormData(ev.currentTarget).get("answer") ?? ""
                    );
                    void run(
                      answerEmployeeRequest({ request_id: r.id, answer }),
                      t("answered")
                    );
                  }}
                >
                  <input
                    name="answer"
                    required
                    minLength={3}
                    aria-label={t("answer")}
                    placeholder={t("answer")}
                    className={FIELD}
                  />
                  <button
                    type="submit"
                    disabled={busy}
                    className="rounded-full border border-ojo-gold/50 px-3 text-xs text-ojo-gold disabled:opacity-50"
                  >
                    {t("send")}
                  </button>
                </form>
              </li>
            ))}
          </ul>
        )}
      </section>
      <JobPositionCodes positions={data.positions} />
    </div>
  );
}
