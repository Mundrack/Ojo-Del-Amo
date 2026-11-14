import { parseGuidedBranch, type GuidedBranch } from "@/lib/guided-config-pure";
import { parseUuid } from "@/lib/validation";

/**
 * Las sucursales del panel (D116, `my_order_branches()`): dónde puede
 * registrar pedidos y reservas la sesión (abiertas y con `orders.create`;
 * el dueño, todas las abiertas), con sus mesas, su servicio y su tope, y las
 * del historial de Gerencia → Órdenes (las que deja leer la vista
 * `order_history`, para mostrarlas y filtrar con varias). La regla de verdad
 * la vuelven a aplicar `create_order`, `create_reservation` y la vista.
 */
export interface OrderBranches {
  /** Donde registra: la principal primero. */
  branches: GuidedBranch[];
  /** Las del historial (`orders.history`; el dueño, todas), la principal primero. */
  history: { id: string; name: string }[];
}

export const NO_ORDER_BRANCHES: OrderBranches = { branches: [], history: [] };

/** La respuesta de `my_order_branches`, o null si no trae `ok`. */
export function parseOrderBranches(raw: unknown): OrderBranches | null {
  if (!raw || typeof raw !== "object" || (raw as { ok?: unknown }).ok !== true)
    return null;
  const x = raw as Record<string, unknown>;
  const branches = Array.isArray(x.branches)
    ? x.branches.map(parseGuidedBranch).filter((b): b is GuidedBranch => b !== null)
    : [];
  const history: OrderBranches["history"] = [];
  for (const s of Array.isArray(x.history) ? x.history : []) {
    if (!s || typeof s !== "object") continue;
    const r = s as Record<string, unknown>;
    const id = typeof r.id === "string" ? parseUuid(r.id) : null;
    if (id && typeof r.name === "string" && r.name.trim())
      history.push({ id, name: r.name });
  }
  return { branches, history };
}

/**
 * La sucursal con que arranca «Nueva orden»: la que ya estaba si sigue en
 * la lista; si no, la primera (la principal, si la sesión registra allí).
 * null mientras no hay lista (la base usa la principal).
 */
export function pickOrderBranch(
  list: GuidedBranch[],
  current: string | null
): string | null {
  if (current && list.some((b) => b.id === current)) return current;
  return list[0]?.id ?? null;
}
