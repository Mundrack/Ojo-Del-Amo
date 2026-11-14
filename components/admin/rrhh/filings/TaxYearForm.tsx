"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { loadEmployeeTaxYear, saveEmployeeTaxYear } from "@/lib/services/compliance";
import { TAX_YEAR_KEYS, type TaxYearKey } from "@/lib/tax-filings-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

type Values = Record<TaxYearKey, string>;
const EMPTY = Object.fromEntries(TAX_YEAR_KEYS.map((k) => [k, ""])) as Values;

/**
 * Los datos del IR de una persona en un año (G14b): el desglose de la
 * proyección de gastos personales (SRI-GP) y lo que trae de antes del
 * sistema con este empleador. Con ellos sale su fila del anexo RDEP y su
 * 107. Lo guarda RRHH; lo propio lo registra otra persona (D35).
 */
export default function TaxYearForm({
  employees,
  year,
}: {
  employees: { id: string; name: string }[];
  year: number;
}) {
  const t = useTranslations("admin.hr.filings.tax_year");
  const { busy, run } = useRpcRunner();
  const [employee, setEmployee] = useState("");
  const [values, setValues] = useState<Values>(EMPTY);
  const [loading, setLoading] = useState(false);
  const [otherFromFicha, setOtherFromFicha] = useState(false);

  async function pick(id: string) {
    setEmployee(id);
    setValues(EMPTY);
    if (!id) return;
    setLoading(true);
    const r = await loadEmployeeTaxYear(id, year);
    setLoading(false);
    if (!r.ok) return void toast.error(r.message ?? t("load_failed"));
    setOtherFromFicha(r.otherFromFicha ?? false);
    const data = r.data ?? {};
    setValues(
      Object.fromEntries(
        TAX_YEAR_KEYS.map((k) => [k, data[k] === undefined ? "" : String(data[k])])
      ) as Values
    );
  }

  return (
    <form
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="tax-year-form"
      onSubmit={(ev) => {
        ev.preventDefault();
        void run(
          saveEmployeeTaxYear({
            employee_id: employee,
            year,
            ...Object.fromEntries(TAX_YEAR_KEYS.map((k) => [k, values[k] || 0])),
          }),
          t("saved")
        );
      }}
    >
      <h3 className="font-display text-lg text-ojo-cream">{t("title", { year })}</h3>
      <p className="text-xs text-ojo-cream/70">{t("help")}</p>
      <label className="block text-xs text-ojo-cream/70">
        {t("person")}
        <select
          value={employee}
          onChange={(e) => void pick(e.target.value)}
          className={FIELD}
        >
          <option value="">{t("choose")}</option>
          {employees.map((e) => (
            <option key={e.id} value={e.id}>
              {e.name}
            </option>
          ))}
        </select>
      </label>
      {employee && !loading && (
        <>
          {(["gp", "opening", "other"] as const).map((group) => (
            <fieldset
              key={group}
              className="grid gap-2 sm:grid-cols-3"
              disabled={group === "other" && otherFromFicha}
            >
              <legend className="text-xs text-ojo-cream/85">{t(`group_${group}`)}</legend>
              {group === "other" && otherFromFicha && (
                <p className="text-xs text-ojo-cream/70 sm:col-span-3">
                  {t("other_from_ficha")}
                </p>
              )}
              {TAX_YEAR_KEYS.filter((k) => k.startsWith(group)).map((k) => (
                <label key={k} className="text-xs text-ojo-cream/70">
                  {t(`fields.${k}`)}
                  <input
                    type="number"
                    min={0}
                    step="0.01"
                    inputMode="decimal"
                    value={values[k]}
                    onChange={(e) => setValues({ ...values, [k]: e.target.value })}
                    className={FIELD}
                  />
                </label>
              ))}
            </fieldset>
          ))}
          <button
            type="submit"
            disabled={busy}
            className="h-9 px-4 rounded-full border text-xs disabled:opacity-50 border-ojo-gold/50 text-ojo-gold"
          >
            {t("save")}
          </button>
        </>
      )}
    </form>
  );
}
