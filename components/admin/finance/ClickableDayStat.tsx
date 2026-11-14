"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { DayDetailModal } from "./lazy-modals";

/** Tarjeta grande de métrica (Ingresos hoy / Gastos hoy / Neto hoy) que
 *  al hacer click abre el desglose completo del día correspondiente. */
export default function ClickableDayStat({
  dateKey,
  label,
  value,
  color,
  hint,
}: {
  dateKey: string;
  label: string;
  value: string;
  color: string;
  hint?: string;
}) {
  const t = useTranslations("admin.finance.stat");
  const [open, setOpen] = useState(false);
  return (
    <>
      <button
        onClick={() => setOpen(true)}
        className="card-elevated rounded-3xl p-6 text-left hover:border-ojo-gold/50 transition-all active:scale-[0.99] w-full"
      >
        <p className="text-xs tracking-[0.3em] uppercase text-ojo-muted">{label}</p>
        <p className={`mt-3 font-display text-3xl ${color}`}>{value}</p>
        <p className="mt-2 text-[10px] text-ojo-cream/65">{hint ?? t("tap_detail")}</p>
      </button>
      {open && <DayDetailModal dateKey={dateKey} onClose={() => setOpen(false)} />}
    </>
  );
}
