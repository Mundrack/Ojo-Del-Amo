"use client";

import { useId, useState } from "react";
import { useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import Dialog from "@/components/ui/Dialog";
import { BUTTON, GOLD } from "@/components/admin/branches/ui";
import {
  REASON_NOTE_MAX,
  REASON_NOTE_MIN,
  reasonChoiceOk,
} from "@/lib/order-reasons-pure";
import { closeNotPickedUp, reopenOrder } from "@/lib/services/order-adjust";
import { failureMessage } from "@/lib/services/settings";
import type { Order } from "@/lib/types";
import ReasonFields from "./ReasonFields";

/** «Volver a la cocina» (con motivo) o «No lo retiraron» (se confirma). */
export type KitchenFixMode = "reopen" | "not_picked_up";

/**
 * Las dos correcciones de la cocina de B6.6, con la sesión de quien cambia
 * los estados (sin la contraseña de otra persona: no mueven dinero):
 * - «Volver a la cocina» (F-46): un pedido entregado, listo o en camino
 *   vuelve a la preparación con el motivo de la lista; rehacer un plato
 *   sigue en «Corregir un plato», que deja la merma;
 * - «No lo retiraron» (R1): un pedido para llevar pagado que nadie retiró se
 *   cierra entregado como «No retirado» y su venta cuenta.
 * La base vuelve a exigir todo (`reopen_order`, `close_not_picked_up`) y su
 * `message` se muestra tal cual. Lo monta la tarjeta solo mientras está
 * abierto. Un pedido cobrado y entregado sigue contando como entregado
 * después de volver a la cocina (no se anula ni se devuelve desde aquí,
 * `order_was_delivered`): el cuadro lo avisa antes (revisión de B6.6, F-93).
 */
export default function KitchenFixDialog({
  order,
  mode,
  onClose,
  onDone,
}: {
  order: Pick<Order, "id" | "customer_name" | "status" | "payment_status">;
  mode: KitchenFixMode;
  onClose: () => void;
  /** La base respondió ok: la tarjeta avisa con este texto y recarga. */
  onDone: (message: string) => void;
}) {
  const t = useTranslations("admin.orders");
  const titleId = useId();
  const [code, setCode] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const reopen = mode === "reopen";
  const stillDelivered =
    reopen && order.status === "entregado" && order.payment_status === "pagada";

  async function submit(ev: React.FormEvent) {
    ev.preventDefault();
    if (reopen && !reasonChoiceOk("reopen", code, note))
      return setError(
        t("adjust.reason_invalid", { min: REASON_NOTE_MIN, max: REASON_NOTE_MAX })
      );
    setError(null);
    setBusy(true);
    const response = reopen
      ? await reopenOrder({ orderId: order.id, reasonCode: code, note })
      : await closeNotPickedUp(order.id);
    setBusy(false);
    const failure = failureMessage(response);
    if (failure) return setError(failure);
    onDone(t(reopen ? "kitchen_fix.done_reopen" : "kitchen_fix.done_not_picked_up"));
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
        {t(reopen ? "kitchen_fix.title_reopen" : "kitchen_fix.title_not_picked_up")}
      </h2>
      <p className="mt-1 text-sm text-ojo-cream/70">
        {t("adjust.summary", { name: order.customer_name })}
      </p>
      {/* noValidate: el aviso es el del cuadro, en el idioma del panel (como en
          «Cancelar pedido»), y no el globo del navegador. */}
      <form
        className="mt-4 space-y-3"
        data-testid="kitchen-fix-form"
        autoComplete="off"
        noValidate
        onSubmit={(ev) => void submit(ev)}
      >
        {reopen ? (
          <ReasonFields
            action="reopen"
            code={code}
            note={note}
            onCode={setCode}
            onNote={setNote}
          />
        ) : null}
        <p className="text-xs text-ojo-cream/65">
          {t(reopen ? "kitchen_fix.reopen_hint" : "kitchen_fix.not_picked_up_hint")}
        </p>
        {stillDelivered && (
          <p className="text-xs text-ojo-warn" data-testid="kitchen-fix-paid-warning">
            {t("kitchen_fix.reopen_paid_warning")}
          </p>
        )}
        {error && (
          <p
            role="alert"
            className="text-sm text-ojo-danger"
            data-testid="kitchen-fix-error"
          >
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
            data-testid="kitchen-fix-submit"
            className={GOLD}
          >
            {busy && <Loader2 className="w-4 h-4 animate-spin" aria-hidden />}
            {t(reopen ? "kitchen_fix.submit_reopen" : "kitchen_fix.submit_not_picked_up")}
          </button>
        </div>
      </form>
    </Dialog>
  );
}
