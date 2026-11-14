import { useSyncExternalStore } from "react";
import {
  CONSENT_STORAGE_KEY,
  parseRememberedConsent,
  rememberedNow,
  type RememberedConsent,
} from "@/lib/legal-consent-pure";

/**
 * 6.6 (B6.2): lo que el teléfono recuerda de los términos (sin cuenta), como
 * el carrito (`lib/cart-store.ts`): `useSyncExternalStore` lee el
 * almacenamiento solo en el navegador (en el servidor, nada) y avisa cuando
 * cambia, también desde otra pestaña. Si el almacenamiento está lleno,
 * bloqueado o roto, no se recuerda nada y la casilla se vuelve a pedir: nunca
 * se da por aceptado algo que no se leyó.
 */
const listeners = new Set<() => void>();
/** Lo último leído, para devolver el mismo objeto mientras no cambie. */
let cache: { raw: string | null; value: RememberedConsent | null } = {
  raw: null,
  value: null,
};

function readRaw(): string | null {
  try {
    return window.localStorage.getItem(CONSENT_STORAGE_KEY);
  } catch {
    return null;
  }
}

function getSnapshot(): RememberedConsent | null {
  const raw = readRaw();
  if (raw !== cache.raw) {
    let value: RememberedConsent | null = null;
    try {
      value = raw ? parseRememberedConsent(JSON.parse(raw), new Date()) : null;
    } catch {
      value = null;
    }
    cache = { raw, value };
  }
  return cache.value;
}

function getServerSnapshot(): RememberedConsent | null {
  return null;
}

function subscribe(onChange: () => void) {
  listeners.add(onChange);
  window.addEventListener("storage", onChange);
  return () => {
    listeners.delete(onChange);
    window.removeEventListener("storage", onChange);
  };
}

/** Lo que este teléfono recuerda de los términos, o null. */
export function useRememberedConsent(): RememberedConsent | null {
  return useSyncExternalStore(subscribe, getSnapshot, getServerSnapshot);
}

/** Recuerda en este teléfono que se aceptó `version` ahora y avisa a la pantalla. */
export function rememberConsent(version: string, now = new Date()): void {
  if (typeof window === "undefined") return;
  try {
    window.localStorage.setItem(
      CONSENT_STORAGE_KEY,
      JSON.stringify(rememberedNow(version, now))
    );
  } catch {
    // Almacenamiento lleno o bloqueado: la próxima vez se vuelve a preguntar.
  }
  listeners.forEach((listener) => listener());
}
