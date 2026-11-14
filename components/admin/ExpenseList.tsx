import type { ReactNode } from "react";
import { getLocale, getTranslations } from "next-intl/server";
import ExpenseRow from "@/components/admin/ExpenseRow";
import { groupByCategory, nextPayment } from "@/lib/expense-categories-pure";
import { splitExpenses } from "@/lib/expenses-pure";
import { monthlyBurn } from "@/lib/finance-pure";
import type { Expense } from "@/lib/types";
import { formatMoney, toEcuadorDateKey } from "@/lib/utils";

/**
 * La lista de gastos fijos de Gastos → Restaurante y Hogar (R6b-2): los
 * vigentes con «Terminar o anular», y los anulados aparte, plegados, con su
 * motivo (nada se borra). F-214: los del restaurante van por rubro, con lo
 * que cuesta cada rubro al mes y el próximo pago de cada gasto.
 */
export default async function ExpenseList({
  rows,
  empty,
}: {
  rows: Expense[];
  empty: ReactNode;
}) {
  const t = await getTranslations("admin.expenses");
  const locale = await getLocale();
  const today = toEcuadorDateKey(new Date());
  const { active, voided } = splitExpenses(rows);
  const restaurant = active.some((r) => r.scope === "restaurante");
  const groups = restaurant ? groupByCategory(active) : [];
  return (
    <>
      <div className="mt-8 space-y-3">
        {active.length === 0 && empty}
        {restaurant
          ? groups.map((g) => (
              <section
                key={g.category}
                className="space-y-2"
                data-testid="expense-group"
                data-category={g.category}
              >
                <h3 className="flex items-baseline justify-between gap-3 pt-2 text-sm text-ojo-cream/80">
                  <span className="font-display text-lg text-ojo-cream">
                    {t(`form.categories.${g.category}`)}
                  </span>
                  <span className="text-xs text-ojo-muted">
                    {t("group_monthly", {
                      amount: formatMoney(monthlyBurn(g.rows, today), locale),
                    })}
                  </span>
                </h3>
                {g.rows.map((r) => (
                  <ExpenseRow
                    key={r.id}
                    row={r}
                    today={today}
                    next={nextPayment(r, today)}
                  />
                ))}
              </section>
            ))
          : active.map((r) => <ExpenseRow key={r.id} row={r} today={today} />)}
      </div>
      {voided.length > 0 && (
        <details
          className="mt-6 card-elevated rounded-3xl p-5"
          data-testid="expenses-voided"
        >
          <summary className="cursor-pointer font-display text-lg text-ojo-cream">
            {t("voided_title", { count: voided.length })}
          </summary>
          <p className="mt-2 text-xs text-ojo-cream/70">{t("voided_hint")}</p>
          <div className="mt-3 space-y-2">
            {voided.map((r) => (
              <ExpenseRow key={r.id} row={r} today={today} />
            ))}
          </div>
        </details>
      )}
    </>
  );
}
