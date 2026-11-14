"use client";

import { useId } from "react";
import { useTranslations } from "next-intl";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import {
  ORDER_REASONS,
  REASON_NOTE_MAX,
  REASON_NOTE_MIN,
  reasonOf,
  type OrderAction,
} from "@/lib/order-reasons-pure";

/**
 * El motivo de la lista y su nota, como los piden cancelar, anular, rehacer
 * un plato y dar una cortesía (R35 del dueño). La lista es la de la base
 * (`order_action_reasons`); con «Otro motivo», la nota es obligatoria.
 */
export default function ReasonFields({
  action,
  exclude,
  code,
  note,
  onCode,
  onNote,
}: {
  action: OrderAction;
  /** Motivos de la lista que aquí no aplican (por ejemplo, R1 con la cocina empezada). */
  exclude?: readonly string[];
  code: string;
  note: string;
  onCode: (code: string) => void;
  onNote: (note: string) => void;
}) {
  const t = useTranslations("admin.orders");
  const noteHintId = useId();
  const reason = reasonOf(action, code);
  const limits = { min: REASON_NOTE_MIN, max: REASON_NOTE_MAX };
  return (
    <>
      <label className={LABEL}>
        {t("adjust.reason")}
        <select
          value={code}
          onChange={(e) => onCode(e.target.value)}
          required
          className={FIELD}
        >
          <option value="">{t("adjust.reason_placeholder")}</option>
          {ORDER_REASONS[action]
            .filter((r) => !exclude?.includes(r.code))
            .map((r) => (
              <option key={r.code} value={r.code}>
                {t(`reasons.${r.code}`)}
              </option>
            ))}
        </select>
      </label>
      <div>
        <label className={LABEL}>
          {t("adjust.note")}
          <textarea
            value={note}
            onChange={(e) => onNote(e.target.value)}
            maxLength={REASON_NOTE_MAX}
            rows={2}
            required={reason?.needsNote ?? false}
            aria-describedby={noteHintId}
            className={`${FIELD} h-auto py-2`}
          />
        </label>
        <p id={noteHintId} className="mt-1 text-xs text-ojo-cream/65">
          {reason?.needsNote
            ? t("adjust.note_hint_required", limits)
            : t("adjust.note_hint", limits)}
        </p>
      </div>
    </>
  );
}
