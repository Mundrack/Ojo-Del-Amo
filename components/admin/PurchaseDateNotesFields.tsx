"use client";

import { useLocale, useTranslations } from "next-intl";
import { LabeledField } from "@/components/admin/FieldMessage";
import type { FieldErrors } from "@/lib/use-field-errors";
import { formatMoney } from "@/lib/utils";

/**
 * La fecha, el total y las notas de «Nueva compra» (H05; salió de
 * PurchaseForm al sumarle la sucursal, D117, para no pasar de 300 líneas).
 * La fecha va en hora de Ecuador dentro de la ventana de D89 (`minDay` a
 * `maxDay`); la base la vuelve a validar y su mensaje queda debajo del campo.
 */
export default function PurchaseDateNotesFields({
  purchasedAt,
  onPurchasedAt,
  minDay,
  maxDay,
  total,
  notes,
  onNotes,
  errors,
}: {
  purchasedAt: string;
  onPurchasedAt: (value: string) => void;
  minDay: string;
  maxDay: string;
  total: number;
  notes: string;
  onNotes: (value: string) => void;
  errors: FieldErrors;
}) {
  const t = useTranslations("admin.purchases");
  const locale = useLocale();
  return (
    <>
      <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
        <LabeledField label={t("date")} message={errors.message("date")}>
          <input
            {...errors.field("date")}
            type="datetime-local"
            min={`${minDay}T00:00`}
            max={`${maxDay}T23:59`}
            value={purchasedAt}
            onChange={(e) => onPurchasedAt(e.target.value)}
            className="input"
            data-testid="purchase-date"
          />
        </LabeledField>
        <LabeledField label={t("total")}>
          <div className="input flex items-center justify-end font-display text-lg gradient-text-gold">
            {formatMoney(total, locale)}
          </div>
        </LabeledField>
      </div>

      <LabeledField label={t("notes")}>
        <textarea
          value={notes}
          onChange={(e) => onNotes(e.target.value)}
          rows={2}
          className="input h-auto py-3"
          placeholder={t("notes_placeholder")}
        />
      </LabeledField>
    </>
  );
}
