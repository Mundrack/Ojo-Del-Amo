"use client";

import { useEffect, useState } from "react";
import { msUntilChange, type OrderHours } from "@/lib/order-hours-pure";
import { fetchOrderHours } from "@/lib/services/order-hours";

/** Cuánto se espera a que se deje de escribir la hora de una reserva. */
const AT_DEBOUNCE_MS = 400;

interface Options {
  /** La sucursal; null, la principal. */
  branchId?: string | null;
  /** La hora de una reserva (ISO); null, ahora. */
  at?: string | null;
  enabled?: boolean;
}

/**
 * El horario de una sucursal en la web y en el panel (D123). Sin `at`, el de
 * ahora, que se vuelve a leer cuando el local cierra o abre (o cada pocas
 * horas); con `at`, el de esa hora, leído un momento después de escribirla.
 * null mientras carga, si la base no respondió o si está apagado: entonces
 * no hay aviso y la base decide.
 */
export function useOrderHours({
  branchId = null,
  at = null,
  enabled = true,
}: Options = {}): OrderHours | null {
  const scope = `${branchId ?? ""}|${at ?? ""}`;
  const [read, setRead] = useState<{ scope: string; hours: OrderHours | null } | null>(
    null
  );
  const [tick, setTick] = useState(0);

  useEffect(() => {
    if (!enabled) return;
    let alive = true;
    const id = window.setTimeout(
      () => {
        void fetchOrderHours(branchId, at).then((hours) => {
          if (alive) setRead({ scope: `${branchId ?? ""}|${at ?? ""}`, hours });
        });
      },
      at ? AT_DEBOUNCE_MS : 0
    );
    return () => {
      alive = false;
      window.clearTimeout(id);
    };
  }, [enabled, branchId, at, tick]);

  // Lo leído de otra sucursal u otra hora no vale para esta.
  const hours = enabled && read?.scope === scope ? read.hours : null;

  // Ahora: se vuelve a leer cuando el local cierra o abre.
  useEffect(() => {
    if (at) return;
    const ms = msUntilChange(hours, new Date());
    if (ms === null) return;
    const id = window.setTimeout(() => setTick((n) => n + 1), ms);
    return () => window.clearTimeout(id);
  }, [at, hours]);

  return hours;
}
