"use client";

import { useCallback, useMemo, useState } from "react";
import type { OrderType, PaymentOptions } from "@/lib/types";
import { ecuadorInputValue } from "@/lib/utils";
import {
  initialDetails,
  paymentFor,
  type FlowPayment,
  type OrderDetails,
} from "@/lib/order-flow-pure";

/**
 * Estado del pedido que se arma en la pantalla (H13a): tipo, datos del tipo,
 * forma de pago, notas y alergias.
 */
export interface OrderDetailsOptions {
  /** Forma de pago inicial (el panel nace en efectivo). */
  payment?: FlowPayment;
  /**
   * Formas de pago que la web ofrece al público (1.7). Sin ellas (el panel)
   * vale cualquier forma: el personal registra también pedidos por teléfono.
   */
  paymentOptions?: PaymentOptions;
  /**
   * Con qué fecha arranca la reserva: «ahora» en el panel (el personal
   * registra también reservas para dentro de un rato); vacía en la web, para
   * que la persona la elija dentro de su ventana antes de pagar (1.7).
   */
  reservationStart?: "now" | "empty";
}

/** La fecha inicial de la reserva: la hora de Ecuador o vacía. */
function startOf(reservationStart: "now" | "empty"): string {
  return reservationStart === "now" ? ecuadorInputValue() : "";
}

/** Estado del formulario del pedido (tipo, mesa, reserva, pago…) que arranca con el tipo pedido. */
export function useOrderDetails(
  initialType: OrderType,
  options: OrderDetailsOptions = {}
) {
  const { payment, paymentOptions, reservationStart = "now" } = options;
  const [chosen, setDetails] = useState<OrderDetails>(() =>
    initialDetails(initialType, startOf(reservationStart), payment)
  );
  const reset = useCallback(
    () => setDetails(initialDetails(initialType, startOf(reservationStart), payment)),
    [initialType, payment, reservationStart]
  );
  const set = useCallback(
    <K extends keyof OrderDetails>(key: K, value: OrderDetails[K]) =>
      setDetails((d) => ({ ...d, [key]: value })),
    []
  );
  const setOrderType = useCallback(
    (orderType: OrderType) => setDetails((d) => ({ ...d, orderType })),
    []
  );
  /** Varios campos a la vez (el pedido guiado recupera así su borrador, 6.3). */
  const patch = useCallback(
    (partial: Partial<OrderDetails>) => setDetails((d) => ({ ...d, ...partial })),
    []
  );
  // La forma de pago que vale se deriva al pintar (no con un efecto): si el
  // tipo cambia o llegan las opciones de la base y la elegida ya no se
  // ofrece, queda transferencia o, sin cuenta guardada (D82), la primera que
  // se ofrezca (`paymentFor`).
  const details = useMemo(
    () =>
      paymentOptions
        ? {
            ...chosen,
            payment: paymentFor(chosen.orderType, chosen.payment, paymentOptions),
          }
        : chosen,
    [chosen, paymentOptions]
  );
  return { details, set, setOrderType, reset, patch };
}

export type SetDetail = ReturnType<typeof useOrderDetails>["set"];
