"use client";

import Link from "next/link";
import { Calendar, FileText, ShieldCheck, Users } from "lucide-react";
import { useLocale, useTranslations } from "next-intl";
import { reservationsHref } from "@/lib/admin-orders-pure";
import { ACCOUNT_MERGED_REASON } from "@/lib/reservation-merge-pure";
import { formatDate, formatMoney, formatQuantity } from "@/lib/utils";
import type { Order } from "@/lib/types";
import ReceiptLink from "../ReceiptLink";
import OrderCardLines from "./OrderCardLines";
import { PAY_METHOD_META } from "./order-card-meta";

/** Decimales de la distancia de entrega («3,2 km»). */
const KM_DECIMALS = 1;

/** Cuerpo de la tarjeta: ítems con sus notas, pago, entrega, reserva, alergias y factura. */
export default function OrderCardDetails({
  order,
}: {
  order: Order & { online_reverse?: "pending" | "failed" | null };
}) {
  const t = useTranslations("admin.orders");
  const locale = useLocale();
  const method =
    order.payment_method && PAY_METHOD_META[order.payment_method]
      ? order.payment_method
      : "pendiente";
  const PayMethodIcon = PAY_METHOD_META[method].Icon;
  return (
    <>
      <OrderCardLines order={order} />

      <div className="mt-4 space-y-1.5 text-xs text-ojo-cream/70">
        <p className="inline-flex items-center gap-1.5">
          <PayMethodIcon className="w-3 h-3 text-ojo-gold" />
          {t(`payment_method.${method}`)}
          {order.online_payment && (
            <span className="text-ojo-gold/80" data-testid="order-online-payment">
              · {t("card.online_payment")}
            </span>
          )}
          {/* F-140: la anulación en PayPhone de un cobro devuelto. */}
          {order.online_reverse && (
            <span
              className={
                order.online_reverse === "failed" ? "text-ojo-ember" : "text-ojo-gold"
              }
              data-testid="order-online-reverse"
            >
              ·{" "}
              {t(
                order.online_reverse === "failed"
                  ? "card.online_reverse_failed"
                  : "card.online_reverse_pending"
              )}
            </span>
          )}
          {order.paid_at && (
            <span className="text-ojo-cream/65">
              · {t("card.paid_at", { date: formatDate(order.paid_at, locale) })}
            </span>
          )}
        </p>
        {order.address && (
          <p>
            {t("card.delivery_label")}{" "}
            <span className="text-ojo-cream/90">{order.address}</span>
            {order.delivery_reference && (
              <span className="text-ojo-cream/70">
                {" "}
                · {t("card.reference", { reference: order.delivery_reference })}
              </span>
            )}
          </p>
        )}
        {order.delivery_fee != null &&
          (Number(order.delivery_fee) > 0 || !!order.delivery_fee_source) && (
            <p>
              {t("card.fee_label")}{" "}
              <span className="text-ojo-cream/90">
                {Number(order.delivery_fee) > 0
                  ? formatMoney(order.delivery_fee, locale)
                  : t("card.fee_free")}
              </span>
              {order.delivery_fee_source && (
                <span className="text-ojo-cream/70">
                  {" "}
                  ·{" "}
                  {order.delivery_fee_source === "manual"
                    ? t("card.fee_manual")
                    : t("card.fee_distance")}
                </span>
              )}
              {order.delivery_distance_km != null && (
                <span className="text-ojo-cream/70">
                  {" "}
                  ·{" "}
                  {formatQuantity(Number(order.delivery_distance_km), locale, "km", {
                    digits: KM_DECIMALS,
                  })}
                </span>
              )}
            </p>
          )}
        {Number(order.service_charge ?? 0) > 0 && (
          <p data-testid="order-service-charge">
            {t("card.service_label")}{" "}
            <span className="text-ojo-cream/90">
              {formatMoney(Number(order.service_charge), locale)}
            </span>
          </p>
        )}
        {order.reservation_at && (
          <p className="inline-flex items-center gap-1.5 flex-wrap">
            <Calendar className="w-3 h-3 text-ojo-gold" />
            <span>
              {t("card.reservation", { date: formatDate(order.reservation_at, locale) })}
            </span>
            {order.people_count != null && (
              <span className="inline-flex items-center gap-1 ml-1">
                · <Users className="w-3 h-3" />{" "}
                {t("card.people", { count: order.people_count })}
              </span>
            )}
          </p>
        )}
        {order.reservation_account && (
          <Link
            href={reservationsHref(order.reservation_account.reservation_id)}
            className="inline-block text-ojo-gold hover:underline [overflow-wrap:anywhere]"
            data-testid="order-reservation-link"
          >
            {t("card.reservation_link", { name: order.reservation_account.name })}
          </Link>
        )}
        {order.notes && (
          <p className="italic text-ojo-cream/70">&ldquo;{order.notes}&rdquo;</p>
        )}
        {/* Alergia: dato de salud declarado con autorización; cocina debe verlo */}
        {order.allergy_notes && (
          <p className="rounded-lg border border-ojo-ember/50 bg-ojo-ember/10 px-2.5 py-1.5 text-xs text-ojo-ember">
            {t("card.allergy", { notes: order.allergy_notes })}
          </p>
        )}
        {order.status === "cancelada" && order.cancel_reason_code && (
          <OrderCancelNote order={order} />
        )}

        {order.billing_type === "factura" && (
          <div className="mt-2 rounded-xl border border-ojo-gold/30 bg-ojo-gold/5 p-2.5 space-y-1">
            <p className="inline-flex items-center gap-1 text-[10px] tracking-widest uppercase text-ojo-gold">
              <FileText className="w-3 h-3" /> {t("card.invoice")}
            </p>
            {order.billing_name && (
              <p className="text-xs text-ojo-cream/90">{order.billing_name}</p>
            )}
            {order.billing_id && (
              <p className="text-xs text-ojo-cream/70">
                {t("card.billing_id", { id: order.billing_id })}
              </p>
            )}
            {order.billing_email && (
              <p className="text-xs text-ojo-cream/70">{order.billing_email}</p>
            )}
            {order.billing_address && (
              <p className="text-xs text-ojo-cream/70">{order.billing_address}</p>
            )}
          </div>
        )}

        {order.payment_receipt_url && (
          <ReceiptLink reference={order.payment_receipt_url} />
        )}
        {order.payment_verified_at && (
          <p className="inline-flex items-center gap-1 text-[11px] text-ojo-ok">
            <ShieldCheck className="w-3 h-3" />{" "}
            {t("card.payment_verified", {
              date: formatDate(order.payment_verified_at, locale),
            })}
          </p>
        )}
      </div>
    </>
  );
}

/** 3.5 (P4): por qué se canceló o se anuló el pedido, y si se devolvió el dinero. */
function OrderCancelNote({ order }: { order: Order }) {
  const t = useTranslations("admin.orders");
  const code = order.cancel_reason_code ?? "";
  // B6.7: la cuenta de una reserva que se juntó con otra no es una cancelación de verdad.
  if (code === ACCOUNT_MERGED_REASON)
    return (
      <p className="text-xs text-ojo-cream/70" data-testid="order-cancel-note">
        {t("adjust.merged")}
      </p>
    );
  return (
    <p className="text-xs text-ojo-danger" data-testid="order-cancel-note">
      {t(order.cancel_kind === "void" ? "adjust.voided_with" : "adjust.cancelled_with", {
        reason: t.has(`reasons.${code}`) ? t(`reasons.${code}`) : code,
      })}
      {order.payment_status === "reembolsada" && ` · ${t("adjust.refunded")}`}
    </p>
  );
}
