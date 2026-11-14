"use client";

import { useEffect, useState } from "react";
import type { BillingRule } from "@/lib/billing-rule-pure";
import { fetchBillingRule } from "@/lib/services/orders";

/**
 * El tope de consumidor final y si Facturación está encendida (3.3), leídos
 * cuando `active` pasa a true (al abrir el checkout o el cuadro de cobro).
 * null mientras tanto o si la base no respondió: la pantalla no bloquea nada
 * y la base decide igual (`billing_required`, con su mensaje).
 */
export function useBillingRule(active: boolean): BillingRule | null {
  const [rule, setRule] = useState<BillingRule | null>(null);
  useEffect(() => {
    if (!active) return;
    let alive = true;
    fetchBillingRule().then((loaded) => {
      if (alive && loaded) setRule(loaded);
    });
    return () => {
      alive = false;
    };
  }, [active]);
  return rule;
}
