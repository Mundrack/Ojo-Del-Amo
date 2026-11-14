"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import AuthorizedDialog from "@/components/admin/order-card/AuthorizedDialog";
import { useAuthorizer } from "@/lib/order-flow/use-authorizer";
import { REASON_NOTE_MAX, REASON_NOTE_MIN } from "@/lib/order-reasons-pure";
import { decideReservationRefund } from "@/lib/services/reservation-refund";
import { failureMessage } from "@/lib/services/settings";

/**
 * Autorizar o rechazar la devolución del anticipo (B11.5), con la contraseña
 * de quien decide. Quien la pidió también la rechaza: así la retira (F-193).
 * Muestra cómo se pagó el anticipo (F-192). La base decide; su `message` se
 * muestra tal cual.
 */
export default function AdvanceRefundDecide({
  approve,
  requestId,
  amount,
  method,
  paidWith,
  onClose,
}: {
  approve: boolean;
  requestId: string;
  amount: string;
  method: string;
  /** F-192: «Transferencia $20,00 · Efectivo $2,50», o vacío. */
  paidWith: string;
  onClose: () => void;
}) {
  const t = useTranslations("admin.orders.reservations.refund");
  const ta = useTranslations("admin.orders");
  const router = useRouter();
  const auth = useAuthorizer(true);
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submit() {
    if (!approve && note.trim().length < REASON_NOTE_MIN)
      return setError(t("reject_note_missing"));
    if (!auth.ready) return setError(ta("authorize.missing"));
    setError(null);
    setBusy(true);
    const outcome = await auth.authorize((client) =>
      decideReservationRefund(client, { requestId, approve, note })
    );
    setBusy(false);
    if ("failure" in outcome) return setError(auth.failureText(outcome.failure));
    const failure = failureMessage(outcome.response);
    if (failure) return setError(failure);
    toast.success(approve ? t("done") : t("rejected_done"));
    onClose();
    router.refresh();
  }

  return (
    <AuthorizedDialog
      testId="reservation-refund-decide"
      title={approve ? t("authorize_title") : t("reject_title")}
      summary={approve ? t("authorize_summary", { amount, method }) : t("reject_summary")}
      submitLabel={approve ? t("authorize") : t("reject")}
      danger={approve}
      busy={busy}
      error={error}
      auth={auth}
      onClose={onClose}
      onSubmit={() => void submit()}
    >
      {paidWith && (
        <p
          className="text-xs text-ojo-cream/70"
          data-testid="reservation-refund-paid-with"
        >
          {t("paid_with", { detail: paidWith })}
        </p>
      )}
      {!approve && (
        <label className="block text-xs text-ojo-cream/70">
          {t("reject_note")}
          <textarea
            value={note}
            onChange={(e) => setNote(e.target.value)}
            maxLength={REASON_NOTE_MAX}
            rows={2}
            className="mt-1 w-full rounded-xl border border-ojo-line bg-transparent p-2 text-sm text-ojo-cream focus:border-ojo-gold focus:outline-none"
          />
        </label>
      )}
    </AuthorizedDialog>
  );
}
