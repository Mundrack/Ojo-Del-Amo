"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { CreditCard, Loader2 } from "lucide-react";
import { onlinePaymentRef } from "@/lib/online-payment";
import { ONLINE_PAYMENT_MINUTES } from "@/lib/online-payment-pure";
import { preparePayphone } from "@/lib/services/orders";

/**
 * 3b: el pedido se paga con tarjeta en línea y todavía no se pagó (el
 * cliente cerró PayPhone o el pago no se aprobó). «Pagar con tarjeta» vuelve
 * al formulario de PayPhone; solo desde el teléfono donde se pidió, que
 * guardó su client_ref. Sin pago a tiempo, la base lo anula sola.
 */
export default function OnlinePayBox({ orderId }: { orderId: string }) {
  const t = useTranslations("tracking");
  const locale = useLocale();
  const [busy, setBusy] = useState(false);
  // Se monta con el pedido ya cargado en el navegador: leer el teléfono aquí no cambia lo que pintó el servidor.
  const [ref] = useState(() => onlinePaymentRef(orderId));

  async function pay() {
    if (!ref) return;
    setBusy(true);
    const r = await preparePayphone(orderId, ref, locale);
    if (r.ok) {
      window.location.assign(r.url);
      return;
    }
    setBusy(false);
    toast.error(t("online_pay_failed"));
  }

  return (
    <div
      className="mt-6 rounded-2xl border border-ojo-gold/30 bg-ojo-gold/5 p-4 text-center"
      data-testid="online-pay-box"
    >
      <p className="text-sm text-ojo-cream">{t("online_pay_title")}</p>
      <p className="mt-1 text-[11px] text-ojo-cream/70">
        {t("online_pay_expires", { minutes: ONLINE_PAYMENT_MINUTES })}
      </p>
      {ref ? (
        <button
          type="button"
          onClick={() => void pay()}
          disabled={busy}
          className="mt-4 inline-flex h-12 items-center justify-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft px-6 text-sm font-medium text-ojo-black disabled:opacity-50"
        >
          {busy ? (
            <Loader2 className="w-4 h-4 animate-spin" />
          ) : (
            <CreditCard className="w-4 h-4" />
          )}
          {t("online_pay_button")}
        </button>
      ) : (
        <p className="mt-3 text-[11px] text-ojo-cream/70">
          {t("online_pay_other_device")}
        </p>
      )}
    </div>
  );
}
