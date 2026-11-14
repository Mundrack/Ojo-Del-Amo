"use client";

import { useLocale, useTranslations } from "next-intl";
import { Trash2 } from "lucide-react";
import { formatMoney } from "@/lib/utils";
import { deletePayrollAdjustment, savePayrollAdjustment } from "@/lib/services/rrhh";
import { employeeName } from "@/lib/rrhh-pure";
import { PAYROLL_ADJUSTMENT_KINDS, type PayrollRunDetail } from "@/lib/payroll-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

/**
 * Bonos, anticipos, descuentos autorizados por escrito, multas del
 * reglamento interno y décimos de meses anteriores (G12), solo en borrador.
 * Cada cambio recalcula la nómina en la base; la multa no pasa del tope
 * legal (lo recorta la base). Cada ajuste trae el nombre de su persona,
 * aunque ya no entre en la nómina (entonces bloquea hasta quitarlo).
 * Quitar uno pregunta antes (G02b).
 */
export default function PayrollAdjustmentsPanel({ data }: { data: PayrollRunDetail }) {
  const t = useTranslations("admin.hr.payroll");
  const locale = useLocale();
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const editable = data.run.status === "draft" && data.can_review;

  async function remove(id: string, name: string) {
    const message = t("adjustment_delete_confirm", { name });
    if (!(await ask({ message, danger: true }))) return;
    await run(deletePayrollAdjustment(id), t("adjustment_deleted"));
  }

  if (!editable && data.adjustments.length === 0) return null;
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="payroll-adjustments"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("adjustments_title")}</h2>
      <ul className="divide-y divide-ojo-line/60 text-sm">
        {data.adjustments.map((a) => (
          <li key={a.id} className="py-2 flex items-center gap-2">
            <span className="flex-1 text-ojo-cream/85">
              {employeeName(a)} · {t(`kinds.${a.kind}`)} ·{" "}
              {formatMoney(Number(a.amount), locale)}
              <span className="block text-xs text-ojo-cream/70">{a.note}</span>
            </span>
            {editable && (
              <button
                type="button"
                disabled={busy}
                onClick={() => void remove(a.id, employeeName(a))}
                className="p-1.5 text-ojo-cream/70 hover:text-ojo-ember disabled:opacity-50"
                aria-label={`${t("delete")}: ${employeeName(a)} · ${t(`kinds.${a.kind}`)}`}
              >
                <Trash2 className="w-4 h-4" />
              </button>
            )}
          </li>
        ))}
      </ul>
      {editable && (
        <form
          className="grid gap-2 sm:grid-cols-5"
          onSubmit={(ev) => {
            ev.preventDefault();
            const form = ev.currentTarget;
            const d = new FormData(form);
            void run(
              savePayrollAdjustment({
                run_id: data.run.id,
                employee_id: String(d.get("employee_id") ?? ""),
                kind: String(d.get("kind") ?? ""),
                amount: Number(d.get("amount") ?? 0),
                note: String(d.get("note") ?? ""),
              }),
              t("adjustment_saved")
            ).then((r) => r && form.reset());
          }}
        >
          <select name="employee_id" required aria-label={t("person")} className={FIELD}>
            {data.employees.map((e) => (
              <option key={e.id} value={e.id}>
                {employeeName(e)}
              </option>
            ))}
          </select>
          <select name="kind" aria-label={t("kind")} className={FIELD}>
            {PAYROLL_ADJUSTMENT_KINDS.map((k) => (
              <option key={k} value={k}>
                {t(`kinds.${k}`)}
              </option>
            ))}
          </select>
          <input
            name="amount"
            type="number"
            min="0.01"
            step="0.01"
            required
            aria-label={t("amount")}
            placeholder={t("amount")}
            className={FIELD}
          />
          <input
            name="note"
            required
            minLength={3}
            aria-label={t("adjustment_note")}
            placeholder={t("adjustment_note")}
            className={FIELD}
          />
          <button
            type="submit"
            disabled={busy}
            className="h-10 rounded-full border border-ojo-gold/50 text-xs text-ojo-gold disabled:opacity-50"
          >
            {t("add_adjustment")}
          </button>
        </form>
      )}
    </section>
  );
}
