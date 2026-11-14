"use client";

import { useCallback, useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { PRIVACY_VERSION } from "@/lib/legal";
import { clearCart, type CartLine } from "@/lib/cart-store";
import { useFriendlyError } from "@/lib/i18n/use-errors";
import { rememberOrder } from "@/lib/order-tracking";
import { rememberConsent } from "@/lib/legal-consent";
import { rememberOnlinePayment } from "@/lib/online-payment";
import { type OrderDetails } from "@/lib/order-flow-pure";
import {
  buildOrderPayload,
  cartToItems,
  type CheckoutForm,
  type CreateOrderItem,
} from "@/lib/order-payload-pure";
import {
  acceptPrivacyVersion,
  createOrder,
  newClientRef,
  preparePayphone,
} from "@/lib/services/orders";
import type { useReceiptUpload } from "./use-receipt-upload";
import { useRejectionMessage } from "./use-rejection-message";

export type SubmitFailure = { message: string; outOfStock: boolean };

/**
 * Confirmar el pedido (H13a): sube el comprobante si hace falta, llama a
 * `create_order` (que recalcula precios, fuerza el estado y reserva stock
 * dentro de una transacción), descarta el comprobante si el pedido se
 * rechaza y, si entra, recuerda el pedido en el dispositivo, deja
 * constancia del consentimiento, vacía el carrito y lleva al seguimiento.
 * Devuelve el fallo para que la pantalla lo muestre, o null si todo fue bien.
 */
export function useOrderSubmit(receipt: ReturnType<typeof useReceiptUpload>) {
  const t = useTranslations("checkout");
  const locale = useLocale();
  const friendly = useFriendlyError();
  const router = useRouter();
  const rejectionMessage = useRejectionMessage();
  // Clave de idempotencia (DR42): una por intento; se renueva al confirmar.
  const [clientRef, setClientRef] = useState<string>(newClientRef);

  const submit = useCallback(
    async (
      details: OrderDetails,
      form: CheckoutForm,
      cart: CartLine[],
      userId: string | null,
      needsConsent: boolean,
      /** El pedido guiado (6.1) arma sus propias líneas; si no, las del carrito. */
      items: CreateOrderItem[] = cartToItems(cart)
    ): Promise<SubmitFailure | null> => {
      let receiptUrl: string | null = null;
      let receiptPath: string | null = null;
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
      if (uploaded) {
        receiptUrl = uploaded.url;
        receiptPath = uploaded.path;
      }

      const { result, error } = await createOrder(
        buildOrderPayload(details, form, clientRef, receiptUrl, PRIVACY_VERSION),
        items
      );
      if (error) {
        if (receiptPath) await receipt.discard(receiptPath);
        return { message: friendly(error, t("order_failed")), outOfStock: false };
      }
      if (!result || !result.ok) {
        if (receiptPath) await receipt.discard(receiptPath);
        return {
          message: result ? rejectionMessage(result) : t("order_failed"),
          outOfStock: result?.error === "out_of_stock",
        };
      }

      const orderRef = clientRef;
      setClientRef(newClientRef());
      rememberOrder(result.order_id);
      if (userId && needsConsent) await acceptPrivacyVersion(userId);
      // 6.6 (B6.2): este teléfono no vuelve a pedir la casilla de esta versión.
      if (needsConsent) rememberConsent(PRIVACY_VERSION);
      clearCart();
      // 3b: con tarjeta en línea, al formulario de PayPhone. Si no abre, al
      // seguimiento, que deja intentarlo otra vez desde este teléfono.
      if (details.payment === "tarjeta_en_linea") {
        rememberOnlinePayment(result.order_id, orderRef);
        const pay = await preparePayphone(result.order_id, orderRef, locale);
        if (pay.ok) {
          window.location.assign(pay.url);
          return null;
        }
        toast.error(t("online_pay_failed"));
      }
      router.push(`/pedido/${result.order_id}?nuevo=1`);
      return null;
    },
    [clientRef, friendly, locale, receipt, rejectionMessage, router, t]
  );

  return submit;
}
