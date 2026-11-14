"use client";

import dynamic from "next/dynamic";
import { initialChargeBilling } from "@/lib/billing-rule-pure";
import type { DeliveredOrder } from "@/lib/dispatch-pure";
import type { WithInvoiceBadge } from "@/lib/sri-pure";
import type { WithRefundRequest } from "@/lib/refund-pure";
import type { useOrderCard } from "@/lib/order-flow/use-order-card";
import type { MenuItem } from "@/lib/types";
import type { AdjustMode } from "./OrderAdjustDialog";
import type { KitchenFixMode } from "./KitchenFixDialog";

/**
 * Los cuadros de cobrar, de agregar platos (F-247, con la carta), de
 * quitar un plato sin cobrar (D62), de cancelar o
 * anular, de devolver o revertir, de corregir un plato, de la
 * cortesía, de las correcciones de la cocina y, desde D100, de corregir el
 * cobro (con sus servicios y la autorización) se descargan al tocar el botón y no en la carga inicial de
 * Órdenes, la pantalla que la cocina usa todo el día (presupuesto de
 * JavaScript de H33).
 */
const ChargeDialog = dynamic(() => import("./ChargeDialog"));
const AppendItemsDialog = dynamic(() => import("./AppendItemsDialog"));
const OrderAdjustDialog = dynamic(() => import("./OrderAdjustDialog"));
const RefundDialog = dynamic(() => import("./RefundDialog"));
const CorrectItemDialog = dynamic(() => import("./CorrectItemDialog"));
const CourtesyDialog = dynamic(() => import("./CourtesyDialog"));
const RemoveItemDialog = dynamic(() => import("./RemoveItemDialog"));
const RemoveUnpaidItemDialog = dynamic(() => import("./RemoveUnpaidItemDialog"));
const KitchenFixDialog = dynamic(() => import("./KitchenFixDialog"));
const PaymentFixDialog = dynamic(() => import("./PaymentFixDialog"));

/** El cuadro abierto de la tarjeta (uno a la vez), o null. */
export type CardDialog =
  | "charge"
  | "append"
  | "refund"
  | "revert"
  | "remove"
  | "remove_unpaid"
  | "correct"
  | "courtesy"
  | "payment_fix"
  | AdjustMode
  | KitchenFixMode
  | null;

/**
 * El cuadro que la tarjeta tiene abierto (`OrderCardActions` decide cuál se
 * ofrece con su permiso; la base vuelve a validar todo).
 */
export default function OrderCardDialogs({
  open,
  order,
  card,
  menu,
  onClose,
}: {
  open: CardDialog;
  order: DeliveredOrder & WithInvoiceBadge & WithRefundRequest;
  card: Pick<ReturnType<typeof useOrderCard>, "charge" | "afterAuthorized" | "refresh">;
  /** F-247: la carta de «Agregar platos» (la de la página); null si no se pudo leer. */
  menu: MenuItem[] | null;
  onClose: () => void;
}) {
  const { charge, afterAuthorized, refresh } = card;
  switch (open) {
    case "charge":
      return (
        <ChargeDialog
          orderId={order.id}
          total={order.total}
          orderType={order.order_type}
          method={order.payment_method}
          verify={order.payment_method === "transferencia"}
          initial={initialChargeBilling(order)}
          onClose={onClose}
          onConfirm={charge}
        />
      );
    case "append":
      // Como las acciones autorizadas: avisa con el texto y recarga la lista.
      return (
        <AppendItemsDialog
          order={order}
          menu={menu}
          onClose={onClose}
          onDone={afterAuthorized}
          onStale={refresh}
        />
      );
    case "refund":
    case "revert":
      return (
        <RefundDialog
          order={order}
          action={open}
          pending={order.refund_request ?? null}
          onClose={onClose}
          onDone={afterAuthorized}
          onStale={refresh}
        />
      );
    case "payment_fix":
      // D100: corregir la forma de pago, con o sin factura (la base decide qué pasa con ella).
      return (
        <PaymentFixDialog
          order={order}
          pending={
            order.refund_request?.kind === "payment_fix" ? order.refund_request : null
          }
          onClose={onClose}
          onDone={afterAuthorized}
          onStale={refresh}
        />
      );
    case "remove":
      return (
        <RemoveItemDialog order={order} onClose={onClose} onDone={afterAuthorized} />
      );
    case "remove_unpaid":
      // D62: sin cobrar, el plato registrado por error o el que salió y el
      // cliente no se queda.
      return (
        <RemoveUnpaidItemDialog
          order={order}
          onClose={onClose}
          onDone={afterAuthorized}
        />
      );
    case "correct":
      return (
        <CorrectItemDialog order={order} onClose={onClose} onDone={afterAuthorized} />
      );
    case "courtesy":
      return <CourtesyDialog order={order} onClose={onClose} onDone={afterAuthorized} />;
    case "cancel":
    case "void":
      return (
        <OrderAdjustDialog
          order={order}
          mode={open}
          onClose={onClose}
          onDone={afterAuthorized}
        />
      );
    case "reopen":
    case "not_picked_up":
      return (
        <KitchenFixDialog
          order={order}
          mode={open}
          onClose={onClose}
          onDone={afterAuthorized}
        />
      );
    default:
      return null;
  }
}
