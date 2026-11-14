"use client";

import { useEffect, useState } from "react";
import { NO_ORDER_BRANCHES, type OrderBranches } from "@/lib/order-branches-pure";
import { fetchOrderBranches } from "@/lib/services/order-branches";

/**
 * Las sucursales del panel (D116): se piden una vez al montar. Mientras la
 * base responde, o si falla, la lista está vacía: «Nueva orden» manda la
 * sucursal en null (la principal) y la base decide, como antes.
 */
export function useOrderBranches(): OrderBranches {
  const [branches, setBranches] = useState<OrderBranches>(NO_ORDER_BRANCHES);
  useEffect(() => {
    let active = true;
    void fetchOrderBranches().then((loaded) => {
      if (active && loaded) setBranches(loaded);
    });
    return () => {
      active = false;
    };
  }, []);
  return branches;
}
