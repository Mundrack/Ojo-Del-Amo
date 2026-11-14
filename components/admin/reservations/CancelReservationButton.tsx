"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { DANGER } from "@/components/admin/branches/ui";
import AuthorizedDialog from "@/components/admin/order-card/AuthorizedDialog";
import ReasonFields from "@/components/admin/order-card/ReasonFields";
import { useAuthorizer } from "@/lib/order-flow/use-authorizer";
import {
  REASON_NOTE_MAX,
  REASON_NOTE_MIN,
  reasonChoiceOk,
} from "@/lib/order-reasons-pure";
import { cancelReservation } from "@/lib/services/reservation-panel";
import { failureMessage } from "@/lib/services/settings";

/**
 * «Cancelar la reserva» (6.1, parte B-3): como cancelar un pedido (3.5, R35),
 * con un motivo de la lista y la contraseña de quien autoriza. Cancela sus
 * cuentas sin cobrar y rechaza las transferencias por verificar; con un
 * anticipo verificado la base no la cancela (primero se devuelve) y su
 * `message` se muestra tal cual.
 */
export default function CancelReservationButton({
  reservationId,
  holder,
}: {
  reservationId: string;
  holder: string;
}) {
  const t = useTranslations("admin.orders.reservations");
  const [open, setOpen] = useState(false);
  return (
    <>
      <button
        type="button"
        onClick={() => setOpen(true)}
        className={DANGER}
        data-testid="reservation-cancel"
      >
        {t("cancel.button")}
      </button>
      {open && (
        <CancelDialog
          reservationId={reservationId}
          holder={holder}
          onClose={() => setOpen(false)}
        />
      )}
    </>
  );
}

function CancelDialog({
  reservationId,
  holder,
  onClose,
}: {
  reservationId: string;
  holder: string;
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
      cancelReservation(client, { reservationId, reasonCode: code, note })
    );
    setBusy(false);
    if ("failure" in outcome) return setError(auth.failureText(outcome.failure));
    const failure = failureMessage(outcome.response);
    if (failure) return setError(failure);
    toast.success(t("cancel.done"));
    onClose();
    router.refresh();
  }

  return (
    <AuthorizedDialog
      testId="reservation-cancel"
      title={t("cancel.title", { name: holder })}
      summary={t("cancel.summary")}
      submitLabel={t("cancel.submit")}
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
