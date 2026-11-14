"use client";

import { useId, useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import Dialog from "@/components/ui/Dialog";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { BUTTON, DANGER } from "@/components/admin/branches/ui";
import AuthorizeFields from "@/components/admin/AuthorizeFields";
import { useAuthorizer } from "@/lib/order-flow/use-authorizer";
import {
  ORDER_REASONS,
  REASON_NOTE_MAX,
  REASON_NOTE_MIN,
  reasonChoiceOk,
  reasonOf,
} from "@/lib/order-reasons-pure";
import {
  AFTER_KITCHEN_REFUND_REASONS,
  NOT_FOR_PAID_REASONS,
  ownerOnlyAfterKitchen,
  type OrderRefundRequest,
} from "@/lib/refund-pure";
import { decideRefund, requestRefund, requestRevert } from "@/lib/services/order-adjust";
import { failureMessage } from "@/lib/services/settings";
import type { Order } from "@/lib/types";
import { formatMoney } from "@/lib/utils";

/**
 * Devolver el dinero de un pedido cobrado, o revertir su cobro, en dos pasos
 * (P4b y P4c; reglas R1 a R3 del dueño y F-30). Paso 1: la caja elige el
 * motivo y lo pide con su sesión (`request_refund` o `request_revert`). Paso
 * 2: un gerente escribe su correo y su contraseña y lo autoriza o lo rechaza
 * con una nota (`decide_refund`), en este mismo equipo o después desde el
 * suyo. Mientras se decide una devolución el pedido queda en pausa (revertir
 * el cobro no la pausa). Antes de la cocina se cancela; después, solo si la
 * falla es nuestra, está duplicado o se registró por error, y lo usado queda
 * como merma (salvo en el error de registro, D61, que autoriza solo el
 * dueño). La base decide todo y su `message` se muestra tal cual.
 */
export default function RefundDialog({
  order,
  action,
  pending,
  onClose,
  onDone,
  onStale,
}: {
  order: Pick<Order, "id" | "customer_name" | "total" | "status" | "online_payment">;
  /** Devolver el dinero o revertir el cobro (sin devolución: corrige el registro). */
  action: "refund" | "revert";
  /** Lo ya pedido: el cuadro abre en el paso 2. */
  pending: OrderRefundRequest | null;
  onClose: () => void;
  /** La base respondió ok: la tarjeta avisa con este texto y recarga. */
  onDone: (message: string) => void;
  /** La devolución ya no vale (vencida): el cuadro dice por qué y la tarjeta recarga. */
  onStale: () => void;
}) {
  const t = useTranslations("admin.orders");
  const locale = useLocale();
  const titleId = useId();
  const auth = useAuthorizer(true);
  const revert = action === "revert";
  // P6a: quitar un plato se pide en RemoveItemDialog; aquí solo se decide.
  const removal = pending?.kind === "removal";
  // Las claves que cambian (admin.orders.refund|revert|remove).
  const k = removal ? "remove" : revert ? "revert" : "refund";
  const kitchen = !revert && !removal && order.status !== "nueva";
  const mode = revert ? "revert" : kitchen ? "void" : "cancel";
  const reasons = ORDER_REASONS[mode].filter((r) =>
    revert
      ? true
      : kitchen
        ? AFTER_KITCHEN_REFUND_REASONS.includes(r.code)
        : !NOT_FOR_PAID_REASONS.includes(r.code)
  );
  const [requestId, setRequestId] = useState(pending?.id ?? null);
  const [code, setCode] = useState("");
  const [note, setNote] = useState("");
  const [decisionNote, setDecisionNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const reason = reasonOf(mode, code);
  const limits = { min: REASON_NOTE_MIN, max: REASON_NOTE_MAX };

  async function ask(ev: React.FormEvent) {
    ev.preventDefault();
    if (!reasonChoiceOk(mode, code, note))
      return setError(t("adjust.reason_invalid", limits));
    setError(null);
    setBusy(true);
    const input = { orderId: order.id, reasonCode: code, note };
    const response = await (revert ? requestRevert(input) : requestRefund(input));
    setBusy(false);
    const failure = failureMessage(response);
    if (failure) return setError(failure);
    const id = response.result?.ok ? response.result.request_id : null;
    setRequestId(typeof id === "string" ? id : null);
  }

  async function decide(approve: boolean) {
    if (!requestId) return;
    if (!approve && decisionNote.trim().length < REASON_NOTE_MIN)
      return setError(t("refund.reject_note_missing", limits));
    if (!auth.ready) return setError(t("authorize.missing"));
    setError(null);
    setBusy(true);
    const outcome = await auth.authorize((client) =>
      decideRefund(client, {
        requestId,
        approve,
        note: decisionNote,
        online: order.online_payment,
      })
    );
    setBusy(false);
    if ("failure" in outcome) return setError(auth.failureText(outcome.failure));
    const failure = failureMessage(outcome.response);
    if (
      outcome.response.result?.ok === false &&
      outcome.response.result.error === "invalid_state"
    )
      onStale();
    if (failure) return setError(failure);
    // 3b.3: pagado con tarjeta en línea, cómo terminó la anulación en PayPhone.
    const done = t(approve ? `${k}.done` : `${k}.rejected_done`);
    const { reversal } = outcome.response;
    onDone(reversal ? `${done} ${reversal.message ?? t("refund.online_manual")}` : done);
    onClose();
  }

  /** Pedida y sin decidir: la tarjeta recarga para mostrar la pausa. */
  function close() {
    if (requestId && !pending) onDone(t(`${k}.requested_wait`));
    onClose();
  }

  const step = requestId ? 2 : 1;
  return (
    <Dialog
      open
      onClose={close}
      labelledBy={titleId}
      variant="dialog"
      panelClassName="w-full max-w-md max-h-[90vh] overflow-y-auto bg-ojo-charcoal border border-ojo-line rounded-3xl p-5 md:p-6"
    >
      <h2 id={titleId} className="font-display text-xl text-ojo-cream">
        {t(step === 1 ? `${k}.title_request` : `${k}.title_decide`)}
      </h2>
      <p className="mt-1 text-sm text-ojo-cream/70">
        {removal && pending?.item
          ? t("remove.summary", {
              name: order.customer_name,
              quantity: pending.item.quantity,
              item: pending.item.name,
            })
          : t(`${k}.summary`, {
              name: order.customer_name,
              total: formatMoney(order.total, locale),
            })}
      </p>
      <p className="mt-2 text-xs text-ojo-cream/70">{t(`${k}.two_steps`)}</p>
      {kitchen && (
        <p className="mt-2 text-xs text-ojo-warn">{t("refund.kitchen_started")}</p>
      )}
      {/* D61: el error de registro con la cocina empezada lo autoriza solo el dueño. */}
      {ownerOnlyAfterKitchen(pending?.reason_code ?? code, order.status !== "nueva") && (
        <p className="mt-2 text-xs text-ojo-warn">{t("refund.owner_only_hint")}</p>
      )}

      {step === 1 ? (
        // noValidate: el aviso es el del cuadro, en el idioma del panel.
        <form
          className="mt-4 space-y-3"
          data-testid="refund-request-form"
          autoComplete="off"
          noValidate
          onSubmit={(ev) => void ask(ev)}
        >
          <label className={LABEL}>
            {t("adjust.reason")}
            <select
              value={code}
              onChange={(e) => setCode(e.target.value)}
              required
              className={FIELD}
            >
              <option value="">{t("adjust.reason_placeholder")}</option>
              {reasons.map((r) => (
                <option key={r.code} value={r.code}>
                  {t(`reasons.${r.code}`)}
                </option>
              ))}
            </select>
          </label>
          <label className={LABEL}>
            {t("adjust.note")}
            <textarea
              value={note}
              onChange={(e) => setNote(e.target.value)}
              maxLength={REASON_NOTE_MAX}
              rows={2}
              required={reason?.needsNote ?? false}
              className={`${FIELD} h-auto py-2`}
            />
          </label>
          <Failure error={error} />
          <div className="flex flex-wrap justify-end gap-2 border-t border-ojo-line/60 pt-4">
            <button type="button" onClick={onClose} className={BUTTON}>
              {t("adjust.back")}
            </button>
            <button
              type="submit"
              disabled={busy}
              data-testid="refund-request-submit"
              className={DANGER}
            >
              {busy && <Loader2 className="w-4 h-4 animate-spin" aria-hidden />}
              {t(`${k}.submit_request`)}
            </button>
          </div>
        </form>
      ) : (
        <div className="mt-4 space-y-3" data-testid="refund-decide">
          <p className="text-sm text-ojo-ok" data-testid="refund-requested">
            {pending
              ? t("refund.pending_by", {
                  name: pending.requested_by ?? t("refund.someone"),
                  reason: t(`reasons.${pending.reason_code}`),
                })
              : t(`${k}.requested`)}
          </p>
          {pending?.note && (
            <p className="text-xs text-ojo-cream/70" data-testid="refund-note">
              {t("refund.request_note", { note: pending.note })}
            </p>
          )}
          {(pending?.mine ?? true) && (
            <p className="text-xs text-ojo-cream/70">{t("refund.other_person")}</p>
          )}
          <label className={LABEL}>
            {t("refund.decision_note")}
            <textarea
              value={decisionNote}
              onChange={(e) => setDecisionNote(e.target.value)}
              maxLength={REASON_NOTE_MAX}
              rows={2}
              className={`${FIELD} h-auto py-2`}
            />
          </label>
          <AuthorizeFields
            value={auth.credentials}
            onChange={auth.setCredentials}
            needsCode={auth.needsCode}
          />
          <Failure error={error} />
          <div className="flex flex-wrap justify-end gap-2 border-t border-ojo-line/60 pt-4">
            <button type="button" onClick={close} className={BUTTON}>
              {t("refund.later")}
            </button>
            <button
              type="button"
              onClick={() => void decide(false)}
              disabled={busy}
              data-testid="refund-reject"
              className={BUTTON}
            >
              {t("refund.reject")}
            </button>
            <button
              type="button"
              onClick={() => void decide(true)}
              disabled={busy}
              data-testid="refund-approve"
              className={DANGER}
            >
              {busy && <Loader2 className="w-4 h-4 animate-spin" aria-hidden />}
              {t(`${k}.approve`)}
            </button>
          </div>
        </div>
      )}
    </Dialog>
  );
}

function Failure({ error }: { error: string | null }) {
  if (!error) return null;
  return (
    <p role="alert" className="text-sm text-ojo-danger" data-testid="refund-error">
      {error}
    </p>
  );
}
