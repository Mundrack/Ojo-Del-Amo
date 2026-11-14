"use client";

import { useEffect, useState } from "react";

/** Tope de cada espera: un setTimeout más largo que ~24,8 días se dispara al instante. */
const MAX_WAIT_MS = 6 * 60 * 60 * 1000;

/**
 * Si ya llegó la hora `at` (ms), y vuelve a pintar justo al llegar: una
 * reserva titila desde su hora (pedido del dueño, 22-oct). Antes de montar
 * cuenta como no llegada, así el servidor y el navegador pintan lo mismo.
 */
export function useTimeReached(at: number | null): boolean {
  const [reached, setReached] = useState<number | null>(null);
  useEffect(() => {
    if (at === null) return;
    let timer: ReturnType<typeof setTimeout>;
    const check = () => {
      const wait = at - Date.now();
      if (wait <= 0) setReached(at);
      else timer = setTimeout(check, Math.min(wait, MAX_WAIT_MS));
    };
    timer = setTimeout(check, 0);
    return () => clearTimeout(timer);
  }, [at]);
  return at !== null && reached === at;
}
