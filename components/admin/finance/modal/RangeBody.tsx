"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { formatMoney, formatPercent } from "@/lib/utils";
import {
  modalTotals,
  sharePct,
  type FinanceMetric,
  type GroupBy,
  type ModalTotals,
} from "@/lib/finance-modal-pure";
import type { RangeData } from "@/lib/finance-modal-data";
import {
  BoxHeader,
  GroupChips,
  GroupIcon,
  Metric,
  RecurringList,
  useEnumLabel,
} from "./ModalAtoms";

const FULL_PCT = 100;

/**
 * Cuerpo del desglose de un rango (H31a): la fórmula de la métrica, las tres
 * cifras y, según la métrica, el reparto de los ingresos y los gastos. Los
 * pedidos vienen agregados de Postgres, así que no hay tope de filas.
 */
export default function RangeBody({
  metric,
  data,
}: {
  metric: FinanceMetric;
  data: RangeData;
}) {
  const t = useTranslations("admin.finance.modal");
  const b = data.breakdown;
  const totals = modalTotals(b.revenue, b.stock, data.recurring.total);
  return (
    <>
      <div className="rounded-2xl border border-ojo-gold/30 bg-ojo-gold/5 p-4">
        <p className="text-[10px] tracking-[0.3em] uppercase text-ojo-gold">
          {t("formula")}
        </p>
        <p className="mt-1 text-sm text-ojo-cream">{t(`range.formula_${metric}`)}</p>
      </div>
      <div className="grid gap-3 sm:grid-cols-3">
        <Metric
          label={t("revenue")}
          value={totals.revenue}
          active={metric === "revenue"}
          tone="pos"
        />
        <Metric
          label={t("expenses")}
          value={totals.expenses}
          active={metric === "expenses"}
          tone="neg"
        />
        <Metric
          label={t("profit")}
          value={totals.net}
          active={metric === "net"}
          tone={totals.net >= 0 ? "pos" : "neg"}
        />
      </div>
      {metric !== "expenses" && <RangeRevenue data={data} />}
      {metric !== "revenue" && <RangeExpenses data={data} totals={totals} />}
    </>
  );
}

function RangeRevenue({ data }: { data: RangeData }) {
  const t = useTranslations("admin.finance.modal");
  const locale = useLocale();
  const label = useEnumLabel();
  const [by, setBy] = useState<GroupBy>("type");
  const b = data.breakdown;
  const groups = by === "type" ? b.byType : b.byPayment;
  return (
    <section>
      <div className="flex items-center justify-between gap-3 mb-3">
        <h3 className="font-display text-lg text-ojo-cream">
          {t("range.orders_title", { count: b.orders })}
        </h3>
        <GroupChips value={by} onChange={setBy} />
      </div>
      {groups.length === 0 ? (
        <p className="text-sm text-ojo-cream/65 py-4 text-center">
          {t("range.no_orders")}
        </p>
      ) : (
        <div className="space-y-2">
          {groups.map((g) => {
            const share = sharePct(g.total, b.revenue);
            return (
              <div key={g.key} className="rounded-2xl border border-ojo-line p-3">
                <div className="flex items-center justify-between">
                  <div className="flex items-center gap-2 min-w-0">
                    <GroupIcon by={by} value={g.key} />
                    <span className="text-sm text-ojo-cream truncate">
                      {label(by, g.key)}
                    </span>
                    <span className="text-xs text-ojo-cream/65">· {g.orders}</span>
                  </div>
                  <div className="text-right">
                    <span className="font-display text-base gradient-text-gold tabular-nums">
                      {formatMoney(g.total, locale)}
                    </span>
                    <span className="ml-2 text-[11px] text-ojo-cream/65">
                      {formatPercent(share, locale)}
                    </span>
                  </div>
                </div>
                <div className="mt-2 h-1 rounded-full bg-ojo-line overflow-hidden">
                  <div
                    className="h-full bg-ojo-gold"
                    style={{ width: `${Math.min(FULL_PCT, share)}%` }}
                  />
                </div>
              </div>
            );
          })}
        </div>
      )}
    </section>
  );
}

function RangeExpenses({ data, totals }: { data: RangeData; totals: ModalTotals }) {
  const t = useTranslations("admin.finance.modal");
  const locale = useLocale();
  return (
    <section>
      <h3 className="font-display text-lg text-ojo-cream mb-3">
        {t("range.expenses_title", { amount: formatMoney(totals.expenses, locale) })}
      </h3>
      <div className="space-y-3">
        <div className="rounded-2xl border border-ojo-line p-3">
          <div className="flex items-center justify-between">
            <span className="text-sm text-ojo-cream">
              {t("stock_count", { count: data.breakdown.purchases })}
            </span>
            <span className="font-display text-base text-ojo-cream tabular-nums">
              {formatMoney(totals.stock, locale)}
            </span>
          </div>
          <p className="text-[11px] text-ojo-cream/65 mt-1">{t("range.stock_hint")}</p>
        </div>
        <div className="rounded-2xl border border-ojo-line overflow-hidden">
          <BoxHeader
            label={t("range.recurring_count", { count: data.recurring.items.length })}
            amount={totals.recurring}
          />
          <RecurringList items={data.recurring.items} empty={t("range.no_recurring")} />
        </div>
      </div>
    </section>
  );
}
