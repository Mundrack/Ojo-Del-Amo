"use client";

import { useCallback, useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import type { ChargeChoice } from "@/lib/billing-rule-pure";
import { updateOrderStatus } from "@/lib/services/order-admin";
import { confirmPayment } from "@/lib/services/payments";
import { failureMessage } from "@/lib/services/settings";
import type { Order, OrderStatus } from "@/lib/types";
import { scheduleOrdersRefresh } from "@/lib/order-flow/refresh-orders";

/**
 * Acciones de la tarjeta del pedido (H17 parte `OrderCard.tsx`): avanzar la
 * cocina, cobrar o revertir, y cancelar o anular (eliminar ya no existe:
 * desde P4c nada se borra, R6). Si otra pantalla ya movió el pedido, avisa y
 * recarga en vez de pisar su cambio. Desde 3.3 el cobro va por
 * `confirm_payment` (con el comprobante), desde P4c la reversión en dos
 * pasos (`request_revert` y `decide_refund`; `revert_payment` solo responde
 * `revert_request_required`) y desde P4 cancelar y anular por `cancel_order`
 * y `void_order` (motivo y autorización, `OrderAdjustDialog`): esos PATCH los
 * rechaza la base. Desde el 20-oct los avisos también van por
 * `admin.orders.card` (antes eran textos fijos en español, DR4).
 */
export function useOrderCard(order: Order) {
  const t = useTranslations("admin.orders");
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const refresh = useCallback(
    // Junto con el aviso de Realtime del mismo cambio: un solo refresco (H33).
    () => scheduleOrdersRefresh(() => router.refresh()),
    [router]
  );

  const afterChange = useCallback(
    (changed: boolean, error: unknown, success: string) => {
      if (error) return toast.error(friendlyError(error));
      if (!changed) toast.error(t("card.stale"));
      else toast.success(success);
      refresh();
    },
    [refresh, t]
  );

  const updateKitchen = useCallback(
    async (to: OrderStatus) => {
      setBusy(true);
      // D95 (F-267): con la revisión de los platos que vio esta pantalla; si
      // otra le agregó o rehízo un plato, la base no cambia nada y avisa
      // «cambió en otra pantalla» (card.stale), y la lista trae lo nuevo.
      const { changed, error } = await updateOrderStatus(
        order.id,
        order.status,
        to,
        order.items_revision
      );
      setBusy(false);
      afterChange(changed, error, t("card.status_updated"));
    },
    [afterChange, order.id, order.items_revision, order.status, t]
  );

  /**
   * Cobra con el comprobante elegido. null si salió bien (avisa con el número
   * de la factura, o con el mensaje si la venta quedó sin comprobante); si
   * no, el `message` de la base para el cuadro. Manda lo que mostró «Cobrar»:
   * el total que se fijó al abrirlo (F-249; desde F-266, D75, no el de la
   * tarjeta en ese momento, que el refresco en vivo pudo cambiar) y, con el
   * anticipo de una reserva, lo que faltaba cobrar (F-262). Si la base ve otra
   * cosa no cobra, y la lista se pone al día.
   */
  const charge = useCallback(
    async (choice: ChargeChoice): Promise<string | null> => {
      const res = await confirmPayment({
        orderId: order.id,
        expectedTotal: choice.expectedTotal,
        expectedDue: choice.expectedDue,
        method: choice.method,
        billing: choice.billing,
      });
      const failure = failureMessage(res);
      if (failure) {
        // Otra pantalla ya lo cobró o cambió el total: la lista se pone al día.
        if (res.result?.ok === false && res.result.error === "invalid_state") refresh();
        return failure;
      }
      const done = res.result as {
        number?: string | null;
        invoice_message?: string | null;
      };
      if (done.number) toast.success(t("charge.done_invoice", { number: done.number }));
      else if (done.invoice_message)
        toast.warning(t("charge.done_uninvoiced", { message: done.invoice_message }));
      else toast.success(t("charge.done"));
      refresh();
      return null;
    },
    [order.id, refresh, t]
  );

  /**
   * La base ya hizo la acción autorizada (revertir, cancelar o anular, con su
   * cuadro): avisa con `message` y recarga.
   */
  const afterAuthorized = useCallback(
    (message: string) => {
      toast.success(message);
      refresh();
    },
    [refresh]
  );

  return { busy, updateKitchen, charge, afterAuthorized, refresh };
}
