"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { formatNumber } from "@/lib/utils";
import { saveEmployeeLeave } from "@/lib/services/rrhh";
import { LEAVE_KINDS } from "@/lib/rrhh-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

/** Duración de los avisos de la ley, para que se alcancen a leer. */
const WARNING_MS = 10_000;

/**
 * Registrar una novedad (G11). Quién paga depende del tipo: las opciones
 * vienen de la base (leave_payers) y la primera es la omisión, la misma que
 * toma save_employee_leave si no se elige. Para la enfermedad es el reparto
 * de la ley (los primeros días el empleador y desde el siguiente el IESS,
 * D65), y su etiqueta lo dice con los días vigentes. Si es mixta, pide qué
 * parte paga el empleador (la maternidad toma la parte legal vigente si se
 * deja vacío). La base valida las fechas, que no se cruce con otra y parte
 * sola la enfermedad que paga el IESS; sus avisos se muestran tal cual.
 */
export default function LeaveForm({
  employeeId,
  payers,
  maternityPct,
  sickDays,
}: {
  employeeId: string;
  /** Quién puede pagar cada tipo (el primero es la omisión, D65). */
  payers: Record<string, string[]>;
  /** La parte de la maternidad que paga el empleador, vigente. */
  maternityPct: number | null;
  /** Los primeros días de una enfermedad que paga el empleador, vigentes (D65). */
  sickDays: number | null;
}) {
  const t = useTranslations("admin.hr.schedule");
  const locale = useLocale();
  const { busy, run } = useRpcRunner();
  const [kind, setKind] = useState<string>(LEAVE_KINDS[0]);
  const options = payers[kind] ?? [];
  const [paidBy, setPaidBy] = useState<string>(options[0] ?? "");
  const pickKind = (k: string) => {
    setKind(k);
    setPaidBy((payers[k] ?? [])[0] ?? "");
  };
  /** Quién paga; la enfermedad con el IESS dice el reparto con sus días (D65). */
  const payerLabel = (k: string) =>
    kind === "enfermedad" && k === "iess" && sickDays !== null
      ? t("sick_split", { days: sickDays, next: sickDays + 1 })
      : t(`paid.${k}`);

  return (
    <form
      className="grid gap-2 sm:grid-cols-2"
      onSubmit={(ev) => {
        ev.preventDefault();
        const form = ev.currentTarget;
        const d = new FormData(form);
        const pct = String(d.get("employer_pct") ?? "");
        void run(
          saveEmployeeLeave({
            employee_id: employeeId,
            kind,
            starts_on: String(d.get("starts_on") ?? ""),
            ends_on: String(d.get("ends_on") ?? ""),
            paid_by: paidBy,
            employer_pct: paidBy === "mixto" && pct ? Number(pct) : null,
            note: String(d.get("note") ?? ""),
          }),
          t("leave_saved")
        ).then((r) => {
          ((r as { warnings?: string[] } | null)?.warnings ?? []).forEach((w) =>
            toast.warning(w, { duration: WARNING_MS })
          );
          if (r) {
            form.reset();
            pickKind(LEAVE_KINDS[0]);
          }
        });
      }}
    >
      <select
        name="kind"
        value={kind}
        onChange={(e) => pickKind(e.target.value)}
        aria-label={t("kind")}
        className={FIELD}
      >
        {LEAVE_KINDS.map((k) => (
          <option key={k} value={k}>
            {t(`leave.${k}`)}
          </option>
        ))}
      </select>
      <select
        name="paid_by"
        value={paidBy}
        onChange={(e) => setPaidBy(e.target.value)}
        aria-label={t("paid_by")}
        className={FIELD}
      >
        {options.map((k) => (
          <option key={k} value={k}>
            {payerLabel(k)}
          </option>
        ))}
      </select>
      {paidBy === "mixto" && (
        <label className="text-xs text-ojo-cream/70 sm:col-span-2">
          {t("employer_pct")}
          <input
            name="employer_pct"
            type="number"
            min={0}
            max={100}
            step="0.01"
            placeholder={
              kind === "maternidad" && maternityPct !== null
                ? t("employer_pct_hint", {
                    pct: formatNumber(Number(maternityPct), locale),
                  })
                : undefined
            }
            className={FIELD}
          />
        </label>
      )}
      <input
        name="starts_on"
        type="date"
        required
        aria-label={t("starts_on")}
        className={FIELD}
      />
      <input
        name="ends_on"
        type="date"
        required
        aria-label={t("ends_on")}
        className={FIELD}
      />
      <input
        name="note"
        aria-label={t("leave_note")}
        placeholder={t("leave_note")}
        className={`${FIELD} sm:col-span-2`}
      />
      <button
        type="submit"
        disabled={busy}
        className="sm:col-span-2 h-10 rounded-full border border-ojo-gold/50 text-xs text-ojo-gold disabled:opacity-50"
      >
        {t("add_leave")}
      </button>
    </form>
  );
}
