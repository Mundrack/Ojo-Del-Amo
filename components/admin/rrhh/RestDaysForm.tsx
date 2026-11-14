"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { saveEmployeeRestDays } from "@/lib/services/rrhh";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";

const WEEKDAYS = [1, 2, 3, 4, 5, 6, 7] as const;
const MAX_REST_DAYS = 2;

/**
 * Los días de descanso de la persona (G11, CT art. 52). Lo que se trabaja en
 * ellos o en un feriado es extraordinario; la base avisa si el descanso no
 * es sábado y domingo (horario especial) o si no son dos días seguidos.
 */
export default function RestDaysForm({
  employeeId,
  restDays,
  canManage,
}: {
  employeeId: string;
  restDays: number[];
  canManage: boolean;
}) {
  const t = useTranslations("admin.hr.schedule");
  const { busy, run } = useRpcRunner();
  const [days, setDays] = useState<number[]>(restDays);

  function toggle(d: number) {
    setDays((prev) =>
      prev.includes(d)
        ? prev.filter((x) => x !== d)
        : prev.length < MAX_REST_DAYS
          ? [...prev, d].sort()
          : prev
    );
  }

  return (
    <fieldset className="space-y-2" data-testid="rest-days">
      <legend className="text-sm text-ojo-cream/80">{t("rest_title")}</legend>
      <p className="text-xs text-ojo-cream/70">{t("rest_hint")}</p>
      <div className="flex flex-wrap items-center gap-2">
        {WEEKDAYS.map((d) => (
          <label
            key={d}
            className="inline-flex items-center gap-1.5 rounded-full border border-ojo-line/70 px-3 py-1 text-xs text-ojo-cream/80"
          >
            <input
              type="checkbox"
              checked={days.includes(d)}
              disabled={!canManage || busy}
              onChange={() => toggle(d)}
            />
            {t(`weekdays.${d}`)}
          </label>
        ))}
        {canManage && (
          <button
            type="button"
            disabled={busy || days.length === 0}
            onClick={() =>
              void run(
                saveEmployeeRestDays({ employee_id: employeeId, rest_days: days }),
                t("rest_saved")
              ).then((r) =>
                ((r as { warnings?: string[] } | null)?.warnings ?? []).forEach((w) =>
                  toast.warning(w, { duration: 10_000 })
                )
              )
            }
            className="h-8 px-4 rounded-full border border-ojo-gold/50 text-xs text-ojo-gold disabled:opacity-50"
          >
            {t("save_rest")}
          </button>
        )}
      </div>
    </fieldset>
  );
}
