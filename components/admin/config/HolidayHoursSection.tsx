import { getLocale, getTranslations } from "next-intl/server";
import HolidayHoursRow from "@/components/admin/config/HolidayHoursRow";
import type { HolidayHoursList } from "@/lib/holiday-hours-pure";
import { formatLongDateKey } from "@/lib/utils";

/**
 * Configuración → Negocio: los feriados uno por uno (D125). La lista de los
 * próximos 12 meses del calendario de feriados (Gerencia → Parámetros
 * legales, el nacional y el del cantón de cada sucursal) y, en cada uno, qué
 * pasa ese día. Sin decisión, rige «Cerrar en los feriados». La regla la
 * aplica la base (`branch_hours_state`); el panel registra siempre.
 */
export default async function HolidayHoursSection({ list }: { list: HolidayHoursList }) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.config.business.holiday_list"),
    getLocale(),
  ]);
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="holiday-hours"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
      <p className="text-sm text-ojo-cream/70">
        {t(list.defaultClosed ? "hint_default_closed" : "hint_default_open")}
      </p>
      {list.calendarMissingFrom && (
        <p
          role="note"
          className="rounded-2xl border border-ojo-warn/50 bg-ojo-warn/10 p-3 text-xs text-ojo-warn"
          data-testid="holiday-calendar-missing"
        >
          {t("calendar_missing", {
            date: formatLongDateKey(list.calendarMissingFrom, locale),
          })}
        </p>
      )}
      {list.holidays.length === 0 ? (
        <p className="text-sm text-ojo-cream/70" data-testid="holiday-empty">
          {t("empty")}
        </p>
      ) : (
        <div className="space-y-2">
          {list.holidays.map((h) => (
            <HolidayHoursRow
              key={`${h.day}-${h.mode}-${h.opens}-${h.closes}`}
              holiday={h}
              defaultClosed={list.defaultClosed}
            />
          ))}
        </div>
      )}
    </section>
  );
}
