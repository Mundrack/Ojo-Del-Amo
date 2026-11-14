import type { Category, MenuItem } from "@/lib/types";
import rows from "@/lib/menu-fallback.json";

/**
 * Carta de respaldo (H31b): la que se muestra si la base no responde, con
 * `degraded: true` para que la web avise (`lib/menu-loader.ts`). Los datos
 * viven en `menu-fallback.json` (los mismos platos del seed SQL); aquí solo se
 * completan los campos que se deducen. Sus ids empiezan con `local-` y no
 * existen en la base, así que nunca llegan a un pedido (`order-flow-pure.ts`).
 */
interface FallbackRow {
  name: string;
  category: Category;
  price: number | null;
  description: string | null;
  variants: MenuItem["variants"];
  combo_extra_price: number | null;
  weight_grams: number | null;
  availability_note: string | null;
  sort_order: number;
}

/** Categorías con alcohol: sus platos piden mayoría de edad. */
const ALCOHOL_CATEGORIES: Category[] = ["cocteles", "cervezas", "micheladas"];
const COMBO_DESCRIPTION = "con papas y gaseosa";

function toMenuItem(row: FallbackRow, createdAt: string): MenuItem {
  return {
    ...row,
    id: `local-${row.name.replace(/\s+/g, "-").toLowerCase()}`,
    combo_description: row.combo_extra_price ? COMBO_DESCRIPTION : null,
    image_url: null,
    target_batch: 0,
    is_active: true,
    is_alcohol: ALCOHOL_CATEGORIES.includes(row.category),
    allergens: [],
    created_at: createdAt,
  };
}

const createdAt = new Date().toISOString();

export const FALLBACK_MENU: MenuItem[] = (rows as FallbackRow[]).map((row) =>
  toMenuItem(row, createdAt)
);
