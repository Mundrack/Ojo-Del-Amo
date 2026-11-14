"use client";

import { useLocale, useTranslations } from "next-intl";
import { formatDayKey } from "@/lib/utils";
import { useDayDetail } from "@/lib/finance-modal-data";
import FinanceModalShell from "./modal/FinanceModalShell";
import DayBody from "./modal/DayBody";

/**
 * Detalle de un día de Finanzas (H31a): todos los pedidos no cancelados y las
 * compras del restaurante de `finance_day_detail`, más los gastos recurrentes
 * que caen ese día. Neto = ingresos − (stock + recurrentes); el hogar no entra.
 */
export default function DayDetailModal({
  dateKey,
  onClose,
}: {
  dateKey: string;
  onClose: () => void;
}) {
  const t = useTranslations("admin.finance.modal");
  const locale = useLocale();
  const state = useDayDetail(dateKey);
  return (
    <FinanceModalShell
      kicker={t("day.kicker")}
      title={formatDayKey(dateKey, locale)}
      titleClassName="text-xl md:text-2xl first-letter:uppercase"
      loading={state.status === "loading"}
      error={state.status === "error" ? state.message : null}
      onClose={onClose}
    >
      {state.status === "ready" && <DayBody data={state.data} />}
    </FinanceModalShell>
  );
}
