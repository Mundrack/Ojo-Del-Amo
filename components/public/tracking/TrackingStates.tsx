"use client";

import Link from "next/link";
import { useTranslations } from "next-intl";
import { m } from "framer-motion";
import { CalendarCheck, Check, Loader2, XCircle } from "lucide-react";
import type { TrackedOrder } from "@/lib/order-tracking";
import { receiptAsk } from "@/lib/receipt-later-pure";

/** Mientras se busca el pedido. */
export function TrackingLoading() {
  const t = useTranslations("tracking");
  return (
    <div className="py-24 text-center">
      <Loader2 className="w-8 h-8 animate-spin text-ojo-gold mx-auto" />
      <p className="mt-4 text-sm text-ojo-cream/70">{t("searching")}</p>
    </div>
  );
}

/** El pedido no existe o no se pudo cargar (con reintento solo en el fallo). */
export function TrackingMissing({
  failed,
  onRetry,
}: {
  failed: boolean;
  onRetry: () => void;
}) {
  const t = useTranslations("tracking");
  return (
    <div className="card-elevated rounded-3xl p-10 text-center max-w-lg mx-auto">
      <XCircle className="w-10 h-10 text-ojo-muted mx-auto" />
      <p className="mt-4 text-ojo-cream/80">
        {failed ? t("fetch_error") : t("not_found")}
      </p>
      {failed && (
        <button
          type="button"
          onClick={onRetry}
          className="mt-6 mr-3 inline-flex rounded-full border border-ojo-line hover:border-ojo-gold text-ojo-cream px-6 py-3 font-medium"
        >
          {t("retry")}
        </button>
      )}
      <Link
        href="/pedido"
        className="mt-6 inline-flex rounded-full bg-ojo-gold text-ojo-black px-6 py-3 font-medium hover:bg-ojo-gold-soft"
      >
        {t("place_order")}
      </Link>
    </div>
  );
}

/** Confirmación grande al llegar recién creado el pedido (`?nuevo=1`). */
export function TrackingConfirmation({ order }: { order: TrackedOrder }) {
  const t = useTranslations("tracking");
  const isReserva = order.order_type === "reserva";
  const pendingTransfer =
    order.payment_method === "transferencia" && order.payment_status !== "pagada";
  // 6.4: sin la captura, lo que sigue es subirla (el recuadro de abajo).
  const ask = receiptAsk(order);
  return (
    <m.div
      initial={{ opacity: 0, y: 16 }}
      animate={{ opacity: 1, y: 0 }}
      className="text-center mb-10"
    >
      <m.div
        initial={{ scale: 0 }}
        animate={{ scale: 1 }}
        transition={{ type: "spring", damping: 12, stiffness: 200, delay: 0.15 }}
        className="w-24 h-24 md:w-28 md:h-28 mx-auto rounded-full bg-ojo-ok/15 border-2 border-ojo-ok/50 grid place-items-center"
      >
        {isReserva ? (
          <CalendarCheck className="w-12 h-12 text-ojo-ok" />
        ) : (
          <Check className="w-14 h-14 text-ojo-ok" strokeWidth={3} />
        )}
      </m.div>
      <h1 className="mt-6 font-display text-4xl md:text-5xl text-ojo-cream">
        {isReserva ? t("reservation_received") : t("order_received")}
      </h1>
      <p className="mt-3 text-base md:text-lg text-ojo-cream/75 max-w-md mx-auto">
        {ask === "advance"
          ? t("receipt.now_advance")
          : ask === "order"
            ? t("receipt.now_order")
            : isReserva
              ? pendingTransfer
                ? t("reservation_transfer_message")
                : t("reservation_message")
              : pendingTransfer
                ? t("transfer_message")
                : t("kitchen_message")}
      </p>
    </m.div>
  );
}
