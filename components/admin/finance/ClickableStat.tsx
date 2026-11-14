"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { RangeBreakdownModal } from "./lazy-modals";

type Metric = "revenue" | "expenses" | "net";

/** Card de métrica simple (sin comparación) que abre el modal de
 *  desglose del rango correspondiente al hacer click. */
export default function ClickableStat({
  label,
  value,
  hint,
  accent,
  fromKey,
  toKey,
  metric,
  title,
}: {
  label: string;
  value: string;
  hint?: string;
  accent?: string;
  fromKey: string;
  toKey: string;
  metric: Metric;
  title: string;
}) {
  const t = useTranslations("admin.finance.stat");
  const [open, setOpen] = useState(false);
  return (
    <>
      <button
        onClick={() => setOpen(true)}
        className="relative overflow-hidden card-elevated rounded-3xl p-6 text-left hover:border-ojo-gold/50 transition-all active:scale-[0.99] w-full"
      >
        <div
          className={`absolute -top-16 -right-16 w-40 h-40 rounded-full bg-gradient-to-br ${accent ?? "from-ojo-gold/30"} to-transparent blur-2xl opacity-70`}
        />
        <p className="relative text-xs tracking-[0.3em] uppercase text-ojo-muted">
          {label}
        </p>
        <p className="relative mt-3 font-display text-3xl md:text-4xl text-ojo-cream">
          {value}
        </p>
        {hint && <p className="relative mt-2 text-xs text-ojo-cream/70">{hint}</p>}
        <p className="relative mt-2 text-[10px] text-ojo-cream/65">
          {t("tap_breakdown")}
        </p>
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
