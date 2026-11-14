"use client";

import { useId, useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import { toast } from "sonner";
import FieldMessage from "@/components/admin/FieldMessage";
import HoursRangeInputs from "@/components/admin/config/HoursRangeInputs";
import { useFieldErrors } from "@/lib/use-field-errors";
import { failureMessage, saveHolidayHours } from "@/lib/services/settings";
import {
  HOLIDAY_MODES,
  holidayDraftError,
  holidayOutcome,
  holidayPayload,
  type HolidayDraft,
  type HolidayHours,
  type HolidayMode,
} from "@/lib/holiday-hours-pure";
import { formatLongDateKey, formatWeekdayName } from "@/lib/utils";

/** Lo que se edita al empezar: lo guardado, o el horario de ese día como sugerencia. */
function initialDraft(h: HolidayHours): HolidayDraft {
  return h.mode === "open"
    ? { mode: "open", opens: h.opens, closes: h.closes }
    : { mode: h.mode, opens: h.regular.opens ?? "", closes: h.regular.closes ?? "" };
}

/**
 * Un feriado de Configuración → Negocio (D125): como los demás feriados,
 * abrimos (con las mismas dos horas del horario de la semana) o cerramos. Se
 * guarda solo, con su botón (`save_holiday_hours`, que valida todo otra vez);
 * debajo dice qué pasa ese día con lo elegido.
 */
export default function HolidayHoursRow({
  holiday,
  defaultClosed,
}: {
  holiday: HolidayHours;
  defaultClosed: boolean;
}) {
  const t = useTranslations("admin.config.business.holiday_list");
  const locale = useLocale();
  const router = useRouter();
  const errors = useFieldErrors();
  const dayId = useId();
  const [draft, setDraft] = useState<HolidayDraft>(() => initialDraft(holiday));
  const [saving, setSaving] = useState(false);
  const changed =
    draft.mode !== holiday.mode ||
    (draft.mode === "open" &&
      (draft.opens !== holiday.opens || draft.closes !== holiday.closes));
  const outcome = holidayOutcome(holiday, draft, defaultClosed);

  async function save() {
    const missing = holidayDraftError(draft);
    if (missing) return errors.show(missing, t("invalid_hours"));
    setSaving(true);
    const failure = failureMessage(
      await saveHolidayHours(holidayPayload(holiday.day, draft))
    );
    setSaving(false);
    if (failure) return void toast.error(failure);
    toast.success(t("saved"));
    router.refresh();
  }

  return (
    <div
      role="group"
      aria-labelledby={dayId}
      className="rounded-2xl border border-ojo-line/60 p-3"
      data-testid="holiday-row"
      data-day={holiday.day}
    >
      <div className="flex flex-wrap items-center gap-2 text-sm">
        <span id={dayId} className="text-ojo-cream first-letter:uppercase">
          {t("day_label", {
            weekday: formatWeekdayName(holiday.weekday, locale),
            date: formatLongDateKey(holiday.day, locale),
          })}
        </span>
        <span className="rounded-full border border-ojo-line px-2 py-0.5 text-[11px] text-ojo-cream/70">
          {holiday.national ? t("national") : t("local")}
        </span>
      </div>
      <div className="mt-2 grid grid-cols-2 sm:grid-cols-[minmax(0,1fr)_auto_auto_auto] items-center gap-3 text-sm">
        <select
          aria-label={t("mode_label")}
          value={draft.mode}
          onChange={(e) =>
            setDraft((d) => ({ ...d, mode: e.target.value as HolidayMode }))
          }
          className="col-span-2 sm:col-span-1 h-10 w-full min-w-0 rounded-lg border border-ojo-line bg-transparent px-2 text-ojo-cream focus:border-ojo-gold focus:outline-none"
          data-testid="holiday-mode"
        >
          {HOLIDAY_MODES.map((mode) => (
            <option key={mode} value={mode}>
              {t(`mode_${mode}`)}
            </option>
          ))}
        </select>
        {draft.mode === "open" && (
          <HoursRangeInputs
            opens={draft.opens}
            closes={draft.closes}
            onOpens={(opens) => setDraft((d) => ({ ...d, opens }))}
            onCloses={(closes) => setDraft((d) => ({ ...d, closes }))}
            opensField={errors.field("opens")}
            closesField={errors.field("closes")}
          />
        )}
        <button
          type="button"
          onClick={() => void save()}
          disabled={!changed || saving}
          className="col-span-2 sm:col-span-1 inline-flex items-center justify-center gap-2 rounded-full border border-ojo-gold/60 px-4 py-2 text-sm text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-40"
          data-testid="holiday-save"
        >
          {saving && <Loader2 className="h-4 w-4 animate-spin" aria-hidden />}
          {t("save")}
        </button>
      </div>
      <FieldMessage message={errors.message("opens") ?? errors.message("closes")} />
      <p className="mt-1 text-xs text-ojo-cream/65" data-testid="holiday-outcome">
        {outcome.closed
          ? t("outcome_closed")
          : t("outcome_open", { opens: outcome.opens, closes: outcome.closes })}
      </p>
    </div>
  );
}
