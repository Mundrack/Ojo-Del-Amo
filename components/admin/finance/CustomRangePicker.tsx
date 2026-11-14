"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";

/** Los atajos de rango, en días. */
const PRESET_DAYS = [7, 14, 30, 60, 90] as const;

/** Finanzas → Comparativo: un rango de fechas a mano o con un atajo de días. */
export default function CustomRangePicker({
  initialFrom,
  initialTo,
}: {
  initialFrom: string;
  initialTo: string;
}) {
  const t = useTranslations("admin.finance.range");
  const router = useRouter();
  const [from, setFrom] = useState(initialFrom);
  const [to, setTo] = useState(initialTo);

  function apply() {
    if (!from || !to) return toast.error(t("both_dates"));
    if (from > to) return toast.error(t("from_after_to"));
    router.push(`/admin/finanzas/comparativo?modo=custom&desde=${from}&hasta=${to}`);
  }

  function preset(days: number) {
    const today = new Date();
    const utc = new Date(today.getTime() - today.getTimezoneOffset() * 60000);
    const toKey = utc.toISOString().slice(0, 10);
    const fromDate = new Date(utc);
    fromDate.setUTCDate(fromDate.getUTCDate() - (days - 1));
    const fromKey = fromDate.toISOString().slice(0, 10);
    setFrom(fromKey);
    setTo(toKey);
    router.push(
      `/admin/finanzas/comparativo?modo=custom&desde=${fromKey}&hasta=${toKey}`
    );
  }

  return (
    <div className="rounded-2xl border border-ojo-line p-4 space-y-3">
      <p className="text-[10px] tracking-[0.3em] uppercase text-ojo-gold">{t("title")}</p>
      <div className="grid gap-3 sm:grid-cols-[1fr_1fr_auto] items-end">
        <label className="block">
          <span className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block">
            {t("from")}
          </span>
          <input
            type="date"
            value={from}
            onChange={(e) => setFrom(e.target.value)}
            className="input"
          />
        </label>
        <label className="block">
          <span className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block">
            {t("to")}
          </span>
          <input
            type="date"
            value={to}
            onChange={(e) => setTo(e.target.value)}
            className="input"
          />
        </label>
        <button
          onClick={apply}
          className="h-11 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-5 text-sm font-medium"
        >
          {t("apply")}
        </button>
      </div>
      <div className="flex flex-wrap gap-2 pt-1">
        {PRESET_DAYS.map((days) => (
          <PresetBtn key={days} onClick={() => preset(days)}>
            {t("last_days", { days })}
          </PresetBtn>
        ))}
      </div>
      <p className="text-[11px] text-ojo-cream/65">{t("compare_hint")}</p>
    </div>
  );
}

function PresetBtn({
  onClick,
  children,
}: {
  onClick: () => void;
  children: React.ReactNode;
}) {
  return (
    <button
      onClick={onClick}
      className="px-3 py-1.5 rounded-full text-[11px] border border-ojo-line text-ojo-cream/70 hover:border-ojo-gold hover:text-ojo-gold"
    >
      {children}
    </button>
  );
}
