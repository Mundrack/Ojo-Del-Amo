/** Cuánto espera como mucho el navegador libre, y la espera fija de Safari. */
const IDLE_TIMEOUT_MS = 3000;
const FALLBACK_DELAY_MS = 1500;

/**
 * Descarga un módulo cuando el navegador queda libre después de la carga
 * inicial (presupuesto de JavaScript de H33): no cuenta para la primera
 * pintura y, cuando la persona lo abre, ya está. Safari no tiene
 * `requestIdleCallback`; ahí espera un momento fijo. Devuelve cómo cancelarlo
 * (para el `return` de un `useEffect`).
 */
export function preloadWhenIdle(load: () => Promise<unknown>): () => void {
  if (typeof window === "undefined") return () => {};
  const run = () => {
    load().catch(() => {
      // Si falla, se vuelve a pedir al abrir: no hay nada que avisar.
    });
  };
  if (typeof window.requestIdleCallback === "function") {
    const id = window.requestIdleCallback(run, { timeout: IDLE_TIMEOUT_MS });
    return () => window.cancelIdleCallback(id);
  }
  const id = window.setTimeout(run, FALLBACK_DELAY_MS);
  return () => window.clearTimeout(id);
}
