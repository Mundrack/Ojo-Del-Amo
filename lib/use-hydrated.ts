import { useSyncExternalStore } from "react";

const subscribe = () => () => {};

/**
 * true recién cuando React ya tomó la página en el navegador (hidratación).
 * Los formularios de acceso se envían con JavaScript (`onSubmit` +
 * `preventDefault`): si alguien toca el botón antes de que eso pase, el
 * navegador hace su envío nativo, recarga la misma página y se pierde lo
 * escrito, sin ningún aviso (visto en producción el 15-oct en un celular
 * lento). Con este valor el botón nace deshabilitado en el HTML del servidor
 * y se habilita al hidratar.
 */
export function useHydrated(): boolean {
  return useSyncExternalStore(
    subscribe,
    () => true,
    () => false
  );
}
