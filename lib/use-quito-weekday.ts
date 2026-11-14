"use client";

import { useSyncExternalStore } from "react";
import { quitoWeekday } from "@/lib/menu-days-pure";

/** Cada cuánto se vuelve a mirar el día (un minuto): el cambio de día llega solo. */
const CHECK_MS = 60_000;

function subscribe(onChange: () => void): () => void {
  const id = window.setInterval(onChange, CHECK_MS);
  return () => window.clearInterval(id);
}

/**
 * D126: el día de la semana de hoy en Ecuador (0 = domingo), solo en el
 * navegador. En el servidor y al hidratar es null: la carta viene en caché
 * (H33) y una página armada ayer no puede decir «No disponible hoy». La
 * regla la aplica `create_order`.
 */
export function useQuitoWeekday(): number | null {
  return useSyncExternalStore(
    subscribe,
    () => quitoWeekday(),
    () => null
  );
}
