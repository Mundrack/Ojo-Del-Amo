import type { Category } from "@/lib/types";

/**
 * Categorías que la portada muestra como tarjetas, con su icono. Son todas
 * las de la carta (una prueba unitaria lo verifica), así la cifra de la
 * portada siempre coincide con lo que se ve (docs/00, regla E2).
 */
export const HOME_CATEGORIES: { key: Category; icon: string }[] = [
  { key: "especialidades", icon: "🥩" },
  { key: "tradicion", icon: "🇪🇨" },
  { key: "parrilla", icon: "🔥" },
  { key: "entradas", icon: "🍟" },
  { key: "hamburguesas_cordero", icon: "🐑" },
  { key: "hamburguesas_res", icon: "🍔" },
  { key: "hamburguesas_pollo", icon: "🍗" },
  { key: "menu_infantil", icon: "🧒" },
  { key: "extras", icon: "➕" },
  { key: "porciones", icon: "🥔" },
  { key: "bebidas", icon: "🥤" },
  { key: "cocteles", icon: "🍹" },
  { key: "cervezas", icon: "🍺" },
  { key: "micheladas", icon: "🌶️" },
];

/**
 * El carrusel de categorías de la portada (hallazgo 99 de la revisión del
 * 3-nov). La pista lleva la lista dos veces y una vuelta mueve justo una
 * copia (la mitad de la pista), así el regreso al inicio cae en la misma
 * imagen. Antes se movía 1.500 px fijos y una copia mide 3.360 (14 tarjetas
 * de 224 px y 16 de margen): cada 45 s se veía el salto.
 */
export const CAROUSEL_COPIES = 2;
/** Cuánto se mueve una vuelta: una copia, en % del ancho de la pista. */
export const CAROUSEL_SHIFT = `-${100 / CAROUSEL_COPIES}%`;
/** Segundos por tarjeta: unos 34 px por segundo, la velocidad de antes. */
export const CAROUSEL_SECONDS_PER_CARD = 7;

/** La pista del carrusel: la lista, `CAROUSEL_COPIES` veces. */
export function carouselTrack<T>(items: readonly T[]): T[] {
  return Array.from({ length: CAROUSEL_COPIES }, () => items).flat();
}

/** Lo que dura una vuelta con `count` tarjetas por copia. */
export function carouselLapSeconds(count: number): number {
  return count * CAROUSEL_SECONDS_PER_CARD;
}
