"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { useAuthorizer } from "@/lib/order-flow/use-authorizer";
import {
  REASON_NOTE_MAX,
  REASON_NOTE_MIN,
  reasonChoiceOk,
} from "@/lib/order-reasons-pure";
import { correctOrderItem } from "@/lib/services/order-adjust";
import { failureMessage } from "@/lib/services/settings";
import type { Order } from "@/lib/types";
import AuthorizedDialog from "./AuthorizedDialog";
import ReasonFields from "./ReasonFields";

/**
 * «Corregir un plato» (fila 3.5 d, P5; respuesta 6 del dueño del 15-oct):
 * se rehace el MISMO plato y queda cuál salió mal y por qué. Lo que la
 * cocina vuelve a usar va a merma (Cortesías y pérdidas de servicio, R5); el
 * pedido vuelve a preparación y la cuenta no cambia. Motivo de la lista y la
 * contraseña de quien autoriza (R35); la base lo vuelve a exigir todo
 * (`correct_order_item`) y su `message` se muestra tal cual.
 */
export default function CorrectItemDialog({
  order,
  onClose,
  onDone,
}: {
  order: Pick<Order, "id" | "customer_name" | "items">;
  onClose: () => void;
  onDone: (message: string) => void;
}) {
  const t = useTranslations("admin.orders");
  const auth = useAuthorizer(true);
  const lines = (order.items ?? []).filter((it) => !!it.id);
  const [lineId, setLineId] = useState(lines.length === 1 ? (lines[0].id ?? "") : "");
  const [quantity, setQuantity] = useState(1);
  const [code, setCode] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const line = lines.find((it) => it.id === lineId);

  async function submit() {
    if (!line?.id) return setError(t("correct.line_missing"));
    if (quantity < 1 || quantity > line.quantity)
      return setError(t("correct.quantity_invalid", { max: line.quantity }));
    if (!reasonChoiceOk("remake", code, note))
      return setError(
        t("adjust.reason_invalid", { min: REASON_NOTE_MIN, max: REASON_NOTE_MAX })
      );
    if (!auth.ready) return setError(t("authorize.missing"));
    setError(null);
    setBusy(true);
    const itemId = line.id;
    const outcome = await auth.authorize((client) =>
      correctOrderItem(client, {
        orderId: order.id,
        itemId,
        quantity,
        reasonCode: code,
        note,
      })
    );
    setBusy(false);
    if ("failure" in outcome) return setError(auth.failureText(outcome.failure));
    const failure = failureMessage(outcome.response);
    if (failure) return setError(failure);
    onDone(t("correct.done", { quantity, name: line.name }));
    onClose();
  }

  return (
    <AuthorizedDialog
      testId="order-correct"
      title={t("correct.title")}
      summary={t("correct.summary", { name: order.customer_name })}
      submitLabel={t("correct.submit")}
      busy={busy}
      error={error}
      auth={auth}
      onClose={onClose}
      onSubmit={() => void submit()}
    >
      <label className={LABEL}>
        {t("correct.line")}
        <select
          value={lineId}
          onChange={(e) => {
            setLineId(e.target.value);
            setQuantity(1);
          }}
          required
          className={FIELD}
        >
          <option value="">{t("correct.line_placeholder")}</option>
          {lines.map((it) => (
            <option key={it.id} value={it.id}>
              {it.quantity} × {it.name}
              {it.variant_label ? ` · ${it.variant_label}` : ""}
            </option>
          ))}
        </select>
      </label>
      <label className={LABEL}>
        {t("correct.quantity")}
        <input
          type="number"
          inputMode="numeric"
          min={1}
          max={line?.quantity ?? 1}
          value={quantity}
          onChange={(e) => setQuantity(Math.trunc(Number(e.target.value)) || 1)}
          className={FIELD}
        />
      </label>
      <ReasonFields
        action="remake"
        code={code}
        note={note}
        onCode={setCode}
        onNote={setNote}
      />
      <p className="text-xs text-ojo-cream/65">{t("correct.notice")}</p>
    </AuthorizedDialog>
  );
}
