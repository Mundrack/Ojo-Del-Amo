import type { Allergen } from "@/lib/types";

/** Etiquetas visibles de cada alérgeno (claves = enum `allergen` de la base). */
export const ALLERGEN_LABELS: Record<Allergen, string> = {
  gluten: "Gluten",
  lacteos: "Lácteos",
  huevo: "Huevo",
  frutos_secos: "Frutos secos",
  mani: "Maní",
  soya: "Soya",
  pescado: "Pescado",
  mariscos: "Mariscos",
  sesamo: "Sésamo",
  apio: "Apio",
  mostaza: "Mostaza",
  sulfitos: "Sulfitos",
  // D129 (5-nov): los pidió la dueña; la mostaza se queda (la honey mustard la lleva).
  pina: "Piña",
  ajo: "Ajo",
};

/** Clave de sessionStorage: el cliente ya confirmó ser mayor de edad en esta visita. */
export const ADULT_CONFIRMED_KEY = "ojo-mayor-de-edad";

export const LEGAL_DRINKING_AGE = 18;
