"use client";

import { useLocale, useTranslations } from "next-intl";
import { coverageTone, type Requirement } from "@/lib/inventory-pure";
import { cn, formatNumber } from "@/lib/utils";

const TONE = {
  ok: "text-ojo-ok",
  warn: "text-ojo-warn",
  danger: "text-ojo-danger",
} as const;
/** Decimales de las cantidades de la tabla. */
const DECIMALS = 2;

/** Stock necesario para cumplir los objetivos que se están editando. */
export default function RequirementsTable({ rows }: { rows: Requirement[] }) {
  const t = useTranslations("admin.inventory.production");
  const locale = useLocale();
  if (rows.length === 0) return null;
  const amount = (n: number, unit: string) =>
    t("amount", { amount: formatNumber(n, locale, DECIMALS, DECIMALS), unit });
  return (
    <div className="mt-8 rounded-2xl border border-ojo-gold/30 bg-ojo-gold/5 p-4 md:p-5">
      <h3 className="font-display text-lg text-ojo-cream mb-3">{t("required_title")}</h3>
      <div className="overflow-x-auto -mx-4 md:mx-0">
        <table className="w-full text-sm min-w-[520px]">
          <thead>
            <tr className="text-left text-[10px] tracking-[0.2em] uppercase text-ojo-muted">
              <th className="py-2 px-3">{t("col_ingredient")}</th>
              <th className="py-2 px-3 text-right">{t("col_needed")}</th>
              <th className="py-2 px-3 text-right">{t("col_stock")}</th>
              <th className="py-2 px-3 text-right">{t("col_missing")}</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.id} className="border-t border-ojo-line/60">
                <td className="py-2 px-3 text-ojo-cream">{r.name ?? t("unknown")}</td>
                <td className="py-2 px-3 text-right text-ojo-cream/80">
                  {amount(r.needed, r.unit)}
                </td>
                <td
                  className={cn("py-2 px-3 text-right", TONE[coverageTone(r.coverage)])}
                >
                  {amount(r.current, r.unit)}
                </td>
                <td className="py-2 px-3 text-right text-ojo-ember">
                  {r.missing > 0 ? amount(r.missing, r.unit) : t("none")}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
