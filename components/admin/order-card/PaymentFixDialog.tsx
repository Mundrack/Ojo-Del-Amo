"use client";

import { useId, useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import Dialog from "@/components/ui/Dialog";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { BUTTON, DANGER } from "@/components/admin/branches/ui";
import AuthorizeFields from "@/components/admin/AuthorizeFields";
import { useAuthorizer } from "@/lib/order-flow/use-authorizer";
import { REASON_NOTE_MAX, REASON_NOTE_MIN } from "@/lib/order-reasons-pure";
import {
  anticipatedPaymentFixCase,
  isPaymentFixCase,
  paymentFixTargets,
  type PaymentFixCase,
} from "@/lib/payment-fix-pure";
import type { OrderRefundRequest } from "@/lib/refund-pure";
import type { WithInvoiceBadge } from "@/lib/sri-pure";
import { decideRefund } from "@/lib/services/order-adjust";
import { requestPaymentFix } from "@/lib/services/payment-fix";
import { failureMessage } from "@/lib/services/settings";
import type { Order } from "@/lib/types";
import { formatMoney } from "@/lib/utils";

/** Lo que dice el texto del caso: el número de la factura, si tiene. */
function caseText(
  t: ReturnType<typeof useTranslations>,
  fixCase: PaymentFixCase,
  number: string
): string {
  return t(`payment_fix.case_${fixCase}`, { number });
}

/**
 * «Corregir el cobro» (D100, F-256; respuesta del dueño a la pregunta 3:
 * «como diga la ley», fácil y con la seguridad primero). En dos pasos, como
 * revertir un cobro: la caja elige la forma correcta y escribe qué pasó
 * (`request_payment_fix`, con su sesión); otra persona con «Revertir cobros y
 * devolver dinero», o el dueño, lo autoriza con su contraseña
 * (`decide_refund`, tipo `payment_fix`), aquí mismo o desde su equipo. La
 * base decide qué pasa con la factura: el cuadro muestra el caso que anticipa
 * la tarjeta y, después, el que respondió la base; su `message`, tal cual.
 */
export default function PaymentFixDialog({
  order,
  pending,
  onClose,
  onDone,
  onStale,
}: {
  order: Pick<
    Order,
    "id" | "customer_name" | "total" | "payment_method" | "billing_type"
  > &
    WithInvoiceBadge;
  /** La corrección ya pedida: el cuadro abre en el paso 2. */
  pending: OrderRefundRequest | null;
  onClose: () => void;
  /** La base respondió ok: la tarjeta avisa con este texto y recarga. */
  onDone: (message: string) => void;
  /** Ya no vale (vencida) o la factura está en camino: la tarjeta recarga. */
  onStale: () => void;
}) {
  const t = useTranslations("admin.orders");
  const locale = useLocale();
  const titleId = useId();
  const auth = useAuthorizer(true);
  const targets = paymentFixTargets(order.payment_method);
  const [requestId, setRequestId] = useState(pending?.id ?? null);
  const [method, setMethod] = useState(pending?.new_method ?? targets[0]);
  const [note, setNote] = useState("");
  const [decisionNote, setDecisionNote] = useState("");
  const [fixCase, setFixCase] = useState<PaymentFixCase>(
    anticipatedPaymentFixCase(order)
  );
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const limits = { min: REASON_NOTE_MIN, max: REASON_NOTE_MAX };
  const number = order.invoice_badge?.number ?? "";
  const methodName = (m: string | null) => t(`payment_method.${m ?? "pendiente"}`);

  async function ask(ev: React.FormEvent) {
    ev.preventDefault();
    const length = note.trim().length;
    if (length < REASON_NOTE_MIN || length > REASON_NOTE_MAX)
      return setError(t("payment_fix.note_invalid", limits));
    setError(null);
    setBusy(true);
    const response = await requestPaymentFix({
      orderId: order.id,
      newMethod: method,
      note,
    });
    setBusy(false);
    const failure = failureMessage(response);
    if (failure) return setError(failure);
    const result = response.result?.ok ? response.result : null;
    if (isPaymentFixCase(result?.case)) setFixCase(result.case);
    setRequestId(typeof result?.request_id === "string" ? result.request_id : null);
  }

  /** El aviso de la tarjeta al terminar, según lo que hizo la base. */
  function doneText(result: Record<string, unknown>): string {
    const done = isPaymentFixCase(result.case) ? result.case : "no_invoice";
    const values = {
      number: String(result.number ?? number),
      replaced: String(result.replaced_number ?? ""),
      from: methodName(String(result.from ?? order.payment_method)),
      to: methodName(String(result.to ?? method)),
    };
    if (done === "invoice_authorized") return t("payment_fix.done_new_invoice", values);
    if (done === "invoice_pending" || done === "invoice_rejected")
      return t("payment_fix.done_rectified", values);
    if (done === "invoice_final_consumer")
      return t("payment_fix.done_final_consumer", values);
    return t("payment_fix.done", values);
  }

  async function decide(approve: boolean) {
    if (!requestId) return;
    if (!approve && decisionNote.trim().length < REASON_NOTE_MIN)
      return setError(t("refund.reject_note_missing", limits));
    if (!auth.ready) return setError(t("authorize.missing"));
    setError(null);
    setBusy(true);
    const outcome = await auth.authorize((client) =>
      decideRefund(client, { requestId, approve, note: decisionNote })
    );
    setBusy(false);
    if ("failure" in outcome) return setError(auth.failureText(outcome.failure));
    const { result } = outcome.response;
    if (result?.ok === false && result.error === "invalid_state") onStale();
    const failure = failureMessage(outcome.response);
    if (failure) return setError(failure);
    onDone(approve && result?.ok ? doneText(result) : t("payment_fix.rejected_done"));
    onClose();
  }

  /** Pedida y sin decidir: la tarjeta recarga para mostrar la etiqueta. */
  function close() {
    if (requestId && !pending) onDone(t("payment_fix.requested_wait"));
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
        {t(step === 1 ? "payment_fix.title_request" : "payment_fix.title_decide")}
      </h2>
      <p className="mt-1 text-sm text-ojo-cream/70">
        {t("payment_fix.summary", {
          name: order.customer_name,
          total: formatMoney(order.total, locale),
          from: methodName(order.payment_method),
        })}
      </p>
      <p className="mt-2 text-xs text-ojo-cream/70">{t("payment_fix.two_steps")}</p>
      <p className="mt-2 text-xs text-ojo-warn" data-testid="payment-fix-case">
        {caseText(t, fixCase, number)}
      </p>
      <p className="mt-1 text-[11px] text-ojo-cream/60">{t("payment_fix.law_hint")}</p>

      {step === 1 ? (
        // noValidate: el aviso es el del cuadro, en el idioma del panel.
        <form
          className="mt-4 space-y-3"
          data-testid="payment-fix-form"
          autoComplete="off"
          noValidate
          onSubmit={(ev) => void ask(ev)}
        >
          <label className={LABEL}>
            {t("payment_fix.new_method")}
            <select
              value={method}
              onChange={(e) => setMethod(e.target.value)}
              className={FIELD}
              data-testid="payment-fix-method"
            >
              {targets.map((m) => (
                <option key={m} value={m}>
                  {methodName(m)}
                </option>
              ))}
            </select>
          </label>
          <label className={LABEL}>
            {t("payment_fix.note")}
            <textarea
              value={note}
              onChange={(e) => setNote(e.target.value)}
              maxLength={REASON_NOTE_MAX}
              rows={2}
              required
              placeholder={t("payment_fix.note_hint")}
              className={`${FIELD} h-auto py-2`}
              data-testid="payment-fix-note"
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
              data-testid="payment-fix-submit"
              className={DANGER}
            >
              {busy && <Loader2 className="w-4 h-4 animate-spin" aria-hidden />}
              {t("payment_fix.submit_request")}
            </button>
          </div>
        </form>
      ) : (
        <div className="mt-4 space-y-3" data-testid="payment-fix-decide">
          <p className="text-sm text-ojo-ok" data-testid="payment-fix-requested">
            {pending
              ? t("payment_fix.pending_by", {
                  name: pending.requested_by ?? t("refund.someone"),
                  to: methodName(pending.new_method ?? null),
                })
              : t("payment_fix.requested", { to: methodName(method) })}
          </p>
          {pending?.note && (
            <p className="text-xs text-ojo-cream/70">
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
              data-testid="payment-fix-reject"
              className={BUTTON}
            >
              {t("refund.reject")}
            </button>
            <button
              type="button"
              onClick={() => void decide(true)}
              disabled={busy}
              data-testid="payment-fix-approve"
              className={DANGER}
            >
              {busy && <Loader2 className="w-4 h-4 animate-spin" aria-hidden />}
              {t("payment_fix.approve")}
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
    <p role="alert" className="text-sm text-ojo-danger" data-testid="payment-fix-error">
      {error}
    </p>
  );
}
