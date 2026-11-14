"use client";

import { useId, useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { CalendarClock, Loader2 } from "lucide-react";
import Dialog from "@/components/ui/Dialog";
import { BUTTON, GOLD } from "@/components/admin/branches/ui";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { rescheduleReservation } from "@/lib/services/reservation-panel";
import { failureMessage } from "@/lib/services/settings";
import { ecuadorInputValue, ecuadorLocalToUTC } from "@/lib/utils";

/**
 * «Cambiar fecha» (B6.7): la reserva y los pedidos de sus cuentas pasan a la
 * fecha y hora nuevas, en hora de Quito. La base exige la misma ventana que
 * al reservar (hasta 90 días) y que la cocina no haya empezado ninguna
 * cuenta (4.4), y su `message` se muestra tal cual.
 */
export default function RescheduleButton({
  reservationId,
  reservedAt,
}: {
  reservationId: string;
  reservedAt: string;
}) {
  const t = useTranslations("admin.orders.reservations");
  const [open, setOpen] = useState(false);
  return (
    <>
      <button
        type="button"
        onClick={() => setOpen(true)}
        className={BUTTON}
        data-testid="reservation-reschedule"
      >
        <CalendarClock className="h-4 w-4" aria-hidden /> {t("reschedule.button")}
      </button>
      {open && (
        <RescheduleDialog
          reservationId={reservationId}
          reservedAt={reservedAt}
          onClose={() => setOpen(false)}
        />
      )}
    </>
  );
}

function RescheduleDialog({
  reservationId,
  reservedAt,
  onClose,
}: {
  reservationId: string;
  reservedAt: string;
  onClose: () => void;
}) {
  const t = useTranslations("admin.orders.reservations");
  const ta = useTranslations("admin.orders");
  const titleId = useId();
  const router = useRouter();
  const [value, setValue] = useState(() => ecuadorInputValue(new Date(reservedAt)));
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submit(ev: React.FormEvent) {
    ev.preventDefault();
    if (!value) return setError(t("reschedule.missing"));
    setError(null);
    setBusy(true);
    const res = await rescheduleReservation(reservationId, ecuadorLocalToUTC(value));
    setBusy(false);
    const failure = failureMessage(res);
    if (failure) return setError(failure);
    toast.success(t("reschedule.done"));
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
        {t("reschedule.title")}
      </h2>
      <p className="mt-1 text-sm text-ojo-cream/70">{t("reschedule.summary")}</p>
      <form
        className="mt-4 space-y-3"
        data-testid="reservation-reschedule-form"
        noValidate
        onSubmit={(ev) => void submit(ev)}
      >
        <label className={LABEL}>
          {t("reschedule.when")}
          <input
            type="datetime-local"
            value={value}
            min={ecuadorInputValue()}
            onChange={(e) => setValue(e.target.value)}
            required
            className={FIELD}
            data-testid="reservation-reschedule-at"
          />
        </label>
        {error && (
          <p
            role="alert"
            className="text-sm text-ojo-danger"
            data-testid="reservation-reschedule-error"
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
            className={GOLD}
            data-testid="reservation-reschedule-submit"
          >
            {busy && <Loader2 className="h-4 w-4 animate-spin" aria-hidden />}
            {t("reschedule.submit")}
          </button>
        </div>
      </form>
    </Dialog>
  );
}
