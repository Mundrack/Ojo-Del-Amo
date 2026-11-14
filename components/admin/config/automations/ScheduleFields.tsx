"use client";

import { useTranslations } from "next-intl";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import {
  clockLabel,
  MONTHLY_MAX_DAY,
  parseClock,
  WEEKDAY_KEYS,
  type QuitoSchedule,
} from "@/lib/automations-pure";

const MONTH_DAYS = Array.from({ length: MONTHLY_MAX_DAY }, (_, i) => i + 1);

/**
 * La hora nueva de una tarea, en hora de Quito (fila 2.5): el día de la
 * semana o del mes cuando el tipo lo pide, y la hora. Debajo, cómo quedará
 * (o por qué no se puede). La conversión a UTC y la forma del horario las
 * decide `quitoToCron`; la base las vuelve a revisar.
 */
export default function ScheduleFields({
  value,
  onChange,
  preview,
  same = false,
  error,
}: {
  value: QuitoSchedule;
  onChange: (next: QuitoSchedule) => void;
  /** «Todos los días a las 05:00»: lo que quedará si se guarda. */
  preview: string | null;
  /** true si es la hora que ya tiene: en vez de «Quedará…», lo dice (y no se guarda). */
  same?: boolean;
  /** Por qué esa hora no se puede guardar. */
  error: string | null;
}) {
  const t = useTranslations("admin.config.automations.fields");
  const tw = useTranslations("admin.config.automations.weekdays");
  return (
    <div className="space-y-3" data-testid="schedule-fields">
      <div className="grid gap-3 sm:grid-cols-2">
        {value.kind === "weekly" && (
          <label className={LABEL}>
            {t("weekday")}
            <select
              value={value.weekday ?? 0}
              onChange={(e) => onChange({ ...value, weekday: Number(e.target.value) })}
              className={FIELD}
            >
              {WEEKDAY_KEYS.map((key, i) => (
                <option key={key} value={i}>
                  {tw(key)}
                </option>
              ))}
            </select>
          </label>
        )}
        {value.kind === "monthly" && (
          <label className={LABEL}>
            {t("day")}
            <select
              value={value.day ?? 1}
              onChange={(e) => onChange({ ...value, day: Number(e.target.value) })}
              className={FIELD}
            >
              {MONTH_DAYS.map((d) => (
                <option key={d} value={d}>
                  {d}
                </option>
              ))}
            </select>
          </label>
        )}
        <label className={LABEL}>
          {t("time")}
          <input
            type="time"
            step={60}
            required
            value={clockLabel(value)}
            onChange={(e) => {
              const clock = parseClock(e.target.value);
              if (clock) onChange({ ...value, ...clock });
            }}
            className={FIELD}
          />
        </label>
      </div>
      {error ? (
        <p role="alert" className="text-xs text-ojo-danger">
          {error}
        </p>
      ) : (
        preview && (
          <p
            aria-live="polite"
            data-testid="schedule-preview"
            className="text-xs text-ojo-cream/70"
          >
            {same ? t("same") : t("preview", { when: preview })}
          </p>
        )
      )}
    </div>
  );
}
