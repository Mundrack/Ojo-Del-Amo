"use client";

import { useLocale, useTranslations } from "next-intl";
import { formatShortDate } from "@/lib/utils";
import { useRangeBreakdown } from "@/lib/finance-modal-data";
import type { FinanceMetric } from "@/lib/finance-modal-pure";
import FinanceModalShell from "./modal/FinanceModalShell";
import RangeBody from "./modal/RangeBody";

/** Mediodía de Ecuador: la fecha se lee igual en cualquier zona horaria. */
const NOON_EC = "T12:00:00-05:00";

/**
 * Desglose de ingresos, gastos o utilidad de un rango (H31a). Los números
 * salen de `finance_range_breakdown` (Postgres agrega todos los pedidos del
 * rango, sin el tope de 500 filas de antes) y los gastos recurrentes del
 * restaurante se reparten día por día en el navegador.
 */
export default function RangeBreakdownModal({
  fromKey,
  toKey,
  metric,
  title,
  onClose,
}: {
  fromKey: string;
  toKey: string;
  metric: FinanceMetric;
  title: string;
  onClose: () => void;
}) {
  const t = useTranslations("admin.finance.modal");
  const locale = useLocale();
  const state = useRangeBreakdown(fromKey, toKey);
  const metricLabel =
    metric === "revenue"
      ? t("revenue")
      : metric === "expenses"
        ? t("expenses")
        : t("profit");
  return (
    <FinanceModalShell
      kicker={t("range.kicker", { metric: metricLabel })}
      title={title}
      titleClassName="text-lg md:text-xl truncate"
      subtitle={t("range.dates", {
        from: formatShortDate(fromKey + NOON_EC, locale),
        to: formatShortDate(toKey + NOON_EC, locale),
      })}
      loading={state.status === "loading"}
      error={state.status === "error" ? state.message : null}
      onClose={onClose}
    >
      {state.status === "ready" && <RangeBody metric={metric} data={state.data} />}
    </FinanceModalShell>
  );
}
