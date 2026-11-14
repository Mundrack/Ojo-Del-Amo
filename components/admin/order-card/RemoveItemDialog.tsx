"use client";

import { useId, useState } from "react";
import { useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import Dialog from "@/components/ui/Dialog";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { BUTTON, DANGER } from "@/components/admin/branches/ui";
import {
  REASON_NOTE_MAX,
  REASON_NOTE_MIN,
  reasonChoiceOk,
} from "@/lib/order-reasons-pure";
import {
  NOT_AFTER_KITCHEN_REMOVAL_REASONS,
  ownerOnlyAfterKitchen,
} from "@/lib/refund-pure";
import { requestItemRemoval } from "@/lib/services/order-removal";
import { failureMessage } from "@/lib/services/settings";
import type { Order } from "@/lib/types";
import ReasonFields from "./ReasonFields";

/**
 * «Quitar un plato» con su devolución (fila 3.5 f, P6a), paso 1: la caja
 * elige el plato, cuántos y el motivo, y lo pide con SU sesión
 * (`request_item_removal`). Lo autoriza otra persona con su contraseña desde
 * «Revisar devolución» (R3). Antes de la cocina vale cualquier motivo (R2);
 * después, no por arrepentimiento (R1) y lo ya preparado queda como merma,
 * salvo por «Error al registrar el pedido» (D61: vuelve sin merma y lo
 * autoriza solo el dueño). La base decide todo y su `message` se muestra tal
 * cual. Sin cobrar, el plato registrado por error se quita con
 * `RemoveUnpaidItemDialog` (D62).
 */
export default function RemoveItemDialog({
  order,
  onClose,
  onDone,
}: {
  order: Pick<Order, "id" | "customer_name" | "status" | "items">;
  onClose: () => void;
  /** Pedido: la tarjeta avisa con este texto y recarga (muestra lo pendiente). */
  onDone: (message: string) => void;
}) {
  const t = useTranslations("admin.orders");
  const titleId = useId();
  const kitchen = order.status !== "nueva";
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

  async function ask(ev: React.FormEvent) {
    ev.preventDefault();
    if (!line?.id) return setError(t("remove.line_missing"));
    if (quantity < 1 || quantity > line.quantity)
      return setError(t("remove.quantity_invalid", { max: line.quantity }));
    if (
      !reasonChoiceOk("removal", code, note) ||
      (kitchen && NOT_AFTER_KITCHEN_REMOVAL_REASONS.includes(code))
    )
      return setError(t("adjust.reason_invalid", limits));
    setError(null);
    setBusy(true);
    const response = await requestItemRemoval({
      orderId: order.id,
      itemId: line.id,
      quantity,
      reasonCode: code,
      note,
    });
    setBusy(false);
    const failure = failureMessage(response);
    if (failure) return setError(failure);
    onDone(t("remove.requested_wait"));
    onClose();
  }

  return (
    <Dialog
      open
      onClose={onClose}
      labelledBy={titleId}
      variant="dialog"
      panelClassName="w-full max-w-md max-h-[90vh] overflow-y-auto bg-ojo-charcoal border border-ojo-line rounded-3xl p-5 md:p-6"
    >
      <h2 id={titleId} className="font-display text-xl text-ojo-cream">
        {t("remove.title_request")}
      </h2>
      <p className="mt-1 text-sm text-ojo-cream/70">
        {t("remove.request_summary", { name: order.customer_name })}
      </p>
      <p className="mt-2 text-xs text-ojo-cream/70">{t("remove.two_steps")}</p>
      {kitchen && (
        <p className="mt-2 text-xs text-ojo-warn">{t("remove.kitchen_started")}</p>
      )}
      {/* noValidate: el aviso es el del cuadro, en el idioma del panel. */}
      <form
        className="mt-4 space-y-3"
        data-testid="remove-request-form"
        autoComplete="off"
        noValidate
        onSubmit={(ev) => void ask(ev)}
      >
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
        {/* R1: con la cocina empezada, no por arrepentimiento del cliente. */}
        <ReasonFields
          action="removal"
          exclude={kitchen ? NOT_AFTER_KITCHEN_REMOVAL_REASONS : undefined}
          code={code}
          note={note}
          onCode={setCode}
          onNote={setNote}
        />
        {/* D61: el error de registro con la cocina empezada lo autoriza solo el dueño. */}
        {ownerOnlyAfterKitchen(code, kitchen) && (
          <p className="text-xs text-ojo-warn">{t("refund.owner_only_hint")}</p>
        )}
        <p className="text-xs text-ojo-cream/70">{t("remove.invoice_note")}</p>
        {error && (
          <p role="alert" className="text-sm text-ojo-danger" data-testid="remove-error">
            {error}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2 border-t border-ojo-line/60 pt-4">
          <button type="button" onClick={onClose} className={BUTTON}>
            {t("adjust.back")}
          </button>
          <button
            type="submit"
            disabled={busy}
            data-testid="remove-request-submit"
            className={DANGER}
          >
            {busy && <Loader2 className="w-4 h-4 animate-spin" aria-hidden />}
            {t("remove.submit_request")}
          </button>
        </div>
      </form>
    </Dialog>
  );
}
