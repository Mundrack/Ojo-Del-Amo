"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { forBranch, type ByBranch } from "@/lib/menu-portions-pure";
import { fetchMenuSoldOut } from "@/lib/services/guided";

/**
 * F-244 (web, 29-oct): qué platos de la carta pública están agotados, para
 * marcarlos «Agotado» (la carta llega en caché, así que esto se lee en el
 * navegador, `menu_sold_out`). Se lee cada vez que `active` pasa a true (al
 * llegar a la carta o abrir un plato desde un enlace) y con `refresh`
 * (después de un out_of_stock). Una respuesta vieja se descarta (solo vale la
 * última pedida) y, si la base falla, queda null: la carta sigue como antes y
 * `create_order` decide al confirmar. Es el espejo de `useMenuPortions` del
 * panel, sin cantidades. Desde D117, lo de la sucursal elegida (`branchId`;
 * sin ella, como a domicilio, la principal).
 */
export function useMenuSoldOut(active: boolean, branchId?: string | null) {
  const [all, setSoldOut] = useState<ByBranch<Set<string>> | null>(null);
  const soldOut = useMemo(() => forBranch(all, branchId), [all, branchId]);
  const latest = useRef(0);

  const refresh = useCallback(async () => {
    latest.current += 1;
    const mine = latest.current;
    const next = await fetchMenuSoldOut().catch(() => null);
    if (mine === latest.current) setSoldOut(next);
  }, []);

  useEffect(() => {
    if (active) void refresh();
  }, [active, refresh]);

  return { soldOut, refresh };
}
