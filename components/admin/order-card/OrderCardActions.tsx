"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import {
  Bike,
  DollarSign,
  FileText,
  Flame,
  Hourglass,
  Loader2,
  PackageCheck,
  RotateCcw,
  ShieldCheck,
} from "lucide-react";
import type { DeliveredOrder } from "@/lib/dispatch-pure";
import { hasSalesInvoice, type WithInvoiceBadge } from "@/lib/sri-pure";
import type { WithRefundRequest } from "@/lib/refund-pure";
import { offersPaymentFix, reviewFor } from "@/lib/payment-fix-pure";
import type { WithReceiptMissing } from "@/lib/receipt-later-pure";
import { canReopenToKitchen } from "@/lib/reopen-pure";
import type { MenuItem, OrderStatus, PaymentStatus } from "@/lib/types";
import { formatDate } from "@/lib/utils";
import { useOrderCard } from "@/lib/order-flow/use-order-card";
import { usePanelAccess } from "@/components/admin/PanelAccessProvider";
import OrderMoreMenu, { type MoreAction } from "./OrderMoreMenu";
import OrderCardDialogs, { type CardDialog } from "./OrderCardDialogs";

/** Desde la preparación ya no se cancela: se anula con autorización (P4). */
const VOIDABLE: readonly OrderStatus[] = ["preparando", "motorizado", "retirada"];
/** P5: un plato se rehace desde la preparación hasta la entrega. */
const REMAKEABLE: readonly OrderStatus[] = [...VOIDABLE, "entregado"];
/** P5: la cortesía, ya servido, solo en el local (en la mesa). */
const DINE_IN = ["restaurante", "reserva"];

const KITCHEN_ICON: Partial<
  Record<OrderStatus, React.ComponentType<{ className?: string }>>
> = {
  preparando: Flame,
  motorizado: Bike,
  retirada: PackageCheck,
  entregado: PackageCheck,
};

const PILL =
  "inline-flex items-center gap-2 rounded-full px-4 py-2 text-sm font-medium transition-all disabled:opacity-50";

/**
 * Botones de la tarjeta (P4c; propuesta C + D de
 * docs/dueno/negocio/flujo-del-pedido-y-botones.md, que el dueño integró el
 * 20-oct): a la vista, solo el siguiente paso de cocina y «Cobrar» cuando
 * falta; lo poco común va en «Más» (`OrderMoreMenu`):
 * - «Cancelar pedido» une cancelar y anular: el cuadro sabe si la cocina
 *   empezó y, si está cobrado, abre la devolución en dos pasos (P4b). No se
 *   ofrece en un pedido cobrado que ya pasó por «Entregado», aunque haya
 *   vuelto a la cocina: se prepara y se entrega (F-93, Q-B6.10);
 * - «Revertir pago», también en dos pasos (F-30), y, con o sin factura,
 *   «Corregir el cobro» (D100), si la forma de pago quedó mal;
 * - «Deshacer cancelación», solo los primeros 30 minutos (`order_can_undo`);
 * - «Volver a la cocina», con motivo (F-46), y «No lo retiraron», que cierra
 *   un pedido para llevar pagado como «No retirado» (R1; los dos de B6.6).
 * Sin «Eliminar»: un pedido no se borra (R6). Cada acción aparece solo con su
 * permiso y la base vuelve a validar todo. Con una devolución pedida el
 * pedido queda en pausa: sin cocina, con «Revisar devolución»; revertir un
 * cobro no pausa la cocina. Desde F-247, «Agregar platos», el primero de
 * «Más», en un ticket sin cobrar que la base acepta (`accepts_items`), con la
 * carta de la página (`menu`); desde D62, en el mismo ticket, «Quitar un
 * plato sin cobrar» (registrado por error o que salió y el cliente no se
 * queda, con la contraseña de quien autoriza).
 */
export default function OrderCardActions({
  order,
  payment,
  next,
  menu,
}: {
  order: DeliveredOrder &
    WithInvoiceBadge &
    WithRefundRequest &
    WithReceiptMissing & {
      can_undo?: boolean | null;
      delivered_paid?: boolean | null;
      /** F-247: la base dice si este ticket sin cobrar admite platos (`order_accepts_items`). */
      accepts_items?: boolean | null;
    };
  payment: PaymentStatus;
  next: OrderStatus | null;
  /** F-247: la carta de «Agregar platos»; null si no se pudo leer. */
  menu: MenuItem[] | null;
}) {
  const t = useTranslations("admin.orders");
  const locale = useLocale();
  const card = useOrderCard(order);
  const { busy, updateKitchen } = card;
  const { can } = usePanelAccess();
  const [open, setOpen] = useState<CardDialog>(null);
  const kitchen = can("orders.update_status");
  const cashier = can("payments.confirm");
  // Devolver o revertir lo pide quien cobra; autoriza otra persona.
  const reverter = cashier || can("payments.refund");
  // Cancelar o anular sin cobro lo pide la cocina; autoriza quien tiene el permiso.
  const canCancel = kitchen || can("payments.refund");
  const canVoid = kitchen || can("orders.adjust");
  // Rehacer y la cortesía también los pide la cocina; autoriza quien tiene el permiso.
  const canAdjust = canVoid;
  const s = order.status;
  const NextIcon = next ? KITCHEN_ICON[next] : null;
  const paid = payment === "pagada";
  const transfer = order.payment_method === "transferencia";
  // Con factura no se ofrece revertir (3.2: la etiqueta la ve todo el personal).
  const invoiced = hasSalesInvoice(order);
  const voidable = VOIDABLE.includes(s) || (s === "entregado" && !paid);
  const owed = paid && order.total > 0;
  const pending = order.refund_request ?? null;
  // Solo cancelar o anular con devolución pausan la cocina (revertir y quitar un plato, no).
  const paused = pending?.kind === "cancel" || pending?.kind === "void";
  // 6.4: la transferencia de la web sin su captura no pasa a la cocina (la base lo exige).
  const waitingReceipt = !!order.receipt_missing && !paid && s === "nueva";
  // P6a: quitar un plato deja al menos uno (quitarlos todos es cancelar).
  const units = (order.items ?? [])
    .filter((it) => (it.line_kind ?? "normal") === "normal")
    .reduce((sum, it) => sum + it.quantity, 0);
  // F-93: cobrado y ya entregado una vez, la base no lo devuelve ni lo anula.
  const deliveredPaid = paid && !!order.delivered_paid;
  const cancellable =
    !deliveredPaid &&
    (s === "nueva"
      ? owed
        ? reverter
        : canCancel
      : voidable && (owed ? reverter : canVoid));

  const more: MoreAction[] = [];
  // F-247: en «Más» y no a la vista (C + D del dueño, 20-oct: en la tarjeta,
  // solo el paso de cocina y «Cobrar»). Primero: es lo más común de la lista
  // en una mesa abierta, y así el foco no abre en «Cancelar pedido».
  if (order.accepts_items)
    more.push({
      key: "append",
      label: t("append.open"),
      onSelect: () => setOpen("append"),
    });
  // D62: con la misma regla de «Agregar platos»: lo abre quien agrega platos y
  // lo autoriza en el cuadro el dueño o quien anula, según el motivo (la base
  // lo exige a quien autoriza); queda al menos un plato.
  if (order.accepts_items && units > 1)
    more.push({
      key: "remove_unpaid",
      label: t("more.remove_unpaid"),
      danger: true,
      onSelect: () => setOpen("remove_unpaid"),
    });
  if (cancellable && !pending)
    more.push({
      key: "cancel",
      label: t("more.cancel"),
      danger: true,
      onSelect: () => setOpen(owed ? "refund" : s === "nueva" ? "cancel" : "void"),
    });
  if (reverter && s !== "cancelada" && paid && !invoiced && !pending)
    more.push({
      key: "revert",
      label: t("revert.open"),
      danger: true,
      onSelect: () => setOpen("revert"),
    });
  // D100: con o sin factura; la base decide qué pasa con ella.
  if (offersPaymentFix({ ...order, paid, pending: !!pending, canRequest: reverter }))
    more.push({
      key: "fix_payment",
      label: t("more.fix_payment"),
      danger: true,
      onSelect: () => setOpen("payment_fix"),
    });
  if (reverter && owed && s !== "cancelada" && !pending && units > 1)
    more.push({
      key: "remove",
      label: t("more.remove"),
      danger: true,
      onSelect: () => setOpen("remove"),
    });
  if (canAdjust && REMAKEABLE.includes(s) && !paused && (order.items ?? []).length > 0)
    more.push({
      key: "correct",
      label: t("more.correct"),
      onSelect: () => setOpen("correct"),
    });
  if (
    canAdjust &&
    !paused &&
    (s === "preparando" || (s === "entregado" && DINE_IN.includes(order.order_type)))
  )
    more.push({
      key: "courtesy",
      label: t("more.courtesy"),
      onSelect: () => setOpen("courtesy"),
    });
  if (kitchen && s === "cancelada" && order.can_undo)
    more.push({
      key: "undo",
      label: t("more.undo"),
      // F-83: sin la captura vuelve a «Nueva» (con otro plazo); con ella, a la cocina.
      onSelect: () => updateKitchen(order.receipt_missing ? "nueva" : "preparando"),
    });
  // F-46 con motivo; desde D94 no en un domicilio que ya salió (canReopenToKitchen).
  if (kitchen && canReopenToKitchen(order) && !paused)
    more.push({
      key: "reopen",
      label: t("more.reopen"),
      onSelect: () => setOpen("reopen"),
    });
  if (
    kitchen &&
    order.order_type === "para_llevar" &&
    (s === "preparando" || s === "retirada") &&
    paid &&
    !pending
  )
    more.push({
      key: "not_picked_up",
      label: t("more.not_picked_up"),
      onSelect: () => setOpen("not_picked_up"),
    });

  return (
    <div className="mt-5 flex flex-wrap items-center gap-2">
      {waitingReceipt && (
        <span className="inline-flex items-center gap-1.5 rounded-full border border-ojo-warn/50 bg-ojo-warn/10 px-3 py-1.5 text-xs text-ojo-warn">
          <Hourglass className="w-3.5 h-3.5" aria-hidden />
          {order.receipt_deadline_at
            ? t("card.receipt_waiting", {
                time: formatDate(order.receipt_deadline_at, locale),
              })
            : t("card.receipt_waiting_no_deadline")}
        </span>
      )}
      {kitchen && s !== "cancelada" && next && !paused && !waitingReceipt && (
        <button
          onClick={() => updateKitchen(next)}
          disabled={busy}
          className="inline-flex items-center gap-2 rounded-full bg-ojo-gold text-ojo-black px-4 py-2 text-sm font-medium hover:bg-ojo-gold-soft transition-all disabled:opacity-50"
        >
          {busy ? (
            <Loader2 className="w-3.5 h-3.5 animate-spin" />
          ) : (
            NextIcon && <NextIcon className="w-4 h-4" />
          )}
          {t(`next_step.${next}`)}
        </button>
      )}

      {cashier && s !== "cancelada" && payment === "pendiente" && (
        <button
          onClick={() => setOpen("charge")}
          disabled={busy}
          className={`${PILL} bg-ojo-ok text-ojo-black hover:bg-ojo-ok`}
        >
          {transfer ? (
            <ShieldCheck className="w-4 h-4" aria-hidden />
          ) : (
            <DollarSign className="w-4 h-4" aria-hidden />
          )}
          {transfer ? t("charge.open_verify") : t("charge.open")}
        </button>
      )}

      {pending && reverter && (
        <button
          onClick={() => setOpen(reviewFor(pending.kind).dialog)}
          disabled={busy}
          data-testid="refund-review"
          className="inline-flex items-center gap-2 rounded-full border border-ojo-warn/60 text-ojo-warn hover:bg-ojo-warn/10 px-4 py-2 text-sm transition-all"
        >
          <RotateCcw className="w-4 h-4" aria-hidden />
          {t(reviewFor(pending.kind).label)}
        </button>
      )}

      {reverter && paid && invoiced && (
        <p
          className="inline-flex items-center gap-2 text-xs text-ojo-cream/70"
          data-testid="order-has-invoice"
        >
          <FileText className="w-4 h-4 text-ojo-gold" aria-hidden />
          {t("revert.has_invoice")}
        </p>
      )}

      <OrderMoreMenu actions={more} />
      <OrderCardDialogs
        open={open}
        order={order}
        card={card}
        menu={menu}
        onClose={() => setOpen(null)}
      />
    </div>
  );
}
