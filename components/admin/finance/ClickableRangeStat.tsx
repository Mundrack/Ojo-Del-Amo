"use client";

import { useState } from "react";
import { ArrowDown, ArrowUp } from "lucide-react";
import { useLocale, useTranslations } from "next-intl";
import { formatMoney, formatPercent } from "@/lib/utils";
import { RangeBreakdownModal } from "./lazy-modals";

type Metric = "revenue" | "expenses" | "net";

/** BigCompare pero clicable: al pulsarlo abre el modal con el desglose
 *  del rango correspondiente para esa métrica. */
export default function ClickableRangeStat({
  label,
  current,
  previous,
  delta,
  positiveIsGood,
  color,
  fromKey,
  toKey,
  metric,
  title,
}: {
  label: string;
  current: number;
  previous: number;
  delta: number;
  positiveIsGood: boolean;
  color: string;
  fromKey: string;
  toKey: string;
  metric: Metric;
  title: string;
}) {
  const t = useTranslations("admin.finance.stat");
  const locale = useLocale();
  const [open, setOpen] = useState(false);
  const up = delta > 0.05;
  const down = delta < -0.05;
  const good = (up && positiveIsGood) || (down && !positiveIsGood);
  const bad = (down && positiveIsGood) || (up && !positiveIsGood);
  const deltaColor = good ? "text-ojo-ok" : bad ? "text-ojo-danger" : "text-ojo-cream/70";
  const Arrow = up ? ArrowUp : down ? ArrowDown : null;

  return (
    <>
      <button
        onClick={() => setOpen(true)}
        className="card-elevated rounded-3xl p-6 text-left hover:border-ojo-gold/50 transition-all active:scale-[0.99] w-full"
      >
        <p className="text-xs tracking-[0.3em] uppercase text-ojo-muted">{label}</p>
        <p className={`mt-3 font-display text-3xl ${color}`}>
          {formatMoney(current, locale)}
        </p>
        <div className="mt-2 flex items-center justify-between text-xs">
          <span className="text-ojo-cream/65">
            {t("before", { amount: formatMoney(previous, locale) })}
          </span>
          <span className={`inline-flex items-center gap-1 ${deltaColor}`}>
            {Arrow && <Arrow className="w-3 h-3" />}
            {formatPercent(Math.abs(delta), locale)}
          </span>
        </div>
        <p className="mt-2 text-[10px] text-ojo-cream/65">{t("tap_breakdown")}</p>
      </button>
      {open && (
        <RangeBreakdownModal
          fromKey={fromKey}
          toKey={toKey}
          metric={metric}
          title={title}
          onClose={() => setOpen(false)}
        />
      )}
    </>
  );
}
