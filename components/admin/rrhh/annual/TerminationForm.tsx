"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { failureMessage } from "@/lib/services/settings";
import { saveTermination, simulateTermination } from "@/lib/services/annual";
import {
  CAUSES_WITH_NOTE,
  TERMINATION_CAUSES,
  type TerminationCause,
  type TerminationSimulation,
  type TerminationsOverview,
} from "@/lib/annual-pure";
import { employeeName } from "@/lib/rrhh-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";
import TerminationLinesTable from "@/components/admin/rrhh/annual/TerminationLinesTable";

/** Largos de las notas (los valida también la base). */
const NOTE_MIN = 5;
const NOTE_MAX = 500;
const OVERRIDE_NOTE_MAX = 300;
const WARNING_MS = 10_000;

/**
 * Registrar la salida de una persona (G13). «Simular» muestra la
 * liquidación sin guardar nada; «Registrar» la guarda en borrador y cierra
 * la ficha (la fecha de salida, sin futuro). La base calcula y valida todo.
 */
export default function TerminationForm({
  data,
  preselected,
  today,
}: {
  data: TerminationsOverview;
  preselected: string | null;
  /** Hoy en Ecuador: no hay salidas futuras. */
  today: string;
}) {
  const t = useTranslations("admin.hr.annual");
  const router = useRouter();
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const [cause, setCause] = useState<TerminationCause>("resignation");
  const [preview, setPreview] = useState<TerminationSimulation | null>(null);
  const [override, setOverride] = useState("");

  function payload(form: HTMLFormElement) {
    const d = new FormData(form);
    const override = String(d.get("reference_override") ?? "");
    return {
      employee_id: String(d.get("employee_id") ?? ""),
      terminated_on: String(d.get("terminated_on") ?? ""),
      notice_on: String(d.get("notice_on") ?? "") || null,
      cause,
      cause_note: String(d.get("cause_note") ?? ""),
      options: {
        prev_d13_paid: d.get("prev_d13_paid") === "on",
        prev_d14_paid: d.get("prev_d14_paid") === "on",
        vacation_art74: d.get("vacation_art74") === "on",
        ...(override
          ? {
              reference_override: Number(override),
              override_note: String(d.get("override_note") ?? ""),
            }
          : {}),
      },
    };
  }

  async function simulate(form: HTMLFormElement) {
    const res = await simulateTermination(payload(form));
    const failure = failureMessage(res);
    if (failure) return void toast.error(failure);
    setPreview(res.result as unknown as TerminationSimulation);
  }

  async function save(form: HTMLFormElement) {
    // La fecha de una salida que se registra no es futura (simular, sí).
    const p = payload(form);
    if (p.terminated_on > today) return void toast.error(t("future_exit"));
    if (!(await ask({ message: t("save_confirm"), danger: true, okLabel: t("save") })))
      return;
    const r = await run(saveTermination(p), t("saved"));
    const res = r as { id?: string; warnings?: string[] } | null;
    (res?.warnings ?? []).forEach((w) => toast.warning(w, { duration: WARNING_MS }));
    if (res?.id) router.push(`/admin/rrhh/anual?vista=salidas&salida=${res.id}`);
  }

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="termination-form"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("new_title")}</h2>
      <form
        className="grid gap-3 sm:grid-cols-2"
        onSubmit={(ev) => {
          ev.preventDefault();
          void save(ev.currentTarget);
        }}
      >
        <label className="text-xs text-ojo-cream/70">
          {t("person")}
          <select
            name="employee_id"
            defaultValue={preselected ?? ""}
            required
            className={FIELD}
          >
            <option value="">—</option>
            {data.employees.map((e) => (
              <option key={e.id} value={e.id}>
                {employeeName(e)}
              </option>
            ))}
          </select>
        </label>
        <label className="text-xs text-ojo-cream/70">
          {t("terminated_on")}
          <input name="terminated_on" type="date" required className={FIELD} />
        </label>
        <label className="text-xs text-ojo-cream/70">
          {t("cause")}
          <select
            value={cause}
            onChange={(e) => setCause(e.target.value as TerminationCause)}
            className={FIELD}
          >
            {TERMINATION_CAUSES.map((c) => (
              <option key={c} value={c}>
                {t(`causes.${c}`)}
              </option>
            ))}
          </select>
        </label>
        {cause === "resignation" && (
          <label className="text-xs text-ojo-cream/70">
            {t("notice_on")}
            <input name="notice_on" type="date" max={today} className={FIELD} />
          </label>
        )}
        <label className="text-xs text-ojo-cream/70 sm:col-span-2">
          {t(CAUSES_WITH_NOTE.includes(cause) ? "cause_note_required" : "cause_note")}
          <input
            name="cause_note"
            required={CAUSES_WITH_NOTE.includes(cause)}
            minLength={CAUSES_WITH_NOTE.includes(cause) ? NOTE_MIN : undefined}
            maxLength={NOTE_MAX}
            className={FIELD}
          />
        </label>
        <fieldset className="sm:col-span-2 flex flex-wrap gap-4 text-xs text-ojo-cream/80">
          <legend className="sr-only">{t("options")}</legend>
          {(["prev_d13_paid", "prev_d14_paid", "vacation_art74"] as const).map((o) => (
            <label key={o} className="inline-flex items-center gap-2">
              <input type="checkbox" name={o} /> {t(`option_${o}`)}
            </label>
          ))}
        </fieldset>
        <label className="text-xs text-ojo-cream/70">
          {t("reference_override")}
          <input
            name="reference_override"
            type="number"
            min="0.01"
            step="0.01"
            value={override}
            onChange={(e) => setOverride(e.target.value)}
            className={FIELD}
          />
        </label>
        <label className="text-xs text-ojo-cream/70">
          {t("override_note")}
          <input
            name="override_note"
            required={override !== ""}
            minLength={override !== "" ? NOTE_MIN : undefined}
            maxLength={OVERRIDE_NOTE_MAX}
            title={t("override_note_required")}
            className={FIELD}
          />
        </label>
        <div className="sm:col-span-2 flex flex-wrap gap-2">
          <button
            type="button"
            disabled={busy}
            onClick={(ev) => {
              // Simular no guarda: basta la persona y la fecha (también futura).
              const form = ev.currentTarget.form;
              const d = form ? new FormData(form) : null;
              if (form && d?.get("employee_id") && d.get("terminated_on"))
                void simulate(form);
              else form?.reportValidity();
            }}
            className="h-10 px-5 rounded-full border border-ojo-gold/50 text-sm text-ojo-gold disabled:opacity-50"
          >
            {t("simulate")}
          </button>
          <button
            type="submit"
            disabled={busy}
            className="h-10 px-5 rounded-full bg-ojo-gold text-ojo-black text-sm font-medium disabled:opacity-50"
          >
            {t("save")}
          </button>
        </div>
      </form>
      {preview && (
        <div
          className="rounded-2xl border border-ojo-line p-4 space-y-3"
          data-testid="termination-preview"
        >
          <p className="text-xs text-ojo-cream/70">{t("preview_hint")}</p>
          <TerminationLinesTable
            lines={preview.lines}
            incomeTotal={preview.income_total}
            deductionTotal={preview.deduction_total}
            net={preview.net}
          />
          {[...preview.warnings, ...preview.notes].map((w, i) => (
            <p key={`${i}-${w}`} className="text-xs text-ojo-ember">
              {w}
            </p>
          ))}
        </div>
      )}
    </section>
  );
}
