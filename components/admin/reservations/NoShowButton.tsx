"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { BUTTON } from "@/components/admin/branches/ui";
import AuthorizedDialog from "@/components/admin/order-card/AuthorizedDialog";
import { useAuthorizer } from "@/lib/order-flow/use-authorizer";
import { REASON_NOTE_MAX } from "@/lib/order-reasons-pure";
import { closeNoShowReservation } from "@/lib/services/reservation-refund";
import { failureMessage } from "@/lib/services/settings";
import { formatMoney } from "@/lib/utils";

/**
 * «No llegó» (B11.5, F-162): pasada la hora, quien autoriza devoluciones (o
 * el dueño) cierra la reserva con su contraseña; las cuentas sin cobrar se
 * cancelan y lo que queda del anticipo se retiene según la política (F-189:
 * las cobradas se quedan). En una reserva ya cerrada con anticipo sin usar
 * (`leftover`) es «Retener el saldo». La base lo vuelve a mirar todo y su
 * `message` se muestra tal cual.
 */
export default function NoShowButton({
  reservationId,
  holder,
  amount,
  leftover = false,
}: {
  reservationId: string;
  holder: string;
  amount: number;
  /** F-189: la reserva ya se cerró y le quedó anticipo sin usar. */
  leftover?: boolean;
}) {
  const t = useTranslations("admin.orders.reservations.no_show");
  const ta = useTranslations("admin.orders");
  const locale = useLocale();
  const router = useRouter();
  const [open, setOpen] = useState(false);
  const auth = useAuthorizer(open);
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submit() {
    if (!auth.ready) return setError(ta("authorize.missing"));
    setError(null);
    setBusy(true);
    const outcome = await auth.authorize((client) =>
      closeNoShowReservation(client, { reservationId, note })
    );
    setBusy(false);
    if ("failure" in outcome) return setError(auth.failureText(outcome.failure));
    const failure = failureMessage(outcome.response);
    if (failure) return setError(failure);
    toast.success(t(leftover ? "leftover_done" : "done"));
    setOpen(false);
    router.refresh();
  }

  return (
    <>
      <button
        type="button"
        className={BUTTON}
        onClick={() => setOpen(true)}
        data-testid="reservation-no-show"
      >
        {t(leftover ? "leftover_button" : "button")}
      </button>
      {open && (
        <AuthorizedDialog
          testId="reservation-no-show"
          title={t(leftover ? "leftover_title" : "title", { name: holder })}
          summary={t(leftover ? "leftover_summary" : "summary", {
            amount: formatMoney(amount, locale),
          })}
          submitLabel={t(leftover ? "leftover_button" : "submit")}
          danger
          busy={busy}
          error={error}
          auth={auth}
          onClose={() => setOpen(false)}
          onSubmit={() => void submit()}
        >
          <label className="block text-xs text-ojo-cream/70">
            {t("note")}
            <textarea
              value={note}
              onChange={(e) => setNote(e.target.value)}
              maxLength={REASON_NOTE_MAX}
              rows={2}
              className="mt-1 w-full rounded-xl border border-ojo-line bg-transparent p-2 text-sm text-ojo-cream focus:border-ojo-gold focus:outline-none"
            />
          </label>
        </AuthorizedDialog>
      )}
    </>
  );
}
