"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { useAuthorizer } from "@/lib/order-flow/use-authorizer";
import {
  ORDER_REASONS,
  REASON_NOTE_MAX,
  REASON_NOTE_MIN,
  reasonChoiceOk,
} from "@/lib/order-reasons-pure";
import {
  ENTRY_ERROR_REASON,
  UNPAID_REMOVAL_REASONS,
  WRONG_DISH_REASON,
} from "@/lib/refund-pure";
import { removeUnpaidItem } from "@/lib/services/order-removal";
import { failureMessage } from "@/lib/services/settings";
import type { Order } from "@/lib/types";
import AuthorizedDialog from "./AuthorizedDialog";
import ReasonFields from "./ReasonFields";

/** Los motivos de quitar un plato que sin cobrar no aplican (D62). */
const NOT_UNPAID = ORDER_REASONS.removal
  .map((r) => r.code)
  .filter((code) => !UNPAID_REMOVAL_REASONS.includes(code));

/** El aviso de cada motivo: qué pasa con el inventario y quién lo autoriza. */
const NOTICE: Record<string, string> = {
  [ENTRY_ERROR_REASON]: "remove_unpaid.entry_error_notice",
  [WRONG_DISH_REASON]: "remove_unpaid.wrong_dish_notice",
};

/**
 * «Quitar un plato sin cobrar» (D62, F-254; respuesta del dueño del 30-oct):
 * en una orden sin cobrar que todavía admite platos (la regla de «Agregar
 * platos»), un plato sale de la cuenta y bajan el subtotal, el servicio y el
 * total, por uno de dos motivos: «Error al registrar el pedido» (nadie lo
 * preparó: los ingredientes vuelven sin merma; con la cocina empezada lo
 * autoriza solo el dueño) o «Salió otro plato» (ya se preparó y el cliente
 * no se lo queda: lo usado queda como merma; lo autoriza quien anula). Si el
 * cliente se lo queda, no se quita: se cobra. Quien autoriza escribe aquí su
 * correo y su contraseña (puede no ser la sesión de la caja) y queda al menos
 * un plato. La base lo vuelve a exigir todo (`remove_unpaid_item`) y su
 * `message` se muestra tal cual.
 */
export default function RemoveUnpaidItemDialog({
  order,
  onClose,
  onDone,
}: {
  order: Pick<Order, "id" | "customer_name" | "items">;
  onClose: () => void;
  /** La base respondió ok: la tarjeta avisa con este texto y recarga. */
  onDone: (message: string) => void;
}) {
  const t = useTranslations("admin.orders");
  const auth = useAuthorizer(true);
  const lines = (order.items ?? []).filter(
    (it) => !!it.id && (it.line_kind ?? "normal") === "normal"
  );
  const [lineId, setLineId] = useState(lines.length === 1 ? (lines[0].id ?? "") : "");
  const [quantity, setQuantity] = useState(1);
  const [code, setCode] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const line = lines.find((it) => it.id === lineId);
  const limits = { min: REASON_NOTE_MIN, max: REASON_NOTE_MAX };

  async function submit() {
    if (!line?.id) return setError(t("remove.line_missing"));
    if (quantity < 1 || quantity > line.quantity)
      return setError(t("remove.quantity_invalid", { max: line.quantity }));
    if (!UNPAID_REMOVAL_REASONS.includes(code) || !reasonChoiceOk("removal", code, note))
      return setError(t("adjust.reason_invalid", limits));
    if (!auth.ready) return setError(t("authorize.missing"));
    setError(null);
    setBusy(true);
    const itemId = line.id;
    const outcome = await auth.authorize((client) =>
      removeUnpaidItem(client, {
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
    const waste =
      outcome.response.result?.ok === true && outcome.response.result.waste === true;
    onDone(t(waste ? "remove_unpaid.done_waste" : "remove_unpaid.done"));
    onClose();
  }

  return (
    <AuthorizedDialog
      testId="remove-unpaid"
      title={t("remove_unpaid.title")}
      summary={t("remove_unpaid.summary", { name: order.customer_name })}
      submitLabel={t("remove_unpaid.submit")}
      danger
      busy={busy}
      error={error}
      auth={auth}
      onClose={onClose}
      onSubmit={() => void submit()}
    >
      <p className="text-xs text-ojo-cream/70">{t("remove_unpaid.hint")}</p>
      <label className={LABEL}>
        {t("remove.line")}
        <select
          value={lineId}
          onChange={(e) => {
            setLineId(e.target.value);
            setQuantity(1);
          }}
          required
          className={FIELD}
        >
          <option value="">{t("remove.line_placeholder")}</option>
          {lines.map((it) => (
            <option key={it.id} value={it.id}>
              {it.quantity} × {it.name}
              {it.variant_label ? ` · ${it.variant_label}` : ""}
            </option>
          ))}
        </select>
      </label>
      <label className={LABEL}>
        {t("remove.quantity")}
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
        action="removal"
        exclude={NOT_UNPAID}
        code={code}
        note={note}
        onCode={setCode}
        onNote={setNote}
      />
      {NOTICE[code] && <p className="text-xs text-ojo-warn">{t(NOTICE[code])}</p>}
    </AuthorizedDialog>
  );
}
