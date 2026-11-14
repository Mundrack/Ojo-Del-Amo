"use client";

import { useCallback, useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { PRIVACY_VERSION } from "@/lib/legal";
import { clearCart, type CartLine } from "@/lib/cart-store";
import type { ReservationPlan } from "@/lib/guided-reservation-pure";
import { useFriendlyError } from "@/lib/i18n/use-errors";
import type { OrderDetails } from "@/lib/order-flow-pure";
import type { CheckoutForm } from "@/lib/order-payload-pure";
import type { SubmitFailure } from "@/lib/order-flow/use-order-submit";
import type { useReceiptUpload } from "@/lib/order-flow/use-receipt-upload";
import { useRejectionMessage } from "@/lib/order-flow/use-rejection-message";
import { rememberOrder } from "@/lib/order-tracking";
import { rememberConsent } from "@/lib/legal-consent";
import {
  buildReservationPayload,
  reservationAccounts,
} from "@/lib/reservation-payload-pure";
import { acceptPrivacyVersion, newClientRef } from "@/lib/services/orders";
import { createReservation } from "@/lib/services/reservations";

/**
 * Confirmar la reserva por cuentas (6.1, parte B): sube el comprobante del
 * anticipo, llama a `create_reservation` (que crea la reserva y el pedido de
 * cada cuenta con `create_order`, en una transacción, y calcula el anticipo),
 * descarta el comprobante si se rechaza y, si entra, recuerda el pedido de
 * cada cuenta en el teléfono, vacía el carrito y lleva al seguimiento de la
 * primera. Devuelve el fallo para la pantalla, o null si todo fue bien.
 */
export function useReservationSubmit(receipt: ReturnType<typeof useReceiptUpload>) {
  const t = useTranslations("checkout");
  const tg = useTranslations("guided.errors");
  const friendly = useFriendlyError();
  const router = useRouter();
  const rejectionMessage = useRejectionMessage();
  // Clave de idempotencia (DR42): una por intento; se renueva al confirmar.
  const [clientRef, setClientRef] = useState<string>(newClientRef);

  return useCallback(
    async (
      details: OrderDetails,
      form: CheckoutForm,
      plan: ReservationPlan,
      cart: CartLine[],
      userId: string | null,
      needsConsent: boolean
    ): Promise<SubmitFailure | null> => {
      const uploaded = await receipt.upload();
      if (uploaded && !uploaded.ok) {
        return {
          message:
            uploaded.reason === "format"
              ? t("receipt_format")
              : friendly(uploaded.error, t("upload_failed")),
          outOfStock: false,
        };
      }
      const receiptPath = uploaded ? uploaded.path : null;
      const { result, error } = await createReservation(
        buildReservationPayload(
          details,
          form,
          plan,
          clientRef,
          uploaded ? uploaded.url : null,
          PRIVACY_VERSION
        ),
        reservationAccounts(plan, form.name, cart)
      );
      if (error || !result) {
        if (receiptPath) await receipt.discard(receiptPath);
        return { message: friendly(error, t("order_failed")), outOfStock: false };
      }
      if (!result.ok) {
        if (receiptPath) await receipt.discard(receiptPath);
        const message = rejectionMessage(result);
        return {
          // Con cuentas separadas, de quién era el plato que falló.
          message:
            plan.split && result.account
              ? tg("account_failed", { account: result.account, message })
              : message,
          outOfStock: result.error === "out_of_stock",
        };
      }

      setClientRef(newClientRef());
      for (const order of result.orders) rememberOrder(order.id);
      if (userId && needsConsent) await acceptPrivacyVersion(userId);
      // 6.6 (B6.2): este teléfono no vuelve a pedir la casilla de esta versión.
      if (needsConsent) rememberConsent(PRIVACY_VERSION);
      clearCart();
      const first = result.orders[0];
      if (first) router.push(`/pedido/${first.id}?nuevo=1`);
      return null;
    },
    [clientRef, friendly, receipt, rejectionMessage, router, t, tg]
  );
}
