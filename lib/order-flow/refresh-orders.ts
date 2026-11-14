/** Espera para juntar varios avisos seguidos en un solo refresco. */
const DEBOUNCE_MS = 400;

let timer: ReturnType<typeof setTimeout> | null = null;

/**
 * Un solo refresco de la lista de pedidos por ráfaga (H33, PERF-05 de docs/11).
 * Lo usan Realtime y las tarjetas después de su propio cambio: antes cada
 * cambio refrescaba dos veces (la tarjeta y el aviso de Realtime que llega
 * enseguida). Ahora los dos caen en la misma espera y se refresca una vez.
 */
export function scheduleOrdersRefresh(refresh: () => void): void {
  if (timer) clearTimeout(timer);
  timer = setTimeout(() => {
    timer = null;
    refresh();
  }, DEBOUNCE_MS);
}
