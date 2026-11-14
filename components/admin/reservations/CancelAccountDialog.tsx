"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import AuthorizedDialog from "@/components/admin/order-card/AuthorizedDialog";
import ReasonFields from "@/components/admin/order-card/ReasonFields";
import type { ReservationAccount } from "@/lib/admin-reservations-pure";
import { useAuthorizer } from "@/lib/order-flow/use-authorizer";
import {
  REASON_NOTE_MAX,
  REASON_NOTE_MIN,
  reasonChoiceOk,
} from "@/lib/order-reasons-pure";
import { cancelReservationAccount } from "@/lib/services/reservation-panel";
import { failureMessage } from "@/lib/services/settings";

/**
 * «Cancelar esta cuenta» (B6.7): como «Cancelar la reserva» (R35), con un
 * motivo de la lista y la contraseña de quien autoriza, pero solo una
 * cuenta. Lo que el anticipo había pagado de sus platos pasa a las otras
 * cuentas; si no cabe, la base no la cancela (primero se devuelve) y su
 * `message` se muestra tal cual.
 */
export default function CancelAccountDialog({
  account,
  onClose,
}: {
  account: ReservationAccount;
  onClose: () => void;
}) {
  const t = useTranslations("admin.orders.reservations");
  const ta = useTranslations("admin.orders");
  const router = useRouter();
  const auth = useAuthorizer(true);
  const [code, setCode] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submit() {
    if (!reasonChoiceOk("cancel", code, note))
      return setError(
        ta("adjust.reason_invalid", { min: REASON_NOTE_MIN, max: REASON_NOTE_MAX })
      );
    if (!auth.ready) return setError(ta("authorize.missing"));
    setError(null);
    setBusy(true);
    const outcome = await auth.authorize((client) =>
      cancelReservationAccount(client, { accountId: account.id, reasonCode: code, note })
    );
    setBusy(false);
    if ("failure" in outcome) return setError(auth.failureText(outcome.failure));
    const failure = failureMessage(outcome.response);
    if (failure) return setError(failure);
    toast.success(t("cancel_account.done"));
    onClose();
    router.refresh();
  }

  return (
    <AuthorizedDialog
      testId="reservation-cancel-account"
      title={t("cancel_account.title", { name: account.name })}
      summary={t("cancel_account.summary")}
      submitLabel={t("cancel_account.submit")}
      danger
      busy={busy}
      error={error}
      auth={auth}
      onClose={onClose}
      onSubmit={() => void submit()}
    >
      <ReasonFields
        action="cancel"
        code={code}
        note={note}
        onCode={setCode}
        onNote={setNote}
      />
    </AuthorizedDialog>
  );
}
