import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  addToCart,
  cartTotals,
  clearCart,
  getCart,
  removeFromCart,
  updateQuantity,
  type CartLine,
} from "@/lib/cart-store";

// En Node no hay `window`: el store trabaja en memoria, que es lo que se prueba.
function line(partial: Partial<Omit<CartLine, "id">> = {}) {
  return {
    menu_item_id: "item-1",
    name: "Hamburguesa",
    variant_label: null,
    unit_price: 10,
    combo_extra_price: 2,
    combo: false,
    notes: null,
    ...partial,
  };
}

describe("cart-store (docs/07 · carrito inmutable y saneado)", () => {
  beforeEach(() => clearCart());

  it("suma cantidad cuando se agrega la misma línea y respeta el tope de 99", () => {
    expect(addToCart(line({ quantity: 2 }))).toBe(true);
    expect(addToCart(line({ quantity: 98 }))).toBe(true);
    expect(getCart()).toHaveLength(1);
    expect(getCart()[0].quantity).toBe(99);
    expect(cartTotals(getCart()).total).toBe(99 * 10);
  });

  it("líneas con notas distintas no se fusionan", () => {
    addToCart(line({ notes: "sin cebolla" }));
    addToCart(line({ notes: null }));
    expect(getCart()).toHaveLength(2);
  });

  it("rechaza la línea 51 (mismo tope que create_order)", () => {
    for (let i = 0; i < 50; i++) addToCart(line({ menu_item_id: `item-${i}` }));
    expect(addToCart(line({ menu_item_id: "item-extra" }))).toBe(false);
    expect(getCart()).toHaveLength(50);
  });

  it("el recargo del combo sale de la línea, no de una constante", () => {
    addToCart(line({ combo: true, combo_extra_price: 2.5, quantity: 2 }));
    expect(cartTotals(getCart()).total).toBe((10 + 2.5) * 2);
  });

  it("cada cambio produce un arreglo nuevo (contrato de useSyncExternalStore)", () => {
    addToCart(line());
    const before = getCart();
    updateQuantity(before[0].id, 3);
    const after = getCart();
    expect(after).not.toBe(before);
    expect(before[0].quantity).toBe(1);
    expect(after[0].quantity).toBe(3);
  });

  it("updateQuantity con 0 y removeFromCart eliminan la línea", () => {
    addToCart(line({ menu_item_id: "a" }));
    addToCart(line({ menu_item_id: "b" }));
    const [a, b] = getCart();
    updateQuantity(a.id, 0);
    expect(getCart().map((l) => l.menu_item_id)).toEqual(["b"]);
    removeFromCart(b.id);
    expect(getCart()).toHaveLength(0);
  });
});

/** localStorage mínimo en memoria para simular el navegador al cargar el módulo. */
function fakeStorage(initial: Record<string, string> = {}) {
  const map = new Map<string, string>(Object.entries(initial));
  return {
    getItem: (k: string) => map.get(k) ?? null,
    setItem: (k: string, v: string) => void map.set(k, v),
    removeItem: (k: string) => void map.delete(k),
    clear: () => map.clear(),
  };
}

describe("sanitize: lo guardado en localStorage es entrada no confiable (pruebas-14, docs/26)", () => {
  afterEach(() => {
    vi.unstubAllGlobals();
    vi.resetModules();
  });

  /** Carga el módulo de cero con ese contenido guardado y devuelve el carrito que leyó. */
  async function cartLoadedFrom(raw: string) {
    const storage = fakeStorage({ "ojo-del-amo-cart": raw });
    vi.stubGlobal("window", { localStorage: storage });
    vi.stubGlobal("localStorage", storage);
    vi.resetModules();
    const mod = await import("@/lib/cart-store");
    return mod.getCart();
  }

  it("descarta basura, recorta cantidad y notas y respeta el tope de 50 líneas", async () => {
    // Solo platos reales (uuid): los ids `local-…` del respaldo se descartan.
    const good = (i: number, extra: Record<string, unknown> = {}) => ({
      menu_item_id: `00000000-0000-4000-8000-${String(i).padStart(12, "0")}`,
      name: `Plato ${i}`,
      unit_price: 10,
      quantity: 1,
      ...extra,
    });
    const raw = [
      null,
      "texto suelto",
      { name: "", unit_price: 1, quantity: 1 }, // sin nombre
      { name: "sin precio", quantity: 1 }, // precio NaN
      { name: "precio negativo", unit_price: -1, quantity: 1 },
      { name: "cantidad cero", unit_price: 1, quantity: 0 },
      { name: "del respaldo", unit_price: 1, quantity: 1, menu_item_id: "local-rack" },
      good(1, {
        quantity: "999",
        notes: "x".repeat(400),
        combo: "true",
        combo_extra_price: -5,
      }),
      ...Array.from({ length: 60 }, (_, i) => good(100 + i)),
    ];
    const cart = await cartLoadedFrom(JSON.stringify(raw));
    expect(cart).toHaveLength(50);
    expect(cart[0].name).toBe("Plato 1");
    expect(cart[0].quantity).toBe(99);
    expect(cart[0].notes).toHaveLength(300);
    expect(cart[0].combo).toBe(false);
    expect(cart[0].combo_extra_price).toBe(0);
    expect(cart.every((l) => typeof l.id === "string" && l.id.length > 0)).toBe(true);
    expect(cart.map((l) => l.name)).not.toContain("precio negativo");
    expect(cart.map((l) => l.name)).not.toContain("del respaldo");
  });

  it("un JSON roto o algo que no es una lista deja el carrito vacío", async () => {
    expect(await cartLoadedFrom("{no es json")).toEqual([]);
    expect(await cartLoadedFrom('{"name":"objeto suelto"}')).toEqual([]);
  });
});
