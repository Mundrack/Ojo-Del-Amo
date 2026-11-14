"use client";

import { useSyncExternalStore } from "react";
import { parseUuid } from "@/lib/validation";
import { BRAND } from "@/lib/brand";
import { ALLERGEN_LABELS } from "@/lib/allergens";
import { MAX_ACCOUNTS } from "@/lib/guided-reservation-pure";
import type { Allergen } from "@/lib/types";
import {
  modifiersKey,
  modifiersPrice,
  sanitizeModifiers,
  type CartModifier,
} from "@/lib/customization-pure";

/**
 * 6.1 («Agrégale», docs/42): un producto de Extras o Porciones que va con el
 * plato, por cada unidad del plato. El precio es orientativo; la base manda.
 */
export interface CartAddon {
  menu_item_id: string;
  name: string;
  unit_price: number;
  /** Cuántas por cada unidad del plato. */
  quantity: number;
}

export interface CartLine {
  id: string; // uid local
  menu_item_id: string | null;
  name: string;
  variant_label: string | null;
  /**
   * B7.4: la clave de la opción. La etiqueta puede estar traducida («Large»)
   * y la base resuelve la opción por clave o por la etiqueta en español: un
   * carrito guardado antes, sin clave, sigue pidiendo por la etiqueta.
   */
  variant_key?: string | null;
  /** Precio base de la variante elegida (sin combo ni cambios). El servidor lo recalcula. */
  unit_price: number;
  /** Recargo del combo tomado de la base (`menu_items.combo_extra_price`); 0 si no aplica. */
  combo_extra_price: number;
  quantity: number;
  combo: boolean;
  notes?: string | null;
  /** H28: los cambios de ingredientes elegidos (precio orientativo; la base manda). */
  modifiers?: CartModifier[];
  /** 6.1: lo que se le agregó de Extras o Porciones. */
  addons?: CartAddon[];
  /** 6.5: las alergias de quien va a comer este plato (dato de salud, con permiso). */
  allergens?: Allergen[];
  /** 6.1 B: la cuenta de la reserva a la que va (0 = la primera); fuera de una reserva, 0. */
  account?: number;
}

const KEY = `${BRAND.storagePrefix}-cart`;
/** Mismos topes que `create_order`: 50 líneas y 1–99 por línea. */
const MAX_LINES = 50;
const MAX_QTY = 99;
const MAX_NAME = 120;
const MAX_NOTES = 300;
/** Topes de «Agrégale» por plato: productos distintos y unidades de cada uno. */
const MAX_ADDONS = 10;
const MAX_ADDON_QTY = 10;

/** Las porciones guardadas: solo las que tienen la forma esperada y dentro de los topes. */
function sanitizeAddons(raw: unknown): CartAddon[] {
  if (!Array.isArray(raw)) return [];
  const out: CartAddon[] = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== "object") continue;
    const x = entry as Record<string, unknown>;
    if (typeof x.menu_item_id !== "string" || !parseUuid(x.menu_item_id)) continue;
    if (typeof x.name !== "string" || !x.name.trim()) continue;
    const price = Number(x.unit_price);
    const qty = Number(x.quantity);
    if (!Number.isFinite(price) || price < 0 || !Number.isFinite(qty) || qty < 1)
      continue;
    out.push({
      menu_item_id: x.menu_item_id,
      name: x.name.slice(0, MAX_NAME),
      unit_price: price,
      quantity: Math.min(MAX_ADDON_QTY, Math.floor(qty)),
    });
    if (out.length >= MAX_ADDONS) break;
  }
  return out;
}

/** Las alergias guardadas: solo claves de las 12, sin repetir. */
function sanitizeAllergens(raw: unknown): Allergen[] {
  if (!Array.isArray(raw)) return [];
  const valid = raw.filter(
    (a): a is Allergen => typeof a === "string" && Object.hasOwn(ALLERGEN_LABELS, a)
  );
  return [...new Set(valid)];
}

/** La cuenta guardada: un entero de 0 a `MAX_ACCOUNTS - 1`; si no, la primera. */
function sanitizeAccount(raw: unknown): number {
  const n = Number(raw);
  return Number.isInteger(n) && n >= 0 && n < MAX_ACCOUNTS ? n : 0;
}

/** Precio de las porciones agregadas a una unidad del plato. */
export function addonsPrice(addons: CartAddon[] = []): number {
  return addons.reduce((s, a) => s + a.unit_price * a.quantity, 0);
}

/** Precio orientativo de una unidad de la línea: variante, combo, ingredientes y porciones. */
export function lineUnitPrice(l: CartLine): number {
  return (
    l.unit_price +
    (l.combo ? l.combo_extra_price : 0) +
    modifiersPrice(l.modifiers ?? []) +
    addonsPrice(l.addons)
  );
}

function addonsKey(addons: CartAddon[] = []): string {
  return addons
    .map((a) => `${a.menu_item_id}:${a.quantity}`)
    .sort()
    .join(",");
}

function allergensKey(allergens: Allergen[] = []): string {
  return [...allergens].sort().join(",");
}

const listeners = new Set<() => void>();
let cart: CartLine[] = load();

function uid() {
  return Math.random().toString(36).slice(2, 10);
}

/**
 * Lo guardado en localStorage es entrada NO confiable (cualquier extensión o
 * script puede escribirlo): solo pasan líneas con la forma esperada y dentro
 * de los topes. Lo que no cuadra se descarta en silencio.
 */
function sanitize(raw: unknown): CartLine[] {
  if (!Array.isArray(raw)) return [];
  const out: CartLine[] = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== "object") continue;
    const x = entry as Record<string, unknown>;
    if (typeof x.name !== "string" || !x.name.trim()) continue;
    const quantity = Number(x.quantity);
    const unitPrice = Number(x.unit_price);
    if (!Number.isFinite(quantity) || quantity < 1) continue;
    if (!Number.isFinite(unitPrice) || unitPrice < 0) continue;
    // Solo platos reales: los ids `local-…` del catálogo de respaldo no se
    // pueden pedir (create_order los rechaza) y no sobreviven a una recarga.
    if (typeof x.menu_item_id !== "string" || !parseUuid(x.menu_item_id)) continue;
    const comboExtra = Number(x.combo_extra_price);
    out.push({
      id: typeof x.id === "string" && x.id ? x.id : uid(),
      menu_item_id: typeof x.menu_item_id === "string" ? x.menu_item_id : null,
      name: x.name.slice(0, MAX_NAME),
      variant_label: typeof x.variant_label === "string" ? x.variant_label : null,
      variant_key:
        typeof x.variant_key === "string" ? x.variant_key.slice(0, MAX_NAME) : null,
      unit_price: unitPrice,
      combo_extra_price: Number.isFinite(comboExtra) ? Math.max(0, comboExtra) : 0,
      quantity: Math.min(MAX_QTY, Math.floor(quantity)),
      combo: x.combo === true,
      notes: typeof x.notes === "string" ? x.notes.slice(0, MAX_NOTES) : null,
      modifiers: sanitizeModifiers(x.modifiers),
      addons: sanitizeAddons(x.addons),
      allergens: sanitizeAllergens(x.allergens),
      account: sanitizeAccount(x.account),
    });
    if (out.length >= MAX_LINES) break;
  }
  return out;
}

function load(): CartLine[] {
  if (typeof window === "undefined") return [];
  try {
    return sanitize(JSON.parse(localStorage.getItem(KEY) || "[]"));
  } catch {
    return [];
  }
}

/**
 * Reemplaza el carrito por un arreglo NUEVO y avisa a los suscriptores.
 * `useSyncExternalStore` compara por identidad: mutar en sitio no re-renderiza.
 */
function commit(next: CartLine[]) {
  cart = next;
  if (typeof window !== "undefined") {
    try {
      localStorage.setItem(KEY, JSON.stringify(cart));
    } catch {
      /* sin espacio o modo privado: el carrito sigue en memoria */
    }
  }
  listeners.forEach((l) => l());
}

function subscribe(cb: () => void) {
  listeners.add(cb);
  return () => listeners.delete(cb);
}

const emptySnapshot: CartLine[] = [];
function getServerSnapshot(): CartLine[] {
  return emptySnapshot;
}

/** Carrito actual para React; se actualiza solo cuando cambia. */
export function useCart() {
  return useSyncExternalStore(subscribe, () => cart, getServerSnapshot);
}

/**
 * Lectura puntual fuera de React (pruebas, utilidades). Devuelve el arreglo
 * actual, inmutable. La app lee el carrito con `useCart`; esta es la única
 * forma de mirar el estado privado del módulo sin montar React.
 *
 * @internal D107.4: la usan las pruebas; `knip --production` no la cuenta.
 */
export function getCart(): CartLine[] {
  return cart;
}

function isSameLine(a: CartLine, b: Omit<CartLine, "id" | "quantity">) {
  return (
    a.menu_item_id === b.menu_item_id &&
    a.variant_label === b.variant_label &&
    (a.variant_key ?? null) === (b.variant_key ?? null) &&
    a.combo === b.combo &&
    (a.notes ?? "") === (b.notes ?? "") &&
    modifiersKey(a.modifiers ?? []) === modifiersKey(b.modifiers ?? []) &&
    addonsKey(a.addons) === addonsKey(b.addons) &&
    allergensKey(a.allergens) === allergensKey(b.allergens) &&
    (a.account ?? 0) === (b.account ?? 0)
  );
}

/** Agrega una línea (o suma cantidad a una igual). Devuelve false si el carrito está lleno. */
export function addToCart(
  line: Omit<CartLine, "id" | "quantity"> & { quantity?: number }
): boolean {
  const qty = Math.max(1, Math.min(MAX_QTY, Math.floor(line.quantity ?? 1)));
  const idx = cart.findIndex((l) => isSameLine(l, line));
  if (idx >= 0) {
    commit(
      cart.map((l, i) =>
        i === idx ? { ...l, quantity: Math.min(MAX_QTY, l.quantity + qty) } : l
      )
    );
    return true;
  }
  if (cart.length >= MAX_LINES) return false;
  const { quantity: _ignored, ...rest } = line;
  void _ignored;
  commit([...cart, { ...rest, id: uid(), quantity: qty }]);
  return true;
}

/** Cambia la cantidad de una línea: con 0 o menos la quita y nunca pasa del máximo. */
export function updateQuantity(id: string, quantity: number) {
  if (!cart.some((l) => l.id === id)) return;
  if (quantity <= 0) {
    commit(cart.filter((l) => l.id !== id));
    return;
  }
  const q = Math.min(MAX_QTY, Math.floor(quantity));
  commit(cart.map((l) => (l.id === id ? { ...l, quantity: q } : l)));
}

/** Quita una línea del carrito. */
export function removeFromCart(id: string) {
  commit(cart.filter((l) => l.id !== id));
}

/**
 * 6.1 B: con menos cuentas, lo de las cuentas que ya no están pasa a la
 * primera (nada se pierde del pedido).
 */
export function keepAccounts(count: number) {
  if (!cart.some((l) => (l.account ?? 0) >= count)) return;
  commit(cart.map((l) => ((l.account ?? 0) >= count ? { ...l, account: 0 } : l)));
}

/** Vacía el carrito. */
export function clearCart() {
  commit([]);
}

/** Total orientativo para la interfaz: el total real lo fija `create_order`. */
export function cartTotals(items: CartLine[]) {
  const subtotal = items.reduce((s, l) => s + lineUnitPrice(l) * l.quantity, 0);
  return { subtotal, total: subtotal };
}
