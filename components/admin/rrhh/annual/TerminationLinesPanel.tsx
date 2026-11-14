"use client";

import { useLocale, useTranslations } from "next-intl";
import { Trash2 } from "lucide-react";
import { formatMoney } from "@/lib/utils";
import { deleteTerminationLine, saveTerminationLine } from "@/lib/services/annual";
import type { TerminationLine } from "@/lib/annual-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

const NOTE_MIN = 3;
const NOTE_MAX = 300;

/**
 * Otros ingresos y descuentos a mano en una liquidación en borrador (G13):
 * cada uno con su nota (un descuento, con la autorización escrita). La base
 * recalcula los totales. Quitar una línea pregunta antes (G02b).
 */
export default function TerminationLinesPanel({
  terminationId,
  lines,
}: {
  terminationId: string;
  lines: TerminationLine[];
}) {
  const t = useTranslations("admin.hr.annual");
  const locale = useLocale();
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const manual = lines.filter((l) => l.source === "manual");

  async function remove(lineId: string) {
    if (!(await ask({ message: t("line_delete_confirm"), danger: true }))) return;
    await run(deleteTerminationLine(lineId), t("line_deleted"));
  }
  return (
    <div
      className="space-y-2 border-t border-ojo-line/60 pt-3"
      data-testid="termination-manual"
    >
      <p className="text-xs text-ojo-cream/70">{t("manual_title")}</p>
      <ul className="text-sm">
        {manual.map((l) => (
          <li key={l.id} className="flex items-center gap-2 py-1">
            <span className="flex-1 text-ojo-cream/85">
              {t(`concepts.${l.concept}`)} · {formatMoney(Number(l.amount), locale)}
              <span className="block text-xs text-ojo-cream/70">{l.note}</span>
            </span>
            <button
              type="button"
              disabled={busy}
              onClick={() => l.id && void remove(l.id)}
              className="p-1.5 text-ojo-cream/70 hover:text-ojo-ember disabled:opacity-50"
              aria-label={`${t("delete")}: ${t(`concepts.${l.concept}`)} · ${formatMoney(Number(l.amount), locale)}`}
            >
              <Trash2 className="w-4 h-4" />
            </button>
          </li>
        ))}
      </ul>
      <form
        className="grid gap-2 sm:grid-cols-4"
        onSubmit={(ev) => {
          ev.preventDefault();
          const form = ev.currentTarget;
          const d = new FormData(form);
          void run(
            saveTerminationLine({
              termination_id: terminationId,
              kind: String(d.get("kind") ?? ""),
              amount: Number(d.get("amount") ?? 0),
              note: String(d.get("note") ?? ""),
            }),
            t("line_saved")
          ).then((r) => r && form.reset());
        }}
      >
        <select name="kind" aria-label={t("line_kind")} className={FIELD}>
          {(["other_income", "discount"] as const).map((k) => (
            <option key={k} value={k}>
              {t(`concepts.${k}`)}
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
          minLength={NOTE_MIN}
          maxLength={NOTE_MAX}
          aria-label={t("line_note")}
          placeholder={t("line_note")}
          className={FIELD}
        />
        <button
          type="submit"
          disabled={busy}
          className="h-10 rounded-full border border-ojo-gold/50 text-xs text-ojo-gold disabled:opacity-50"
        >
          {t("add_line")}
        </button>
      </form>
    </div>
  );
}
