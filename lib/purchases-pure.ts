import type { Purchase } from "@/lib/expense-types";
import { parseUuid } from "@/lib/validation";

/**
 * F-328 (a): lo que suman las compras de la lista de Gastos → Stock («Últimos
 * N registros») sin las anuladas, como «Este mes» y «Total registros», que
 * salen de la base sin ellas (`loadPurchasesSummary`: el conteo con
 * `voided_at` vacío y `daily_points`). La lista sigue mostrando las
 * anuladas, tachadas (R6b-2: nada se borra).
 */
export function activePurchasesTotal(
  rows: Pick<Purchase, "total" | "voided_at">[]
): number {
  return rows.reduce((sum, r) => (r.voided_at ? sum : sum + Number(r.total ?? 0)), 0);
}

/**
 * D117: una sucursal donde puede entrar una compra del local
 * (`my_purchase_branches`). La base decide quién compra dónde
 * (`register_purchase` vuelve a validar el permiso y que no esté cerrada).
 */
export interface PurchaseBranch {
  id: string;
  name: string;
  isDefault: boolean;
}

/** Lo que responde `my_purchase_branches()`; null si no sirve (la compra va a la principal, como antes). */
export function parsePurchaseBranches(raw: unknown): PurchaseBranch[] | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as { ok?: unknown; branches?: unknown };
  if (r.ok !== true || !Array.isArray(r.branches)) return null;
  const list: PurchaseBranch[] = [];
  for (const b of r.branches as Record<string, unknown>[]) {
    const id = typeof b?.id === "string" ? parseUuid(b.id) : null;
    if (!id || typeof b.name !== "string") continue;
    list.push({ id, name: b.name, isDefault: b.is_default === true });
  }
  return list;
}

/**
 * La sucursal que «Nueva compra» propone: la principal si la sesión compra
 * allí; si no, la primera donde puede (quien lleva una sola sucursal compra
 * en esa). null sin ninguna: no se manda y la base pone la principal.
 */
export function defaultPurchaseBranch(list: PurchaseBranch[]): string | null {
  return (list.find((b) => b.isDefault) ?? list[0])?.id ?? null;
}
