"use client";

import { useId, useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import { toast } from "sonner";
import Dialog from "@/components/ui/Dialog";
import { BUTTON, DANGER, GOLD } from "@/components/admin/branches/ui";
import ReasonFields from "@/components/admin/order-card/ReasonFields";
import AdvanceRefundDecide from "@/components/admin/reservations/AdvanceRefundDecide";
import type { ReservationRefund } from "@/lib/reservation-refund-pure";
import {
  REASON_NOTE_MAX,
  REASON_NOTE_MIN,
  reasonChoiceOk,
} from "@/lib/order-reasons-pure";
import {
  requestReservationRefund,
  type RefundMethod,
} from "@/lib/services/reservation-refund";
import { failureMessage } from "@/lib/services/settings";
import { formatMoney } from "@/lib/utils";

/** Los motivos de cancelar que no sirven para devolver (la base también los rechaza). */
const NOT_FOR_REFUND = ["no_show", "payment_not_received"] as const;

/**
 * «Devolver el anticipo» (B11.5): quien cobra la pide (método y motivo) y otra
 * persona con permiso, o el dueño, la autoriza con su contraseña en este
 * mismo equipo o después. Autorizada, se cancelan las cuentas sin cobrar
 * (F-189: las cobradas se quedan). Quien la pidió puede rechazarla para
 * retirarla (F-193) y los dos ven cómo se pagó el anticipo (F-192). La
 * política de las 48 horas y el resto los decide la base; su `message` se
 * muestra tal cual.
 */
export default function AdvanceRefund({
  reservationId,
  holder,
  amount,
  pending,
  canRequest,
  canDecide,
  paidWith,
  defaultMethod,
}: {
  reservationId: string;
  holder: string;
  amount: number;
  pending: ReservationRefund | null;
  canRequest: boolean;
  canDecide: boolean;
  /** F-192: lo verificado del anticipo, por forma de pago. */
  paidWith: { method: string; amount: number }[];
  /** F-192: la forma de devolver que se propone (la del pago). */
  defaultMethod: RefundMethod;
}) {
  const t = useTranslations("admin.orders.reservations.refund");
  const ta = useTranslations("admin.orders");
  const locale = useLocale();
  const [dialog, setDialog] = useState<"request" | "approve" | "reject" | null>(null);
  const money = formatMoney(pending ? pending.amount : amount, locale);
  const paid = paidWith
    .map((p) => `${ta(`payment_method.${p.method}`)} ${formatMoney(p.amount, locale)}`)
    .join(" · ");

  if (pending) {
    return (
      <div
        className="rounded-2xl border border-ojo-gold/40 p-4 text-sm text-ojo-cream/85"
        data-testid="reservation-refund-pending"
      >
        <p>{t("pending", { amount: money, method: t(`method_${pending.method}`) })}</p>
        {paid && (
          <p className="mt-1 text-xs text-ojo-cream/70">
            {t("paid_with", { detail: paid })}
          </p>
        )}
        {(canDecide || canRequest) && (
          <div className="mt-3 flex flex-wrap justify-end gap-2">
            <button
              type="button"
              className={BUTTON}
              onClick={() => setDialog("reject")}
              data-testid="reservation-refund-reject"
            >
              {t("reject")}
            </button>
            {canDecide && (
              <button
                type="button"
                className={GOLD}
                onClick={() => setDialog("approve")}
                data-testid="reservation-refund-approve"
              >
                {t("authorize")}
              </button>
            )}
          </div>
        )}
        {(dialog === "approve" || dialog === "reject") && (
          <AdvanceRefundDecide
            approve={dialog === "approve"}
            requestId={pending.id}
            amount={money}
            method={t(`method_${pending.method}`)}
            paidWith={paid}
            onClose={() => setDialog(null)}
          />
        )}
      </div>
    );
  }
  if (!canRequest || amount <= 0) return null;
  return (
    <>
      <button
        type="button"
        className={DANGER}
        onClick={() => setDialog("request")}
        data-testid="reservation-refund"
      >
        {t("button")}
      </button>
      {dialog === "request" && (
        <RequestDialog
          reservationId={reservationId}
          holder={holder}
          amount={money}
          paidWith={paid}
          defaultMethod={defaultMethod}
          onClose={() => setDialog(null)}
        />
      )}
    </>
  );
}

function RequestDialog({
  reservationId,
  holder,
  amount,
  paidWith,
  defaultMethod,
  onClose,
}: {
  reservationId: string;
  holder: string;
  amount: string;
  paidWith: string;
  defaultMethod: RefundMethod;
  onClose: () => void;
}) {
  const t = useTranslations("admin.orders.reservations.refund");
  const ta = useTranslations("admin.orders");
  const router = useRouter();
  const titleId = useId();
  const [method, setMethod] = useState<RefundMethod>(defaultMethod);
  const [code, setCode] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submit() {
    if (!reasonChoiceOk("cancel", code, note))
      return setError(
        ta("adjust.reason_invalid", { min: REASON_NOTE_MIN, max: REASON_NOTE_MAX })
      );
    setError(null);
    setBusy(true);
    const reply = await requestReservationRefund({
      reservationId,
      method,
      reasonCode: code,
      note,
    });
    setBusy(false);
    const failure = failureMessage(reply);
    if (failure) return setError(failure);
    toast.success(t("requested"));
    onClose();
    router.refresh();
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
        {t("title", { name: holder })}
      </h2>
      <p className="mt-1 text-sm text-ojo-cream/70">{t("summary", { amount })}</p>
      {paidWith && (
        <p className="mt-1 text-xs text-ojo-cream/70">
          {t("paid_with", { detail: paidWith })}
        </p>
      )}
      <p className="mt-1 text-xs text-ojo-cream/60">{t("policy_hint")}</p>
      <form
        className="mt-4 space-y-3"
        data-testid="reservation-refund-form"
        noValidate
        onSubmit={(ev) => {
          ev.preventDefault();
          void submit();
        }}
      >
        <fieldset className="space-y-1 text-sm text-ojo-cream/85">
          <legend className="text-xs text-ojo-cream/70">{t("method_label")}</legend>
          {(["transferencia", "efectivo"] as const).map((m) => (
            <label key={m} className="flex items-center gap-2">
              <input
                type="radio"
                name="refund-method"
                checked={method === m}
                onChange={() => setMethod(m)}
                className="accent-ojo-gold"
              />
              {t(`method_${m}`)}
            </label>
          ))}
        </fieldset>
        <ReasonFields
          action="cancel"
          exclude={NOT_FOR_REFUND}
          code={code}
          note={note}
          onCode={setCode}
          onNote={setNote}
        />
        {error && (
          <p
            role="alert"
            className="text-sm text-ojo-danger"
            data-testid="reservation-refund-error"
          >
            {error}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2 border-t border-ojo-line/60 pt-4">
          <button type="button" onClick={onClose} className={BUTTON}>
            {ta("adjust.back")}
          </button>
          <button
            type="submit"
            disabled={busy}
            className={DANGER}
            data-testid="reservation-refund-submit"
          >
            {busy && <Loader2 className="w-4 h-4 animate-spin" aria-hidden />}
            {t("submit")}
          </button>
        </div>
      </form>
    </Dialog>
  );
}
