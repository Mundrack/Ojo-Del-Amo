"use client";

import { useTranslations } from "next-intl";
import { setInternalRegulation } from "@/lib/services/rrhh";
import type { PayrollLegalEntity } from "@/lib/payroll-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

/**
 * El reglamento interno de cada RUC (G12, CT art. 44): sin la fecha en que
 * lo aprobó el ministerio no hay multas en la nómina. Solo quien administra
 * RRHH la cambia.
 */
export default function InternalRegulationCard({
  entities,
  canManage,
  today,
}: {
  entities: PayrollLegalEntity[];
  canManage: boolean;
  /** Hoy en Ecuador («2026-10-13»): la aprobación no puede ser futura. */
  today: string;
}) {
  const t = useTranslations("admin.hr.payroll");
  const { busy, run } = useRpcRunner();
  if (entities.length === 0) return null;
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="internal-regulation"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("regulation_title")}</h2>
      <p className="text-xs text-ojo-cream/70">{t("regulation_hint")}</p>
      <ul className="divide-y divide-ojo-line/60 text-sm">
        {entities.map((le) => (
          <li key={le.id} className="py-2">
            <form
              className="flex flex-wrap items-end gap-3"
              onSubmit={(ev) => {
                ev.preventDefault();
                const d = new FormData(ev.currentTarget);
                void run(
                  setInternalRegulation({
                    legal_entity_id: le.id,
                    approved_on: String(d.get("approved_on") ?? ""),
                  }),
                  t("regulation_saved")
                );
              }}
            >
              <span id={`le-${le.id}`} className="flex-1 text-ojo-cream/85">
                {le.legal_name}
              </span>
              <label className="text-xs text-ojo-cream/70">
                {t("regulation_date")}
                <input
                  name="approved_on"
                  type="date"
                  max={today}
                  defaultValue={le.internal_regulation_approved_on ?? ""}
                  aria-describedby={`le-${le.id}`}
                  disabled={!canManage || busy}
                  className={FIELD}
                />
              </label>
              {canManage && (
                <button
                  type="submit"
                  disabled={busy}
                  aria-describedby={`le-${le.id}`}
                  className="h-10 px-4 rounded-full border border-ojo-gold/50 text-xs text-ojo-gold disabled:opacity-50"
                >
                  {t("regulation_save")}
                </button>
              )}
            </form>
          </li>
        ))}
      </ul>
    </section>
  );
}
