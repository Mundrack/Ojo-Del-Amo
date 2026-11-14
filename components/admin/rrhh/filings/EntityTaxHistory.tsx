"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { saveEntityTaxHistory } from "@/lib/services/compliance";
import { hasTaxHistoryUntil, type ComplianceEntity } from "@/lib/compliance-pure";
import { REGIMES } from "@/lib/branches-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

/** El primer ejercicio que acepta la base. */
const FIRST_YEAR = 2016;
const REASON_MIN = 5;
const REASON_MAX = 300;

/**
 * La historia del régimen de un RUC (G14a): hasta qué ejercicio rigió cada
 * régimen y si llevaba contabilidad. Lo de este ejercicio lo dice la ficha
 * del RUC (Gerencia → Sucursales); el dueño corrige los anteriores, con
 * motivo. Lo hecho y lo presentado no cambian; la base recalcula lo
 * pendiente de esos ejercicios.
 */
export default function EntityTaxHistory({
  entity,
  isOwner,
  year,
}: {
  entity: ComplianceEntity;
  isOwner: boolean;
  /** El ejercicio en curso (el de la ficha del RUC). */
  year: number;
}) {
  const t = useTranslations("admin.hr.filings.settings");
  const { busy, run } = useRpcRunner();
  const books = (b: boolean) => (b ? t("keeps_books") : t("no_books"));
  const last = entity.tax_history.at(-1)?.until_year;
  // «Quitar el tramo» solo si el ejercicio escrito tiene uno guardado (NaN si el campo está vacío).
  const [untilYear, setUntilYear] = useState(year - 1);
  const canRemove = hasTaxHistoryUntil(entity, untilYear);
  return (
    <div className="space-y-2" data-testid="entity-tax-history">
      <p className="text-xs font-medium text-ojo-cream/80">{t("tax_history_title")}</p>
      <ul className="space-y-1 text-xs text-ojo-cream/70">
        {entity.tax_history.map((h) => (
          <li key={h.until_year}>
            {t("tax_history_until", {
              year: h.until_year,
              regime: t(`regime.${h.regime}`),
              books: books(h.keeps_books),
            })}
          </li>
        ))}
        <li>
          {last
            ? t("tax_history_current", {
                year: last + 1,
                regime: t(`regime.${entity.regime}`),
                books: books(entity.keeps_books),
              })
            : t("tax_history_all", {
                regime: t(`regime.${entity.regime}`),
                books: books(entity.keeps_books),
              })}
        </li>
      </ul>
      {isOwner && (
        <form
          className="flex flex-wrap items-end gap-2"
          onSubmit={(ev) => {
            ev.preventDefault();
            const d = new FormData(ev.currentTarget);
            const submitter = (ev.nativeEvent as SubmitEvent).submitter;
            const remove =
              submitter instanceof HTMLButtonElement && submitter.value === "delete";
            void run(
              saveEntityTaxHistory({
                legal_entity_id: entity.id,
                until_year: Number(d.get("until_year")),
                regime: String(d.get("regime") ?? ""),
                keeps_books: d.get("keeps_books") === "on",
                reason: String(d.get("reason") ?? ""),
                delete: remove,
              }),
              t("tax_history_saved")
            );
          }}
        >
          <p className="w-full text-xs text-ojo-cream/70">{t("tax_history_help")}</p>
          <label className="text-xs text-ojo-cream/70">
            {t("until_year")}
            <input
              name="until_year"
              type="number"
              required
              min={FIRST_YEAR}
              max={year - 1}
              defaultValue={year - 1}
              onChange={(ev) => setUntilYear(ev.currentTarget.valueAsNumber)}
              className={FIELD}
            />
          </label>
          <label className="text-xs text-ojo-cream/70">
            {t("regime_label")}
            <select name="regime" defaultValue="general" className={FIELD}>
              {REGIMES.map((r) => (
                <option key={r} value={r}>
                  {t(`regime.${r}`)}
                </option>
              ))}
            </select>
          </label>
          <label className="flex items-center gap-2 self-end h-10 text-xs text-ojo-cream/70">
            <input type="checkbox" name="keeps_books" />
            {t("keeps_books")}
          </label>
          <label className="text-xs text-ojo-cream/70 grow">
            {t("reason")}
            <input
              name="reason"
              required
              minLength={REASON_MIN}
              maxLength={REASON_MAX}
              className={FIELD}
            />
          </label>
          <button
            type="submit"
            value="save"
            disabled={busy}
            className="h-9 px-4 rounded-full border text-xs disabled:opacity-50 border-ojo-gold/50 text-ojo-gold"
          >
            {t("tax_history_save")}
          </button>
          {canRemove && (
            <button
              type="submit"
              value="delete"
              disabled={busy}
              className="h-9 px-4 rounded-full border text-xs disabled:opacity-50 border-ojo-line text-ojo-cream/80"
            >
              {t("tax_history_remove")}
            </button>
          )}
        </form>
      )}
    </div>
  );
}
