"use client";

import { useEffect, useState } from "react";
import { DEFAULT_PAYMENT_OPTIONS } from "@/lib/payment-options-pure";
import { fetchPaymentOptions } from "@/lib/services/orders";
import type { PaymentOptions } from "@/lib/types";

/**
 * Formas de pago que el dueño encendió para la web (1.7), leídas una vez al
 * montar. Mientras la base responde, o si falla, valen las de fábrica
 * (tarjeta en el local sí; efectivo al retirar y contra entrega no): la que
 * decide es `create_order`, así que un valor viejo solo cuesta un rechazo
 * con su mensaje, nunca un cobro equivocado.
 */
export function usePaymentOptions(): PaymentOptions {
  const [options, setOptions] = useState<PaymentOptions>(DEFAULT_PAYMENT_OPTIONS);
  useEffect(() => {
    let active = true;
    fetchPaymentOptions().then((loaded) => {
      if (active && loaded) setOptions(loaded);
    });
    return () => {
      active = false;
    };
  }, []);
  return options;
}
