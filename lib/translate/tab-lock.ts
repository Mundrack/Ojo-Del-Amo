/**
 * Un solo traductor de platos entre pestañas (revisión TR-14, docs/20). Cada
 * pestaña del panel tiene su proveedor y su Web Worker; sin coordinación, dos
 * pestañas abiertas en la PC traducían los mismos pendientes a la vez, cada
 * una con sus modelos en memoria. Con la Web Locks API
 * (`navigator.locks`) solo una pestaña traduce por vez:
 *
 *   · la pasada de pendientes al abrir el panel pide el candado «si está
 *     libre» (`ifAvailable`): si otra pestaña ya traduce, no hace nada;
 *   · lo que el dueño guarda o pide a propósito espera su turno, y al llegar
 *     relee el plato: si la otra pestaña ya lo tradujo, no queda nada que
 *     hacer.
 *
 * Sin `navigator.locks` (navegadores viejos) corre sin candado, como antes.
 */
export const DISH_TRANSLATION_LOCK = "ojo-dish-translation";

/** Lo que se usa de `navigator.locks` (en las pruebas, un doble). */
export interface TabLocks {
  request<T>(
    name: string,
    options: { ifAvailable?: boolean },
    callback: (lock: unknown) => Promise<T>
  ): Promise<T>;
}

/**
 * Corre `task` con el candado `name`. Con `ifAvailable`, si otra pestaña lo
 * tiene, no la corre y devuelve false; sin él, espera su turno. Devuelve
 * true si la tarea corrió. Los errores de la tarea se propagan.
 */
export async function runExclusive(
  locks: TabLocks | undefined,
  name: string,
  { ifAvailable = false }: { ifAvailable?: boolean },
  task: () => Promise<void>
): Promise<boolean> {
  if (!locks) {
    await task();
    return true;
  }
  return locks.request(name, { ifAvailable }, async (lock) => {
    if (lock === null) return false;
    await task();
    return true;
  });
}
