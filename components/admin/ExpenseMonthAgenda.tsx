import { getLocale, getTranslations } from "next-intl/server";
import { monthAgenda } from "@/lib/expense-categories-pure";
import type { Expense } from "@/lib/types";
import { formatMoney, formatShortDate, toEcuadorDateKey } from "@/lib/utils";

/**
 * «Lo que toca pagar este mes» en Gastos → Restaurante (F-214): de hoy a fin
 * de mes, por fecha, los gastos que caen un día fijo. Los que se reparten
 * cada día no tienen fecha y van en su rubro. Recibe todas las filas:
 * `nextPayment` ya deja fuera lo anulado y lo terminado, y un gasto que
 * empieza más adelante en el mes sí toca pagarlo (D57: `runningExpenses`
 * lo quitaría).
 */
export default async function ExpenseMonthAgenda({ rows }: { rows: Expense[] }) {
  const [t, locale] = await Promise.all([getTranslations("admin.expenses"), getLocale()]);
  const today = toEcuadorDateKey(new Date());
  const due = monthAgenda(rows, today);
  const total = due.reduce((s, x) => s + Number(x.expense.amount), 0);
  return (
    <section className="mt-6 card-elevated rounded-3xl p-5" data-testid="expense-agenda">
      <h3 className="font-display text-lg text-ojo-cream">{t("agenda_title")}</h3>
      {due.length === 0 ? (
        <p className="mt-2 text-sm text-ojo-cream/70">{t("agenda_empty")}</p>
      ) : (
        <>
          <ul className="mt-3 space-y-1.5 text-sm">
            {due.map(({ date, expense }) => (
              <li
                key={expense.id}
                className="flex justify-between gap-3 text-ojo-cream/85"
              >
                <span className="min-w-0 truncate">
                  <span className="text-ojo-gold">
                    {formatShortDate(`${date}T12:00:00-05:00`, locale)}
                  </span>{" "}
                  · {expense.name}
                </span>
                <span className="flex-none tabular-nums">
                  {formatMoney(expense.amount, locale)}
                </span>
              </li>
            ))}
          </ul>
          <p className="mt-3 text-xs text-ojo-cream/70">
            {t("agenda_total", { amount: formatMoney(total, locale) })}
          </p>
        </>
      )}
    </section>
  );
}
