"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { formatDayKey, formatMoney } from "@/lib/utils";
import type { DayPoint } from "@/lib/finance";
import { DayDetailModal } from "./lazy-modals";

export default function DiarioTable({ points }: { points: DayPoint[] }) {
  const t = useTranslations("admin.finance.diary");
  const locale = useLocale();
  const [openDate, setOpenDate] = useState<string | null>(null);

  return (
    <>
      <div className="overflow-x-auto -mx-6">
        <table className="w-full text-sm min-w-[560px]">
          <thead>
            <tr className="text-left text-[10px] tracking-[0.2em] uppercase text-ojo-muted">
              <th className="py-3 px-6">{t("date")}</th>
              <th className="py-3 px-6 text-right">{t("revenue")}</th>
              <th className="py-3 px-6 text-right">{t("expenses")}</th>
              <th className="py-3 px-6 text-right">{t("net")}</th>
            </tr>
          </thead>
          <tbody>
            {[...points].reverse().map((p) => (
              <tr
                key={p.date}
                onClick={() => setOpenDate(p.date)}
                className="border-t border-ojo-line/60 hover:bg-ojo-graphite/40 cursor-pointer transition-colors"
              >
                <td className="py-3 px-6 text-ojo-cream capitalize">
                  {formatDayKey(p.date, locale, "short")}
                </td>
                <td className="py-3 px-6 text-right text-ojo-gold-soft tabular-nums">
                  {formatMoney(p.revenue, locale)}
                </td>
                <td className="py-3 px-6 text-right text-ojo-ember tabular-nums">
                  {formatMoney(p.expenses, locale)}
                </td>
                <td
                  className={`py-3 px-6 text-right font-medium tabular-nums ${
                    p.net >= 0 ? "text-ojo-ok" : "text-ojo-danger"
                  }`}
                >
                  {formatMoney(p.net, locale)}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <p className="mt-2 text-[11px] text-ojo-cream/65 px-6">{t("hint")}</p>

      {openDate && (
        <DayDetailModal dateKey={openDate} onClose={() => setOpenDate(null)} />
      )}
    </>
  );
}
