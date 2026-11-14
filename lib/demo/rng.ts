/**
 * Generador pseudoaleatorio determinista de los datos de demostración (nació
 * con la semilla R37, docs/21): la misma semilla produce exactamente los
 * mismos datos, y las pruebas unitarias pueden fijar resultados. Hoy lo usan
 * los pines de `locations.ts` (los comprueba `verify:schema`). Es mulberry32,
 * un generador de 32 bits pequeño y suficiente para repartir puntos; no
 * sirve (ni hace falta) para nada criptográfico.
 */

/**
 * Prefijo fijo de `client_ref` de los pedidos de la semilla R37 (su
 * generador, `lib/demo/plan.ts`, se borró con D107; queda en git). Desde
 * F-18 la base no lo reconoce (ya no exime a nadie) y B5 usa otro
 * (`…-9000-`): las pruebas lo guardan para comprobar que nada lo vuelve a
 * reconocer.
 */
export const DEMO_CLIENT_REF_PREFIX = "de300000-d3a0-4000-8000-";

// Constantes del algoritmo mulberry32 (no se cambian).
const MULBERRY_INCREMENT = 0x6d2b79f5;
const MULBERRY_SHIFT_A = 15;
const MULBERRY_SHIFT_B = 7;
const MULBERRY_SHIFT_C = 14;
const MULBERRY_MIX = 61;
const TWO_POW_32 = 4294967296;

// Constantes de FNV-1a (32 bits), para derivar una semilla numérica de un texto.
const FNV_OFFSET = 0x811c9dc5;
const FNV_PRIME = 0x01000193;

export class Rng {
  private state: number;

  constructor(seed: number) {
    this.state = seed >>> 0;
  }

  /** Número en [0, 1). */
  next(): number {
    this.state = (this.state + MULBERRY_INCREMENT) >>> 0;
    let t = this.state;
    t = Math.imul(t ^ (t >>> MULBERRY_SHIFT_A), t | 1);
    t ^= t + Math.imul(t ^ (t >>> MULBERRY_SHIFT_B), t | MULBERRY_MIX);
    return ((t ^ (t >>> MULBERRY_SHIFT_C)) >>> 0) / TWO_POW_32;
  }

  pick<T>(items: readonly T[]): T {
    return items[Math.floor(this.next() * items.length)];
  }

  /** Elige un elemento según pesos relativos (los pesos no necesitan sumar 1). */
  weighted<T>(items: readonly (readonly [T, number])[]): T {
    let total = 0;
    for (const [, w] of items) total += w;
    let r = this.next() * total;
    for (const [item, w] of items) {
      r -= w;
      if (r < 0) return item;
    }
    return items[items.length - 1][0];
  }
}

/** Semilla numérica estable a partir de un texto («demo-2026», por ejemplo). */
export function hashSeed(text: string): number {
  let h = FNV_OFFSET;
  for (let i = 0; i < text.length; i++) {
    h ^= text.charCodeAt(i);
    h = Math.imul(h, FNV_PRIME) >>> 0;
  }
  return h >>> 0;
}
