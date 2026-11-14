"use client";

import { Calendar, ChevronDown, Store } from "lucide-react";
import { useLocale, useTranslations } from "next-intl";
import { cn, formatDate, formatMoney } from "@/lib/utils";
import type { Order, PaymentStatus } from "@/lib/types";
import type { WithInvoiceBadge } from "@/lib/sri-pure";
import type { WithRefundRequest } from "@/lib/refund-pure";
import { pendingChipKey } from "@/lib/payment-fix-pure";
import OrderInvoiceBadge from "./OrderInvoiceBadge";
import { KITCHEN_META, PAY_STATUS_META, TYPE_META } from "./order-card-meta";

const CHIP =
  "text-[9px] md:text-[10px] tracking-widest uppercase px-2 py-0.5 rounded-full border font-medium";

/**
 * Cabecera plegable de la tarjeta del pedido: cliente, tipo, estados y total.
 * Desde 2.3, un pedido de un día anterior lleva su fecha como marca
 * (`previousDay`, ya traducida por la página), y desde 3.2 la etiqueta de su
 * factura.
 */
export default function OrderCardHeader({
  order,
  payment,
  reservationOnly,
  previousDay = null,
  open,
  onToggle,
}: {
  order: Order & WithInvoiceBadge & WithRefundRequest;
  payment: PaymentStatus;
  reservationOnly: boolean;
  previousDay?: string | null;
  open: boolean;
  onToggle: () => void;
}) {
  const t = useTranslations("admin.orders");
  const locale = useLocale();
  const s = order.status;
  const kitchen = KITCHEN_META[s] ? s : "nueva";
  const kMeta = KITCHEN_META[kitchen];
  const pMeta = PAY_STATUS_META[payment];
  const type = TYPE_META[order.order_type] ? order.order_type : "restaurante";
  const TypeIcon = TYPE_META[type].Icon;
  return (
    <button
      onClick={onToggle}
      className="w-full p-4 md:p-6 flex justify-between items-center gap-3 md:gap-4"
    >
      <div className="text-left min-w-0 flex-1">
        <div className="flex items-center gap-2 flex-wrap">
          <p className="font-display text-lg md:text-xl text-ojo-cream truncate">
            {order.customer_name}
          </p>
          <span className="inline-flex items-center gap-1 text-[10px] tracking-widest uppercase text-ojo-muted">
            <TypeIcon className="w-3 h-3" /> {t(`order_type.${type}`)}
          </span>
        </div>
        <div className="mt-1.5 flex items-center gap-1.5 flex-wrap">
          {!reservationOnly && s !== "cancelada" && (
            <span className={cn(CHIP, kMeta.chip)}>{t(`kitchen_status.${kitchen}`)}</span>
          )}
          {order.not_picked_up_at && (
            <span
              className={cn(CHIP, "border-ojo-warn/60 text-ojo-warn bg-ojo-warn/10")}
              data-testid="order-not-picked-up"
            >
              {t("card.not_picked_up")}
            </span>
          )}
          {order.order_type === "reserva" && (
            <span
              className={cn(
                CHIP,
                "inline-flex items-center gap-1 border-ojo-gold/50 text-ojo-gold bg-ojo-gold/10"
              )}
            >
              <Calendar className="w-3 h-3" />
              {t("card.people_short", { count: order.people_count ?? "?" })}
            </span>
          )}
          {order.order_type === "restaurante" && order.table_number != null && (
            <span
              className={cn(
                CHIP,
                "inline-flex items-center gap-1 border-ojo-gold/60 text-ojo-gold bg-ojo-gold/15"
              )}
            >
              <Store className="w-3 h-3" />{" "}
              {t("card.table", { number: order.table_number })}
            </span>
          )}
          {s !== "cancelada" && (
            <span className={cn(CHIP, pMeta.chip)}>{t(`payment_status.${payment}`)}</span>
          )}
          {s === "cancelada" && (
            <span className={cn(CHIP, kMeta.chip)}>{t("kitchen_status.cancelada")}</span>
          )}
          <OrderInvoiceBadge badge={order.invoice_badge} className={CHIP} />
          {order.refund_request && (
            <span
              className={cn(CHIP, "border-ojo-warn/60 text-ojo-warn bg-ojo-warn/10")}
              data-testid="order-refund-pending"
            >
              {t(pendingChipKey(order.refund_request.kind))}
            </span>
          )}
          {previousDay && (
            <span
              className={cn(CHIP, "border-ojo-info/60 text-ojo-info bg-ojo-info/10")}
              data-testid="order-previous-day"
            >
              {previousDay}
            </span>
          )}
        </div>
        <p className="mt-1 text-[11px] md:text-xs text-ojo-cream/65">
          {formatDate(order.created_at, locale)}
          {order.customer_phone && ` · ${order.customer_phone}`}
        </p>
      </div>
      <div className="flex-none flex items-center gap-2 md:gap-3">
        <p className="font-display text-lg md:text-2xl gradient-text-gold">
          {formatMoney(order.total, locale)}
        </p>
        <ChevronDown
          className={cn(
            "w-5 h-5 text-ojo-muted transition-transform",
            open && "rotate-180"
          )}
        />
      </div>
    </button>
  );
}
