"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import { toast } from "sonner";
import { PRIMARY } from "@/components/admin/branches/ui";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { registerReservationPayment } from "@/lib/services/reservation-panel";
import { failureMessage } from "@/lib/services/settings";

const METHODS = ["efectivo", "transferencia", "tarjeta"] as const;
/** Montos con hasta dos decimales, mayores que cero (la base pone el tope: lo que falta). */
const AMOUNT = /^\d{1,6}([.,]\d{1,2})?$/;
const NOTE_MAX = 300;

/**
 * Registrar un pago de la reserva hecho en el local (6.1, parte B-3): monto,
 * forma y nota. Queda verificado al registrarse; el efectivo entra en el
 * turno abierto de quien lo registra (G05). La base no deja pasar de lo que
 * falta del anticipo y responde su `message`, que se muestra tal cual.
 */
export default function RegisterPaymentForm({
  reservationId,
}: {
  reservationId: string;
}) {
  const t = useTranslations("admin.orders.reservations");
  const router = useRouter();
  const [amount, setAmount] = useState("");
  const [method, setMethod] = useState<(typeof METHODS)[number]>("efectivo");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submit(ev: React.FormEvent) {
    ev.preventDefault();
    const clean = amount.trim().replace(",", ".");
    if (!AMOUNT.test(amount.trim()) || Number(clean) <= 0) {
      return setError(t("register.amount_invalid"));
    }
    setError(null);
    setBusy(true);
    const failure = failureMessage(
      await registerReservationPayment({
        reservationId,
        amount: Number(clean),
        method,
        note,
      })
    );
    setBusy(false);
    if (failure) return setError(failure);
    toast.success(t("register.done"));
    setAmount("");
    setNote("");
    router.refresh();
  }

  return (
    <form
      onSubmit={(ev) => void submit(ev)}
      noValidate
      className="mt-4 space-y-3 border-t border-ojo-line pt-4"
      data-testid="reservation-register-payment"
    >
      <h3 className="font-semibold text-ojo-cream">{t("register.title")}</h3>
      <p className="text-xs text-ojo-cream/70">{t("register.hint")}</p>
      <div className="grid gap-3 sm:grid-cols-2">
        <label className={LABEL}>
          {t("register.amount")}
          <input
            value={amount}
            onChange={(e) => setAmount(e.target.value)}
            inputMode="decimal"
            className={FIELD}
            data-testid="reservation-register-amount"
          />
        </label>
        <label className={LABEL}>
          {t("register.method")}
          <select
            value={method}
            onChange={(e) => setMethod(e.target.value as (typeof METHODS)[number])}
            className={FIELD}
          >
            {METHODS.map((m) => (
              <option key={m} value={m}>
                {t(`payments.methods.${m}`)}
              </option>
            ))}
          </select>
        </label>
      </div>
      <label className={LABEL}>
        {t("register.note")}
        <input
          value={note}
          onChange={(e) => setNote(e.target.value)}
          maxLength={NOTE_MAX}
          className={FIELD}
        />
      </label>
      {error && (
        <p
          role="alert"
          className="text-sm text-ojo-danger"
          data-testid="reservation-register-error"
        >
          {error}
        </p>
      )}
      <div className="flex justify-end">
        <button type="submit" disabled={busy} className={PRIMARY}>
          {busy && <Loader2 className="h-4 w-4 animate-spin" aria-hidden />}
          {t("register.submit")}
        </button>
      </div>
    </form>
  );
}
