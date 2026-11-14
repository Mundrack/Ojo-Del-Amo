"use client";

import { useTranslations } from "next-intl";
import type { FieldProps } from "@/lib/use-field-errors";

const TIME_INPUT =
  "h-10 w-full min-w-0 px-2 bg-transparent border border-ojo-line rounded-lg text-ojo-cream disabled:opacity-40 sm:w-auto";

/**
 * «Abre» y «Cierra» de un día (H07): la fila del horario de la semana
 * (`BusinessHoursFields`) y la de un feriado abierto (`HolidayHoursRow`,
 * D125) usan las mismas dos horas. `opensField` y `closesField` son lo que da
 * `useFieldErrors().field(…)` para marcar la que falta.
 */
export default function HoursRangeInputs({
  opens,
  closes,
  disabled = false,
  onOpens,
  onCloses,
  opensField,
  closesField,
}: {
  opens: string;
  closes: string;
  disabled?: boolean;
  onOpens: (value: string) => void;
  onCloses: (value: string) => void;
  opensField?: FieldProps;
  closesField?: FieldProps;
}) {
  const t = useTranslations("admin.config.business");
  return (
    <>
      <input
        {...opensField}
        type="time"
        aria-label={t("opens")}
        value={opens}
        disabled={disabled}
        onChange={(e) => onOpens(e.target.value)}
        className={TIME_INPUT}
      />
      <input
        {...closesField}
        type="time"
        aria-label={t("closes")}
        value={closes}
        disabled={disabled}
        onChange={(e) => onCloses(e.target.value)}
        className={TIME_INPUT}
      />
    </>
  );
}
