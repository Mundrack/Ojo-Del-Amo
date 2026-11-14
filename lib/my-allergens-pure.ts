import { ALLERGEN_LABELS } from "@/lib/allergens";
import type { Allergen } from "@/lib/types";

/**
 * 6.5 (B6.3): las alergias guardadas en la cuenta, como las devuelve
 * `get_my_allergens`. La respuesta se lee con cuidado (regla S11): solo pasan
 * alérgenos de la lista; con el interruptor apagado (`feature_off`), sin
 * sesión o ante cualquier otra cosa, no hay nada que mostrar ni precargar.
 */
export interface MyAllergens {
  /** El dueño encendió la opción (si no, «Mi cuenta» no muestra la sección). */
  enabled: boolean;
  allergens: Allergen[];
  consentedAt: string | null;
  /** Apagado, pero guardó alergias antes: Mi cuenta le deja borrarlas. */
  savedWhileOff: boolean;
}

export const NO_ALLERGENS: MyAllergens = {
  enabled: false,
  allergens: [],
  consentedAt: null,
  savedWhileOff: false,
};

const KNOWN = new Set(Object.keys(ALLERGEN_LABELS));

/** La respuesta de `get_my_allergens`, validada. */
export function parseMyAllergens(data: unknown): MyAllergens {
  if (!data || typeof data !== "object") return NO_ALLERGENS;
  const r = data as Record<string, unknown>;
  if (r.ok !== true) {
    return r.error === "feature_off" && r.has_saved === true
      ? { ...NO_ALLERGENS, savedWhileOff: true }
      : NO_ALLERGENS;
  }
  const list = Array.isArray(r.allergens) ? r.allergens : [];
  const allergens = [
    ...new Set(list.filter((a): a is Allergen => typeof a === "string" && KNOWN.has(a))),
  ];
  return {
    enabled: true,
    allergens,
    consentedAt: typeof r.consented_at === "string" ? r.consented_at : null,
    savedWhileOff: false,
  };
}
