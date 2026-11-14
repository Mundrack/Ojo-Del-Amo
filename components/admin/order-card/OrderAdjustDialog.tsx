"use client";

import { useId, useState } from "react";
import { useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import Dialog from "@/components/ui/Dialog";
import { BUTTON, DANGER } from "@/components/admin/branches/ui";
import AuthorizeFields from "@/components/admin/AuthorizeFields";
import { useAuthorizer } from "@/lib/order-flow/use-authorizer";
import {
  REASON_NOTE_MAX,
  REASON_NOTE_MIN,
  reasonChoiceOk,
} from "@/lib/order-reasons-pure";
import { ownerOnlyAfterKitchen } from "@/lib/refund-pure";
import { cancelOrder, voidOrder } from "@/lib/services/order-adjust";
import { failureMessage } from "@/lib/services/settings";
import type { Order } from "@/lib/types";
import ReasonFields from "./ReasonFields";

/** «Cancelar» antes de la preparación o «Anular con autorización» después. */
export type AdjustMode = "cancel" | "void";

/**
 * Cancelar o anular un pedido (fila 3.5, P4; R35 del dueño): motivo de la
 * lista, nota y la autorización de quien la da, con su contraseña de ahora;
 * vale para todos, también el dueño, y al cliente no se le avisa. Anular
 * deja lo usado como merma, salvo con «Error al registrar el pedido» (D61:
 * vuelve sin merma y lo autoriza solo el dueño; el motivo se ofrece a todos
 * porque quien autoriza escribe aquí su correo y su contraseña, y la base lo
 * exige a esa cuenta). Es para pedidos sin cobrar (o cobrados en 0):
 * desde P4b lo cobrado se devuelve en dos pasos (`RefundDialog`). La base lo
 * vuelve a exigir todo (`cancel_order`, `void_order`) y su `message` se
 * muestra tal cual. Lo monta la tarjeta solo mientras está abierto.
 */
export default function OrderAdjustDialog({
  order,
  mode,
  onClose,
  onDone,
}: {
  order: Pick<Order, "id" | "customer_name">;
  mode: AdjustMode;
  onClose: () => void;
  /** La base respondió ok: la tarjeta avisa con este texto y recarga. */
  onDone: (message: string) => void;
}) {
  const t = useTranslations("admin.orders");
  const titleId = useId();
  const auth = useAuthorizer(true);
  const [code, setCode] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const limits = { min: REASON_NOTE_MIN, max: REASON_NOTE_MAX };

  async function submit(ev: React.FormEvent) {
    ev.preventDefault();
    if (!reasonChoiceOk(mode, code, note))
      return setError(t("adjust.reason_invalid", limits));
    if (!auth.ready) return setError(t("authorize.missing"));
    setError(null);
    setBusy(true);
    const input = { orderId: order.id, reasonCode: code, note };
    const outcome = await auth.authorize((client) =>
      mode === "cancel" ? cancelOrder(client, input) : voidOrder(client, input)
    );
    setBusy(false);
    if ("failure" in outcome) return setError(auth.failureText(outcome.failure));
    const failure = failureMessage(outcome.response);
    if (failure) return setError(failure);
    onDone(t(mode === "cancel" ? "adjust.done_cancel" : "adjust.done_void"));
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
        {t(mode === "cancel" ? "adjust.title_cancel" : "adjust.title_void")}
      </h2>
      <p className="mt-1 text-sm text-ojo-cream/70">
        {t("adjust.summary", { name: order.customer_name })}
      </p>
      {/* noValidate: el aviso es el del cuadro, en el idioma del panel (como en
          «Cobrar»), y no el globo del navegador; `required` queda para los
          lectores de pantalla. */}
      <form
        className="mt-4 space-y-3"
        data-testid="order-adjust-form"
        autoComplete="off"
        noValidate
        onSubmit={(ev) => void submit(ev)}
      >
        <ReasonFields
          action={mode}
          code={code}
          note={note}
          onCode={setCode}
          onNote={setNote}
        />
        {/* D61: registrada por error, sin merma y solo con el dueño (la base lo
            exige a quien autoriza, que puede no ser la sesión de esta caja). */}
        {mode === "void" && (
          <p className="text-xs text-ojo-cream/65">
            {t(
              ownerOnlyAfterKitchen(code, true)
                ? "adjust.entry_error_notice"
                : "adjust.waste_notice"
            )}
          </p>
        )}
        <AuthorizeFields
          value={auth.credentials}
          onChange={auth.setCredentials}
          needsCode={auth.needsCode}
        />
        {error && (
          <p
            role="alert"
            className="text-sm text-ojo-danger"
            data-testid="order-adjust-error"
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
            data-testid="order-adjust-submit"
            className={DANGER}
          >
            {busy && <Loader2 className="w-4 h-4 animate-spin" aria-hidden />}
            {t(mode === "cancel" ? "adjust.submit_cancel" : "adjust.submit_void")}
          </button>
        </div>
      </form>
    </Dialog>
  );
}
