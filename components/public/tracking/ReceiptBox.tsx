"use client";

import { useEffect, useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { CheckCircle2, Loader2, Send } from "lucide-react";
import { toast } from "sonner";
import { DEFAULT_LOCALE } from "@/i18n/config";
import { useDate, useMoney } from "@/lib/i18n/use-format";
import { useFriendlyError } from "@/lib/i18n/use-errors";
import { useReceiptUpload } from "@/lib/order-flow/use-receipt-upload";
import { useRejectionMessage } from "@/lib/order-flow/use-rejection-message";
import { receiptDeadline, type ReceiptAsk } from "@/lib/receipt-later-pure";
import type { TrackedOrder } from "@/lib/order-tracking";
import { fetchPaymentSettings } from "@/lib/services/orders";
import { attachOrderReceipt } from "@/lib/services/receipts";
import type { PaymentSettings } from "@/lib/types";
import BankDetails from "@/components/public/checkout/BankDetails";
import ReceiptUploader from "@/components/public/checkout/ReceiptUploader";

/**
 * 6.4 (B6.1): la captura de la transferencia, después de confirmar. Muestra
 * la cuenta para transferir y el plazo; la captura se sube al bucket y
 * `attach_order_receipt` la liga al pedido (o al anticipo de su reserva). Si
 * la base la rechaza, el archivo se encola para borrarlo y se muestra su
 * mensaje (fuera del español, la traducción de su código, como los rechazos
 * de `create_order`). El seguimiento deja de mostrar este recuadro cuando la
 * base ya tiene la captura.
 */
export default function ReceiptBox({
  order,
  ask,
}: {
  order: TrackedOrder;
  ask: ReceiptAsk;
}) {
  const t = useTranslations("tracking.receipt");
  const tc = useTranslations("checkout");
  // Fuera del español, los rechazos propios de la captura (invalid_state y
  // not_found dicen otra cosa en errors.create_order); en español, el
  // mensaje del servidor tal cual.
  const te = useTranslations("errors.receipt");
  const locale = useLocale();
  const money = useMoney();
  const friendly = useFriendlyError();
  const rejectionMessage = useRejectionMessage();
  const date = useDate();
  const receipt = useReceiptUpload();
  const [sent, setSent] = useState(false);
  // Subir y ligar es un solo paso para quien toca el botón.
  const [busy, setBusy] = useState(false);
  // Datos para transferir: undefined = cargando, null = sin configurar.
  const [bank, setBank] = useState<PaymentSettings | null | undefined>(undefined);
  useEffect(() => {
    let active = true;
    fetchPaymentSettings().then((settings) => {
      if (active) setBank(settings);
    });
    return () => {
      active = false;
    };
  }, []);

  const deadline = receiptDeadline(order);
  const advance = ask === "advance";

  async function send() {
    setBusy(true);
    try {
      await attach();
    } finally {
      setBusy(false);
    }
  }

  async function attach() {
    const uploaded = await receipt.upload();
    if (!uploaded) return;
    if (!uploaded.ok) {
      toast.error(
        uploaded.reason === "format"
          ? tc("receipt_format")
          : friendly(uploaded.error, tc("upload_failed"))
      );
      return;
    }
    const { result, error } = await attachOrderReceipt(order.id, uploaded.url);
    if (error || !result?.ok) {
      await receipt.discard(uploaded.path);
      toast.error(
        result && !result.ok
          ? locale !== DEFAULT_LOCALE && te.has(result.error)
            ? te(result.error)
            : rejectionMessage(result)
          : friendly(error, tc("upload_failed"))
      );
      return;
    }
    receipt.clear();
    setSent(true);
    toast.success(t("sent"));
  }

  if (sent) {
    return (
      <div
        className="mt-6 flex items-start gap-2 rounded-2xl border border-ojo-ok/40 bg-ojo-ok/10 p-4 text-sm text-ojo-ok"
        data-testid="receipt-box-sent"
      >
        <CheckCircle2 className="mt-0.5 h-4 w-4 flex-none" aria-hidden />
        <p>{t("sent")}</p>
      </div>
    );
  }

  return (
    <section
      id="captura"
      className="mt-6 space-y-4 rounded-3xl border border-ojo-gold/50 bg-ojo-gold/5 p-4"
      data-testid="receipt-box"
    >
      <div>
        <h3 className="font-semibold text-ojo-cream">
          {advance ? t("title_advance") : t("title")}
        </h3>
        {deadline && (
          <p className="mt-1 text-sm text-ojo-cream/75">
            {advance
              ? t("hint_advance", {
                  time: date(deadline),
                  amount: money(order.reservation?.advance_expected ?? 0),
                })
              : t("hint", { time: date(deadline) })}
          </p>
        )}
      </div>
      <BankDetails bank={bank} />
      <ReceiptUploader receipt={receipt} />
      <button
        type="button"
        onClick={send}
        disabled={!receipt.file || busy}
        className="flex h-12 w-full items-center justify-center gap-2 rounded-full bg-ojo-gold font-medium text-ojo-black transition-colors hover:bg-ojo-gold-soft disabled:opacity-50"
        data-testid="receipt-send"
      >
        {busy ? (
          <Loader2 className="h-4 w-4 animate-spin" aria-hidden />
        ) : (
          <Send className="h-4 w-4" aria-hidden />
        )}
        {busy ? t("sending") : t("send")}
      </button>
    </section>
  );
}
