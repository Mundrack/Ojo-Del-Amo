"use client";

import { useTranslations } from "next-intl";
import { Landmark } from "lucide-react";
import { useDate, useMoney } from "@/lib/i18n/use-format";
import {
  kitchenStatusKey,
  orderTypeKey,
  paymentStatusKey,
  shortCode,
  showsPaymentBadge,
  type TrackedOrder,
} from "@/lib/order-tracking";
import { cn } from "@/lib/utils";
import { canPayOnline } from "@/lib/online-payment-pure";
import { receiptAsk } from "@/lib/receipt-later-pure";
import OnlinePayBox from "./OnlinePayBox";
import ReceiptBox from "./ReceiptBox";
import ReservationAccountBox from "./ReservationAccountBox";
import TrackingTimeline from "./TrackingTimeline";

/** Tarjeta del pedido: código, tipo, estado, total, pago, línea de tiempo y platos. */
export default function TrackingCard({ order }: { order: TrackedOrder }) {
  const t = useTranslations("tracking");
  const money = useMoney();
  const date = useDate();
  const isReserva = order.order_type === "reserva";
  const cancelled = order.status === "cancelada";
  const paid = order.payment_status === "pagada";
  // 6.4: falta la captura (del pedido o del anticipo): se pide aquí mismo.
  const ask = receiptAsk(order);
  const pendingTransfer = order.payment_method === "transferencia" && !paid && !ask;

  return (
    <div className="card-elevated rounded-3xl p-6 md:p-8">
      <div className="flex items-start justify-between gap-3 flex-wrap">
        <div>
          <p className="text-[10px] md:text-xs tracking-[0.3em] uppercase text-ojo-gold">
            {t("order_code", { code: shortCode(order.id) })} ·{" "}
            {t(`type.${orderTypeKey(order.order_type)}`)}
            {order.table_number != null &&
              ` · ${t("table_n", { n: order.table_number })}`}
          </p>
          <p className="mt-1.5 font-display text-2xl md:text-3xl text-ojo-cream">
            {t(
              `status.${kitchenStatusKey(order.status, order.order_type, order.not_picked_up)}`
            )}
          </p>
          <p className="mt-1 text-xs text-ojo-cream/65">{date(order.created_at)}</p>
          {order.not_picked_up && order.status === "entregado" && (
            <p
              className="mt-1 max-w-xs text-xs text-ojo-warn"
              data-testid="not-picked-up-note"
            >
              {t("not_picked_up_note")}
            </p>
          )}
        </div>
        <div className="text-right">
          <p className="font-display text-2xl gradient-text-gold tabular-nums">
            {money(order.total)}
          </p>
          {showsPaymentBadge(order) && (
            <span
              className={cn(
                "mt-1.5 inline-flex items-center gap-1 text-[10px] tracking-widest uppercase px-2 py-0.5 rounded-full border",
                paid
                  ? "border-ojo-ok/40 text-ojo-ok bg-ojo-ok/10"
                  : "border-ojo-warn/50 text-ojo-warn bg-ojo-warn/10"
              )}
            >
              {pendingTransfer && <Landmark className="w-3 h-3" />}
              {/* 6.4 (F-89): sin captura no está «en verificación»: falta. */}
              {ask === "order"
                ? t("payment.receipt_missing")
                : t(
                    `payment.${paymentStatusKey(order.payment_status, order.payment_method, order.online_payment)}`
                  )}
            </span>
          )}
        </div>
      </div>

      {cancelled ? (
        <div className="mt-6 rounded-2xl border border-ojo-danger/40 bg-ojo-danger/10 p-4 text-center">
          <p className="text-ojo-danger font-medium">{t("cancelled_title")}</p>
          <p className="mt-1 text-xs text-ojo-cream/70">{t("cancelled_hint")}</p>
        </div>
      ) : isReserva ? (
        <div className="mt-6 rounded-2xl border border-ojo-gold/30 bg-ojo-gold/5 p-4">
          <p className="text-sm text-ojo-cream">
            {order.people_count != null
              ? t("reservation_for", { count: order.people_count })
              : t("type.reservation")}
            {order.reservation_at && <> · {date(order.reservation_at)}</>}
          </p>
          {/* 6.1 B: la cuenta de una reserva, su anticipo y lo que falta. */}
          {order.reservation ? (
            <ReservationAccountBox r={order.reservation} />
          ) : (
            pendingTransfer && (
              <p className="mt-2 text-[11px] text-ojo-cream/70">
                {t("transfer_pending")}
              </p>
            )
          )}
        </div>
      ) : (
        <div className="mt-8">
          <TrackingTimeline orderType={order.order_type} status={order.status} />
          {pendingTransfer && (
            <p className="mt-5 text-[11px] text-ojo-cream/70 text-center">
              {t("transfer_pending")}
            </p>
          )}
        </div>
      )}

      {ask && <ReceiptBox order={order} ask={ask} />}

      {canPayOnline(order) && <OnlinePayBox orderId={order.id} />}

      {order.items.length > 0 && (
        <ul className="mt-7 pt-5 border-t border-ojo-line space-y-1.5">
          {order.items.map((it, i) => (
            <li key={i} className="text-sm text-ojo-cream/80 flex justify-between gap-3">
              <span>
                {it.quantity} × {it.name}
                {it.variant_label && (
                  <span className="text-ojo-muted"> · {it.variant_label}</span>
                )}
                {it.modifiers_label && (
                  <span className="block text-xs text-ojo-gold/80">
                    {it.modifiers_label}
                  </span>
                )}
              </span>
              <span className="text-ojo-cream/70 tabular-nums">{money(it.subtotal)}</span>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
