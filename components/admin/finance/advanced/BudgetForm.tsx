"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { BUDGET_KINDS, type BudgetKind } from "@/lib/finance-advanced-pure";
import { saveBudget } from "@/lib/services/finance-budgets";
import { failureMessage } from "@/lib/services/settings";
import { formatMonthKey } from "@/lib/utils";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";

const FIELD =
  "mt-1 w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";

/**
 * El presupuesto del mes por rubro (H36): seis montos que la base guarda
 * uno a uno (`save_budget`); un campo vacío no se toca.
 */
export default function BudgetForm({
  month,
  budget,
}: {
  month: string;
  budget: Partial<Record<BudgetKind, number>>;
}) {
  const t = useTranslations("admin.finance.budget");
  const locale = useLocale();
  const { busy, refresh } = useRpcRunner();
  const [values, setValues] = useState<Record<BudgetKind, string>>(
    Object.fromEntries(
      BUDGET_KINDS.map((k) => [k, budget[k] == null ? "" : String(budget[k])])
    ) as Record<BudgetKind, string>
  );
  const [saving, setSaving] = useState(false);

  async function save() {
    setSaving(true);
    for (const kind of BUDGET_KINDS) {
      const raw = values[kind].trim();
      if (raw === "") continue;
      const failure = failureMessage(
        await saveBudget({ month: `${month}-01`, kind, amount: Number(raw) })
      );
      if (failure) {
        setSaving(false);
        return void toast.error(failure);
      }
    }
    setSaving(false);
    toast.success(t("saved"));
    refresh();
  }

  return (
    <form
      className="card-elevated rounded-3xl p-5 md:p-6 grid gap-3 sm:grid-cols-3 lg:grid-cols-6"
      data-testid="budget-form"
      onSubmit={(ev) => {
        ev.preventDefault();
        void save();
      }}
    >
      <h2 className="sm:col-span-3 lg:col-span-6 font-display text-xl text-ojo-cream">
        {t("form_title", { month: formatMonthKey(month, locale, "long") })}
      </h2>
      {BUDGET_KINDS.map((kind) => (
        <label key={kind} className="text-xs text-ojo-cream/70">
          {t(`kinds.${kind}`)}
          <input
            name={kind}
            type="number"
            step="0.01"
            min={0}
            value={values[kind]}
            onChange={(e) => setValues({ ...values, [kind]: e.target.value })}
            className={FIELD}
          />
        </label>
      ))}
      <button
        type="submit"
        disabled={busy || saving}
        className="sm:col-span-3 lg:col-span-6 h-10 rounded-full border border-ojo-gold/50 px-4 text-sm text-ojo-gold disabled:opacity-50"
      >
        {t("save")}
      </button>
    </form>
  );
}
