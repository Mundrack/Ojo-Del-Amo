"use client";

import { useId } from "react";
import { useLocale, useTranslations } from "next-intl";
import FieldMessage from "@/components/admin/FieldMessage";
import HoursRangeInputs from "@/components/admin/config/HoursRangeInputs";
import type { FieldErrors } from "@/lib/use-field-errors";
import { formatWeekdayName } from "@/lib/utils";

export interface HourValue {
  weekday: number;
  closed: boolean;
  opens: string;
  closes: string;
}

/**
 * Horario por día de Configuración → Negocio (H07). Desde B9.4, la hora que
 * falta o no sirve queda marcada y el aviso va debajo de su día. Las dos
 * horas son `HoursRangeInputs`, las mismas de un feriado abierto (D125).
 */
export default function BusinessHoursFields({
  hours,
  confirmed,
  onChange,
  onConfirmedChange,
  errors,
}: {
  hours: HourValue[];
  confirmed: boolean;
  onChange: (hours: HourValue[]) => void;
  onConfirmedChange: (confirmed: boolean) => void;
  /** El aviso del formulario (`useFieldErrors` de BusinessProfileForm). */
  errors: FieldErrors;
}) {
  const t = useTranslations("admin.config.business");
  const locale = useLocale();
  const baseId = useId();
  const update = (weekday: number, patch: Partial<HourValue>) =>
    onChange(hours.map((h) => (h.weekday === weekday ? { ...h, ...patch } : h)));
  const order = [1, 2, 3, 4, 5, 6, 0];

  return (
    <section className="card-elevated rounded-3xl p-5 md:p-6">
      <h2 className="font-display text-xl text-ojo-cream">{t("hours_title")}</h2>
      <p className="mt-1 text-xs text-ojo-cream/70">{t("hours_hint")}</p>
      <div className="mt-4 space-y-2">
        {order.map((weekday) => {
          const h = hours.find((x) => x.weekday === weekday);
          if (!h) return null;
          const opens = `hours_${weekday}_opens`;
          const closes = `hours_${weekday}_closes`;
          const dayId = `${baseId}-day-${weekday}`;
          return (
            // B9.4: cada día es un grupo con su nombre; «Abre» y «Cierra» se
            // leen junto al día y no siete veces iguales.
            <div key={weekday} role="group" aria-labelledby={dayId}>
              {/* En el celular, el día y «Cerrado» arriba y las dos horas abajo: en
                una sola fila la página se desplazaba de lado (fila 2.2). */}
              <div className="grid grid-cols-2 sm:grid-cols-[1fr_auto_auto_auto] items-center gap-3 text-sm">
                <span id={dayId} className="capitalize text-ojo-cream">
                  {formatWeekdayName(weekday, locale)}
                </span>
                <label className="flex items-center gap-2 text-xs text-ojo-cream/70">
                  <input
                    type="checkbox"
                    checked={h.closed}
                    onChange={(e) => update(weekday, { closed: e.target.checked })}
                    className="accent-ojo-gold"
                  />
                  {t("closed")}
                </label>
                <HoursRangeInputs
                  opens={h.opens}
                  closes={h.closes}
                  disabled={h.closed}
                  onOpens={(value) => update(weekday, { opens: value })}
                  onCloses={(value) => update(weekday, { closes: value })}
                  opensField={errors.field(opens)}
                  closesField={errors.field(closes)}
                />
              </div>
              <FieldMessage message={errors.message(opens) ?? errors.message(closes)} />
            </div>
          );
        })}
      </div>
      <label className="mt-5 flex items-start gap-2 text-sm text-ojo-cream/80">
        <input
          type="checkbox"
          checked={confirmed}
          onChange={(e) => onConfirmedChange(e.target.checked)}
          className="mt-1 accent-ojo-gold"
        />
        <span>{t("hours_confirmed")}</span>
      </label>
    </section>
  );
}
