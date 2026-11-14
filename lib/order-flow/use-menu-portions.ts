"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { forBranch, type ByBranch, type MenuPortions } from "@/lib/menu-portions-pure";
import { fetchMenuPortions } from "@/lib/services/guided";

/**
 * Platos agotados al elegir (28-oct): las porciones de la carta para
 * «Nueva orden» del panel. Se leen al abrir y con `refresh` (después de
 * guardar, de un out_of_stock y al abrir un plato). Una respuesta vieja se
 * descarta (solo vale la última pedida) y, si la base falla, queda null: el
 * panel se comporta como antes y `create_order` decide al guardar. Desde
 * D117, las de la sucursal del pedido (`branchId`; sin ella, la principal).
 */
export function useMenuPortions(open: boolean, branchId?: string | null) {
  const [all, setPortions] = useState<ByBranch<MenuPortions> | null>(null);
  const portions = useMemo(() => forBranch(all, branchId), [all, branchId]);
  const latest = useRef(0);

  const refresh = useCallback(async () => {
    latest.current += 1;
    const mine = latest.current;
    const next = await fetchMenuPortions().catch(() => null);
    if (mine === latest.current) setPortions(next);
  }, []);

  useEffect(() => {
    if (open) void refresh();
  }, [open, refresh]);

  return { portions, all, refresh };
}
