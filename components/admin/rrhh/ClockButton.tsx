"use client";

import { useLocale, useTranslations } from "next-intl";
import { Clock } from "lucide-react";
import { formatTime } from "@/lib/utils";
import { clockInOut } from "@/lib/services/rrhh";
import type { ClockStatus } from "@/lib/rrhh-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import HoursSummary from "@/components/admin/rrhh/HoursSummary";

/**
 * Marcar entrada o salida (G11). La hora la pone la base (`now()`), no el
 * navegador; aquí solo se pide y se muestra el mes de la propia persona.
 */
export default function ClockButton({ status }: { status: ClockStatus }) {
  const t = useTranslations("admin.hr.schedule");
  const locale = useLocale();
  const { busy, run } = useRpcRunner();
  const open = status.open_since ?? null;

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="clock"
    >
      <div className="flex flex-wrap items-center gap-4">
        <button
          type="button"
          disabled={busy}
          onClick={() =>
            void run(clockInOut(), open ? t("clocked_out") : t("clocked_in"))
          }
          className="inline-flex items-center gap-2 h-11 px-5 rounded-full bg-ojo-gold text-ojo-black text-sm font-medium disabled:opacity-50"
        >
          <Clock className="w-4 h-4" /> {open ? t("clock_out_now") : t("clock_in_now")}
        </button>
        <p className="text-sm text-ojo-cream/70">
          {open ? t("open_since", { time: formatTime(open, locale) }) : t("not_clocked")}
        </p>
      </div>
      {status.month && (
        <div className="space-y-2">
          <p className="text-xs text-ojo-cream/70">{t("my_month")}</p>
          <HoursSummary hours={status.month} />
        </div>
      )}
    </section>
  );
}
