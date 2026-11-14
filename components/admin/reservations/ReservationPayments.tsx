"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import { toast } from "sonner";
import { BUTTON, DANGER, GOLD } from "@/components/admin/branches/ui";
import { FIELD } from "@/components/admin/accounting/ui";
import ReceiptLink from "@/components/admin/ReceiptLink";
import type { ReservationPayment } from "@/lib/admin-reservations-pure";
import { verifyReservationPayment } from "@/lib/services/reservation-panel";
import { failureMessage } from "@/lib/services/settings";
import { cn, formatDate, formatMoney } from "@/lib/utils";
import RegisterPaymentForm from "./RegisterPaymentForm";

const STATUS_TONE: Record<ReservationPayment["status"], string> = {
  por_verificar: "border-ojo-warn/50 bg-ojo-warn/10 text-ojo-warn",
  verificado: "border-ojo-ok/40 bg-ojo-ok/10 text-ojo-ok",
  rechazado: "border-ojo-danger/40 bg-ojo-danger/10 text-ojo-danger",
  devuelto: "border-ojo-line text-ojo-cream/70",
};
/** Tope del motivo de un rechazo (el de la base). */
const REASON_MAX = 300;

/**
 * «Pagos de la reserva» (6.1, parte B-3): cada pago con su forma, su estado y
 * su comprobante; la transferencia de la web se verifica (lo pagado se reparte
 * en los platos) o se rechaza con el motivo; y el personal registra lo que se
 * paga en el local. Todo lo decide la base y su `message` se muestra tal cual.
 */
export default function ReservationPayments({
  reservationId,
  payments,
  open,
  summary,
}: {
  reservationId: string;
  payments: ReservationPayment[];
  /** La reserva sigue abierta: se verifican y se registran pagos. */
  open: boolean;
  summary: { verified: number; pending: number };
}) {
  const t = useTranslations("admin.orders.reservations");
  const locale = useLocale();
  const router = useRouter();
  const [busy, setBusy] = useState<string | null>(null);
  const [rejecting, setRejecting] = useState<string | null>(null);
  const [reason, setReason] = useState("");
  const [error, setError] = useState<string | null>(null);
  const sorted = [...payments].sort((a, b) =>
    (a.created_at ?? "").localeCompare(b.created_at ?? "")
  );

  async function decide(paymentId: string, approve: boolean) {
    setBusy(paymentId);
    setError(null);
    const failure = failureMessage(
      await verifyReservationPayment({
        paymentId,
        approve,
        reason: approve ? "" : reason,
      })
    );
    setBusy(null);
    if (failure) return setError(failure);
    toast.success(t(approve ? "payments.verified_done" : "payments.rejected_done"));
    setRejecting(null);
    setReason("");
    router.refresh();
  }

  return (
    <section className="card-elevated rounded-3xl p-5" data-testid="reservation-payments">
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <h2 className="font-display text-2xl text-ojo-cream">{t("payments_title")}</h2>
        <p className="text-sm text-ojo-cream/70">
          {t("payments.summary", {
            verified: formatMoney(summary.verified, locale),
            pending: formatMoney(summary.pending, locale),
          })}
        </p>
      </div>
      {sorted.length === 0 ? (
        <p className="mt-3 text-sm text-ojo-cream/70">{t("payments.empty")}</p>
      ) : (
        <ul className="mt-3 divide-y divide-ojo-line">
          {sorted.map((p) => (
            <li key={p.id} className="py-3" data-testid="reservation-payment">
              <div className="flex flex-wrap items-start justify-between gap-2">
                <div className="min-w-0">
                  <p className="font-semibold tabular-nums text-ojo-cream">
                    {formatMoney(Number(p.amount), locale)} ·{" "}
                    {t(`payments.methods.${p.method}`)}
                  </p>
                  {p.created_at && (
                    <p className="text-xs text-ojo-cream/65">
                      {formatDate(p.created_at, locale)}
                    </p>
                  )}
                  {p.note && (
                    <p className="text-xs text-ojo-cream/70 [overflow-wrap:anywhere]">
                      {p.note}
                    </p>
                  )}
                  {p.rejected_reason && (
                    <p className="text-xs text-ojo-danger [overflow-wrap:anywhere]">
                      {t("payments.rejected_reason", { reason: p.rejected_reason })}
                    </p>
                  )}
                  {p.receipt_url && <ReceiptLink reference={p.receipt_url} />}
                </div>
                <span
                  className={cn(
                    "flex-none rounded-full border px-2.5 py-0.5 text-[10px] uppercase tracking-widest",
                    STATUS_TONE[p.status]
                  )}
                >
                  {t(`payments.status.${p.status}`)}
                </span>
              </div>
              {open && p.status === "por_verificar" && (
                <div className="mt-3 space-y-2">
                  {rejecting === p.id && (
                    <label className="block text-xs text-ojo-cream/70">
                      {t("payments.reject_reason")}
                      <textarea
                        value={reason}
                        onChange={(e) => setReason(e.target.value)}
                        maxLength={REASON_MAX}
                        rows={2}
                        className={`${FIELD} mt-1 h-auto py-2`}
                        data-testid="reservation-reject-reason"
                      />
                    </label>
                  )}
                  <div className="flex flex-wrap gap-2">
                    <button
                      type="button"
                      onClick={() => void decide(p.id, true)}
                      disabled={busy !== null}
                      className={GOLD}
                      data-testid="reservation-payment-verify"
                    >
                      {busy === p.id && (
                        <Loader2 className="h-4 w-4 animate-spin" aria-hidden />
                      )}
                      {t("payments.verify")}
                    </button>
                    {rejecting === p.id ? (
                      <button
                        type="button"
                        onClick={() => void decide(p.id, false)}
                        disabled={busy !== null}
                        className={DANGER}
                        data-testid="reservation-payment-reject-submit"
                      >
                        {t("payments.reject_submit")}
                      </button>
                    ) : (
                      <button
                        type="button"
                        onClick={() => {
                          setRejecting(p.id);
                          setReason("");
                        }}
                        className={BUTTON}
                        data-testid="reservation-payment-reject"
                      >
                        {t("payments.reject")}
                      </button>
                    )}
                  </div>
                </div>
              )}
            </li>
          ))}
        </ul>
      )}
      {error && (
        <p
          role="alert"
          className="mt-2 text-sm text-ojo-danger"
          data-testid="reservation-payment-error"
        >
          {error}
        </p>
      )}
      {open && <RegisterPaymentForm reservationId={reservationId} />}
    </section>
  );
}
