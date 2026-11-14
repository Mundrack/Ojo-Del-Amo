"use client";

import { useEffect, useState } from "react";
import type { ChargeRule } from "@/lib/billing-rule-pure";
import { fetchChargeRule } from "@/lib/services/payments";

/**
 * El tope de un pedido guardado para el cuadro «Cobrar» de la tarjeta
 * (`get_charge_rule`, revisión de P2): el de la sucursal del pedido y si su
 * factura (con el recargo de servicio) ya no va a consumidor final, la misma
 * regla que aplica `confirm_payment`. Se lee cuando `orderId` no es null; null
 * mientras tanto o si la base no respondió (el cuadro no bloquea nada y la base
 * decide igual). Va aparte de `useBillingRule` para que el checkout de la web
 * no descargue los servicios del cobro.
 *
 * F-262 y F-266 (D75): cada vez que cambia `version` se vuelve a leer (el
 * cuadro la sube al usar el total nuevo o cuando la base no cobró), sin
 * borrar la lectura anterior mientras llega la nueva.
 */
export function useChargeRule(orderId: string | null, version = 0): ChargeRule | null {
  const [rule, setRule] = useState<ChargeRule | null>(null);
  useEffect(() => {
    if (!orderId) return;
    let alive = true;
    fetchChargeRule(orderId).then((loaded) => {
      if (alive && loaded) setRule(loaded);
    });
    return () => {
      alive = false;
    };
  }, [orderId, version]);
  return rule;
}
