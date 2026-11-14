"use client";

import { useCallback, useMemo } from "react";
import { branchIn } from "@/lib/guided-config-pure";
import { pickOrderBranch } from "@/lib/order-branches-pure";
import type { OrderDetails } from "@/lib/order-flow-pure";
import { useOrderBranches } from "@/lib/order-flow/use-order-branches";

/**
 * La sucursal de «Nueva orden» (D116): la lista de `my_order_branches` y la
 * que vale, derivada al pintar (la elegida si sigue en la lista; si no, la
 * primera, que es la principal cuando la sesión registra allí). Devuelve los
 * datos de la orden ya con esa sucursal: el pedido, la reserva y la
 * cotización del servicio la mandan a la base, que vuelve a validarla.
 */
export function usePanelBranch(
  chosen: OrderDetails,
  patch: (partial: Partial<OrderDetails>) => void
) {
  const { branches } = useOrderBranches();
  const branchId = pickOrderBranch(branches, chosen.branchId);
  const details = useMemo(() => ({ ...chosen, branchId }), [chosen, branchId]);
  /** Cambia de sucursal: la mesa es de una sucursal, así que se vuelve a elegir. */
  const chooseBranch = useCallback(
    (id: string) => {
      if (id !== branchId) patch({ branchId: id, tableNumber: null });
    },
    [branchId, patch]
  );
  return {
    branches,
    branchId,
    branch: branchIn(branches, branchId),
    details,
    chooseBranch,
  };
}
