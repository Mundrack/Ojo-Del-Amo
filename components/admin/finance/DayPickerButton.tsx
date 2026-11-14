"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { Calendar as CalIcon } from "lucide-react";
import { DayDetailModal } from "./lazy-modals";
import { toEcuadorDateKey } from "@/lib/utils";

/** Botón que abre un picker de fecha y luego el DayDetailModal para ese día.
 *  Se puede usar en /admin/ordenes para ver rápido el detalle de cualquier día. */
export default function DayPickerButton() {
  const t = useTranslations("admin.finance.day_picker");
  const todayKey = toEcuadorDateKey(new Date());
  const [selected, setSelected] = useState(todayKey);
  const [open, setOpen] = useState(false);

  function openToday() {
    setSelected(todayKey);
    setOpen(true);
  }
  function openSelected() {
    setOpen(true);
  }

  return (
    <>
      <div className="flex flex-wrap items-center gap-2">
        <button
          onClick={openToday}
          className="inline-flex items-center gap-2 rounded-full border border-ojo-gold text-ojo-gold hover:bg-ojo-gold hover:text-ojo-black px-4 py-2 text-sm font-medium transition-all"
        >
          <CalIcon className="w-4 h-4" />
          {t("today")}
        </button>
        <div className="inline-flex items-center gap-2 rounded-full border border-ojo-line px-2 py-1">
          <input
            type="date"
            aria-label={t("date_label")}
            value={selected}
            onChange={(e) => setSelected(e.target.value)}
            max={todayKey}
            className="bg-transparent text-xs text-ojo-cream focus:outline-none px-2 h-8"
          />
          <button
            onClick={openSelected}
            className="text-xs text-ojo-cream/80 hover:text-ojo-gold px-2 py-1 rounded-full border border-ojo-line hover:border-ojo-gold"
          >
            {t("view_day")}
          </button>
        </div>
      </div>
      {open && <DayDetailModal dateKey={selected} onClose={() => setOpen(false)} />}
    </>
  );
}
