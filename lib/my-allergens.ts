import { useSyncExternalStore } from "react";
import { NO_ALLERGENS, type MyAllergens } from "@/lib/my-allergens-pure";
import { getMyAllergens } from "@/lib/services/account";

/**
 * 6.5 (B6.3): las alergias de la cuenta para el pedido guiado. Se piden una
 * vez por sesión del navegador, cuando hay sesión (`loadSavedAllergens`), y
 * la pantalla del plato las lee al abrirse (`useSavedAllergens`) para dejarlas
 * marcadas. Con el interruptor apagado o sin nada guardado, vacío.
 */
const listeners = new Set<() => void>();
let saved: MyAllergens = NO_ALLERGENS;
let loadedFor: string | null = null;

function subscribe(onChange: () => void) {
  listeners.add(onChange);
  return () => {
    listeners.delete(onChange);
  };
}

/** Pide (una vez por cuenta) las alergias guardadas y avisa a quien las lee. */
export async function loadSavedAllergens(userId: string): Promise<void> {
  if (loadedFor === userId) return;
  loadedFor = userId;
  saved = await getMyAllergens();
  listeners.forEach((listener) => listener());
}

/** Las alergias guardadas de la cuenta con sesión (vacío si no hay o está apagado). */
export function useSavedAllergens(): MyAllergens {
  return useSyncExternalStore(
    subscribe,
    () => saved,
    () => NO_ALLERGENS
  );
}
