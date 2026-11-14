import type { OrderItem } from "@/lib/types";

/** Un plato del pedido con lo de «Agrégale» que cuelga de él (6.1). */
export interface LineGroup {
  line: OrderItem;
  addons: OrderItem[];
}

/**
 * Las líneas de un pedido como las lee la cocina (6.1, docs/42): cada plato
 * con lo de «Agrégale» debajo, en el orden en que llegaron. Una línea hija
 * cuyo plato no vino en la lista sale sola, para que nada se esconda.
 */
export function groupOrderLines(items: OrderItem[]): LineGroup[] {
  const ids = new Set(items.map((i) => i.id).filter(Boolean));
  return items
    .filter((i) => !i.parent_item_id || !ids.has(i.parent_item_id))
    .map((line) => ({
      line,
      addons: line.id ? items.filter((c) => c.parent_item_id === line.id) : [],
    }));
}
