"use client";

import { useState } from "react";
import { CalendarClock, CalendarX, Repeat } from "lucide-react";
import { useLocale, useTranslations } from "next-intl";
import { useRouter } from "next/navigation";
import { toast } from "sonner";
import ExpenseEndDialog from "@/components/admin/ExpenseEndDialog";
import { EXPENSE_CATEGORIES } from "@/lib/expense-categories-pure";
import {
  billDayLabel,
  expenseScheduleLabel,
  monthName,
  type ExpenseSchedule,
} from "@/lib/expense-schedule-pure";
import { setExpenseCategory } from "@/lib/services/expenses";
import { failureMessage } from "@/lib/services/settings";
import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { Expense } from "@/lib/types";
import { formatMoney, formatShortDate } from "@/lib/utils";

/** Un día `YYYY-MM-DD` a mediodía de Ecuador, para mostrarlo sin correrse de fecha. */
const atNoon = (day: string) => `${day}T12:00:00-05:00`;

export default function ExpenseRow({
  row,
  today,
  next = null,
}: {
  row: Expense;
  /** El día de hoy en Ecuador (YYYY-MM-DD), el mismo con que el servidor calculó `next`. */
  today: string;
  /** F-214: el próximo día de pago (lo calcula el servidor), o null si se reparte. */
  next?: string | null;
}) {
  // Todos sus textos usan claves desde B7.6; la frecuencia, la del formulario.
  const t = useTranslations("admin.expenses");
  const locale = useLocale();
  const tf = useTranslations("admin.expenses.form");
  const router = useRouter();
  const [ending, setEnding] = useState(false);
  const [saving, setSaving] = useState(false);
  // F-329: el día de pago (el anual, con su mes) y qué pasa con el gasto hoy.
  const bill = billDayLabel(row);
  const scheduleText = (s: ExpenseSchedule) =>
    s.kind === "spread"
      ? t("row.spread")
      : t(`row.${s.kind}`, { date: formatShortDate(atNoon(s.date), locale) });

  // F-214: cambiar el rubro (lo decide la base: set_expense_category).
  async function changeCategory(category: string) {
    setSaving(true);
    const supabase = await loadBrowserClient();
    const reply = await setExpenseCategory(supabase, row.id, category);
    setSaving(false);
    const failure = failureMessage(reply);
    if (failure) return toast.error(failure);
    router.refresh();
  }

  // R6b-2: un gasto anulado no se borra; queda con su motivo, sin acciones.
  if (row.voided_at)
    return (
      <div className="p-4 rounded-2xl border border-ojo-line/50 text-sm">
        <div className="flex justify-between gap-3">
          <p className="text-ojo-cream/70 truncate">{row.name}</p>
          <p className="text-ojo-cream/65 line-through">
            {formatMoney(row.amount, locale)}
          </p>
        </div>
        <p className="mt-1 text-xs text-ojo-muted">
          {t("voided_on", {
            date: formatShortDate(row.voided_at, locale),
            reason: row.void_reason ?? "",
          })}
        </p>
      </div>
    );

  return (
    <div className="p-4 rounded-2xl border border-ojo-line hover:border-ojo-gold/40 transition-colors">
      <div className="flex justify-between items-start gap-3">
        <div className="min-w-0 flex-1">
          <p className="text-ojo-cream truncate">{row.name}</p>
          <p className="text-xs text-ojo-muted mt-0.5 flex items-center gap-2 flex-wrap">
            <span className="inline-flex items-center gap-1">
              <Repeat className="w-3 h-3" />
              {t(`form.frequencies.${row.frequency}`)}
            </span>
            <span className="inline-flex items-center gap-1">
              <CalendarClock className="w-3 h-3" />
              {t("row.since", { date: formatShortDate(atNoon(row.start_date), locale) })}
              {row.end_date &&
                ` ${t("row.until", { date: formatShortDate(atNoon(row.end_date), locale) })}`}
            </span>
            {bill && (
              <span className="inline-flex items-center gap-1 text-ojo-gold">
                {bill.kind === "monthly"
                  ? t("row.bill_day", { day: bill.day })
                  : t("row.bill_day_yearly", {
                      day: bill.day,
                      month: monthName(bill.month, locale),
                    })}
              </span>
            )}
          </p>
          {row.scope === "restaurante" && (
            <p className="text-xs text-ojo-muted mt-1 flex items-center gap-2 flex-wrap">
              <span>{scheduleText(expenseScheduleLabel(row, today, next))}</span>
              <select
                value={row.category ?? "otros"}
                disabled={saving}
                onChange={(e) => void changeCategory(e.target.value)}
                aria-label={t("row.category", { name: row.name })}
                className="rounded-lg border border-ojo-line bg-transparent px-1.5 py-0.5 text-xs text-ojo-cream/80"
                data-testid="expense-row-category"
              >
                {EXPENSE_CATEGORIES.map((c) => (
                  <option key={c} value={c}>
                    {tf(`categories.${c}`)}
                  </option>
                ))}
              </select>
            </p>
          )}
          {row.notes && (
            <p className="text-xs text-ojo-cream/65 mt-1 italic">{row.notes}</p>
          )}
        </div>
        <div className="text-right flex-none flex flex-col items-end gap-2">
          <p className="font-display text-lg gradient-text-gold">
            {formatMoney(row.amount, locale)}
          </p>
          <button
            onClick={() => setEnding(true)}
            className="text-ojo-muted hover:text-ojo-ember"
            aria-label={t("end.open", { name: row.name })}
            data-testid="expense-end-open"
          >
            <CalendarX className="w-4 h-4" />
          </button>
        </div>
      </div>
      {ending && (
        <ExpenseEndDialog expense={row} open={ending} onClose={() => setEnding(false)} />
      )}
    </div>
  );
}
