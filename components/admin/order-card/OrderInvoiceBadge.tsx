"use client";

import { useTranslations } from "next-intl";
import { cn } from "@/lib/utils";
import type { OrderInvoiceBadge as Badge } from "@/lib/sri-pure";

/** El color de la etiqueta por el estado de la factura (tokens de estado). */
const TONE: Record<string, string> = {
  autorizada: "border-ojo-ok/60 text-ojo-ok bg-ojo-ok/10",
  devuelta: "border-ojo-danger/60 text-ojo-danger bg-ojo-danger/10",
  no_autorizada: "border-ojo-danger/60 text-ojo-danger bg-ojo-danger/10",
  sin_comprobante: "border-ojo-danger/60 text-ojo-danger bg-ojo-danger/10",
};
const PENDING = "border-ojo-info/60 text-ojo-info bg-ojo-info/10";

/**
 * La etiqueta de la factura en la cabecera de la tarjeta (3.2,
 * `order_invoice_badge`): «Factura 001-001-000000003 · Autorizada», o «Sin
 * comprobante» si la venta cobrada no se pudo facturar. La ve todo el
 * personal que ve el pedido; nunca trae los datos del comprador. Reemplaza
 * al botón «Facturar»: las facturas se manejan en Gerencia → Facturación.
 */
export default function OrderInvoiceBadge({
  badge,
  className,
}: {
  badge: Badge | null | undefined;
  className: string;
}) {
  const t = useTranslations("admin.orders");
  const tStatus = useTranslations("admin.config.invoicing.statuses");
  const tu = useTranslations("admin.invoicing.badge");
  if (!badge) return null;
  return (
    <span
      className={cn(className, TONE[badge.status] ?? PENDING)}
      data-testid="order-invoice-badge"
    >
      {badge.number
        ? t("invoice_badge", {
            number: badge.number,
            status: tStatus.has(badge.status) ? tStatus(badge.status) : badge.status,
          })
        : tu("uninvoiced")}
    </span>
  );
}
