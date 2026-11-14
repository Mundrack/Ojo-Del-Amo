import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { CATEGORY_ORDER, groupByCategory } from "@/lib/menu-catalog";
import { FALLBACK_MENU } from "@/lib/menu-fallback";
import { HOME_SPECIALTIES } from "@/lib/specialties-pure";

/**
 * Carta de respaldo (H31b): la que se muestra si la base no responde. Tiene
 * que ser la misma del seed SQL (nombre, categoría, precio y orden) y nunca
 * puede mandar un id que exista en la base.
 */
const SEED = readFileSync("supabase/seed.sql", "utf8");
// ('Nombre','categoria',precio|null,… ,orden)  — una fila por plato en el insert de menu_items.
const SEED_ROW = /^\('((?:[^']|'')*)','([a-z_]+)',(null|[\d.]+),.*,(\d+)\),?$/gm;

const seedDishes = Array.from(SEED.matchAll(SEED_ROW), (m) => ({
  name: m[1].replaceAll("''", "'"),
  category: m[2],
  price: m[3] === "null" ? null : Number(m[3]),
  sort_order: Number(m[4]),
}));

describe("carta de respaldo", () => {
  it("tiene los mismos platos que el seed, con categoría, precio y orden", () => {
    expect(seedDishes.length).toBeGreaterThan(0);
    const fallback = FALLBACK_MENU.map(({ name, category, price, sort_order }) => ({
      name,
      category,
      price,
      sort_order,
    }));
    expect(fallback).toEqual(seedDishes);
  });

  it("usa ids locales únicos que no existen en la base", () => {
    const ids = FALLBACK_MENU.map((m) => m.id);
    expect(new Set(ids).size).toBe(ids.length);
    expect(ids.every((id) => id.startsWith("local-"))).toBe(true);
  });

  it("solo usa categorías conocidas y marca el alcohol por categoría", () => {
    for (const item of FALLBACK_MENU) {
      expect(CATEGORY_ORDER).toContain(item.category);
      const alcohol = ["cocteles", "cervezas", "micheladas"].includes(item.category);
      expect(item.is_alcohol).toBe(alcohol);
      expect(item.combo_description !== null).toBe(Boolean(item.combo_extra_price));
    }
  });

  it("agrupa en el orden de la carta y sin categorías vacías", () => {
    const groups = groupByCategory(FALLBACK_MENU);
    const keys = Array.from(groups.keys());
    expect(keys).toEqual(CATEGORY_ORDER.filter((c) => keys.includes(c)));
    for (const list of groups.values()) {
      expect(list.length).toBeGreaterThan(0);
      const orders = list.map((m) => m.sort_order);
      expect(orders).toEqual([...orders].sort((a, b) => a - b));
    }
  });
  it("las especialidades de la portada existen con el nombre exacto (si no, la tarjeta queda sin precio)", () => {
    const names = new Set(seedDishes.map((d) => d.name));
    expect(HOME_SPECIALTIES.map((s) => s.name).filter((n) => !names.has(n))).toEqual([]);
  });
});
