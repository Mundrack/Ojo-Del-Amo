"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { calculateFiling } from "@/lib/services/compliance";
import {
  LABOR_REGIONS,
  periodStartOf,
  regimeIn,
  type ComplianceEntity,
  type FilingKind,
  type FilingsView,
} from "@/lib/compliance-pure";
import {
  defaultD14Region,
  presetFilingMonth,
  semesterStartOf,
  semiannualWithholding,
} from "@/lib/filing-calculate-pure";
import { ANNUAL_FILING_KINDS, filingHref } from "@/lib/tax-filings-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

/**
 * Calcula el 103 o el cuadre del IESS de un RUC y un mes (el RIMPE, por
 * semestre: enero o julio) con las nóminas cerradas; si ya hay un
 * borrador, lo recalcula. Lo hace RRHH (revisa) y la base decide todo.
 */
export default function FilingCalculateForm({
  kind,
  view,
  year,
  entities,
  presetMonth,
  presetMonthFromUrl,
  presetEntity,
  presetRegion,
}: {
  kind: FilingKind;
  view: FilingsView;
  /** El año de la vista: lo anual se calcula por año (G14b). */
  year: number;
  entities: ComplianceEntity[];
  presetMonth: string;
  /** D110: el mes vino en la dirección (`periodo`). */
  presetMonthFromUrl: boolean;
  presetEntity: string | null;
  presetRegion: string | null;
}) {
  const t = useTranslations("admin.hr.filings");
  const router = useRouter();
  const { busy, run } = useRpcRunner();
  const withRuc = entities.filter((e) => e.ruc);
  const entity0 = withRuc.find((e) => e.id === presetEntity) ?? withRuc[0];
  // El 103 del RIMPE es semestral según el régimen del ejercicio elegido
  // (D110: se propone enero o julio, no un mes que la base rechaza).
  const [month, setMonth] = useState(() =>
    presetFilingMonth(kind, entity0, presetMonth, presetMonthFromUrl)
  );
  const periodYear = Number(month.slice(0, 4)) || year;
  const annual = ANNUAL_FILING_KINDS.includes(kind);
  const regions = [...new Set(withRuc.flatMap((e) => e.regions))];
  if (withRuc.length === 0)
    return <p className="text-sm text-ojo-ember">{t("no_ruc_any")}</p>;
  return (
    <form
      className="flex flex-wrap items-end gap-2"
      data-testid="filing-calculate"
      onSubmit={(ev) => {
        ev.preventDefault();
        const d = new FormData(ev.currentTarget);
        const chosen = withRuc.find((e) => e.id === d.get("legal_entity_id"));
        const typed = String(d.get("month") ?? "");
        // Un mes escrito a mano en un RUC semestral va a su semestre.
        const month = semiannualWithholding(kind, chosen, typed)
          ? semesterStartOf(typed)
          : typed;
        const askedYear = Number(d.get("year") ?? year);
        void run(
          calculateFiling({
            kind,
            legal_entity_id: String(d.get("legal_entity_id") ?? ""),
            ...(annual
              ? { year: askedYear, region: String(d.get("region") ?? "") || null }
              : { period_start: periodStartOf(month) }),
          }),
          t("calculated")
        ).then((r) => {
          const id = (r as { id?: string } | null)?.id;
          // La pantalla se queda en el año del periodo calculado (ui-11).
          const shown = annual ? askedYear : month.slice(0, 4);
          if (id) router.push(filingHref(view, shown, kind, id));
        });
      }}
    >
      <label className="text-xs text-ojo-cream/70">
        {t("entity")}
        <select
          name="legal_entity_id"
          defaultValue={presetEntity ?? withRuc[0].id}
          className={FIELD}
        >
          {withRuc.map((e) => (
            <option key={e.id} value={e.id}>
              {e.legal_name}
              {kind === "sri_withholding" && regimeIn(e, periodYear) !== "general"
                ? ` · ${t("semiannual")}`
                : ""}
            </option>
          ))}
        </select>
      </label>
      {annual ? (
        <>
          <label className="text-xs text-ojo-cream/70">
            {t("year")}
            <input
              name="year"
              type="number"
              required
              defaultValue={year}
              aria-describedby="filing-year-help"
              className={FIELD}
            />
          </label>
          {kind === "mdt_d14_registration" && (
            <label className="text-xs text-ojo-cream/70">
              {t("region")}
              <select
                name="region"
                required
                defaultValue={defaultD14Region(entity0, regions, presetRegion)}
                className={FIELD}
              >
                {LABOR_REGIONS.filter((r) => regions.includes(r)).map((r) => (
                  <option key={r} value={r}>
                    {t(`regions.${r}`)}
                  </option>
                ))}
              </select>
            </label>
          )}
        </>
      ) : (
        <label className="text-xs text-ojo-cream/70">
          {kind === "sri_withholding" ? t("month_or_semester") : t("month")}
          <input
            name="month"
            type="month"
            required
            value={month}
            onChange={(ev) => setMonth(ev.target.value)}
            className={FIELD}
          />
        </label>
      )}
      <button
        type="submit"
        disabled={busy}
        className="h-9 px-4 rounded-full border text-xs disabled:opacity-50 border-ojo-gold/50 text-ojo-gold"
      >
        {t("calculate")}
      </button>
      {annual && (
        <p id="filing-year-help" className="basis-full text-xs text-ojo-cream/70">
          {t(kind === "sri_rdep" ? "annual_help.sri_rdep" : "annual_help.mdt")}
        </p>
      )}
    </form>
  );
}
