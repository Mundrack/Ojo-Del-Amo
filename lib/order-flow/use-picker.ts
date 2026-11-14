"use client";

import { useState } from "react";
import { ADULT_CONFIRMED_KEY } from "@/lib/allergens";

/**
 * Comportamiento del selector de plato (H13a): recordar por visita que la
 * persona confirmó ser mayor de edad (bebidas alcohólicas). El bloqueo del
 * fondo pasó a `useScrollLock` (fila 2.1) y, desde B6.8, Esc y el foco a
 * `useModalFocus`, los mismos de todas las ventanas.
 */

function readAdultConfirmed(): boolean {
  try {
    return sessionStorage.getItem(ADULT_CONFIRMED_KEY) === "1";
  } catch {
    return false; // sin storage: se vuelve a preguntar
  }
}

/** Mayoría de edad para bebidas alcohólicas: se confirma una vez por visita. */
export function useAdultConfirmation() {
  // Se lee al montar en el navegador; en el servidor no hay storage.
  const [confirmed, setConfirmed] = useState(() =>
    typeof window === "undefined" ? false : readAdultConfirmed()
  );
  function confirm(value: boolean) {
    setConfirmed(value);
    try {
      sessionStorage.setItem(ADULT_CONFIRMED_KEY, value ? "1" : "0");
    } catch {
      /* sin storage */
    }
  }
  return { confirmed, confirm };
}
