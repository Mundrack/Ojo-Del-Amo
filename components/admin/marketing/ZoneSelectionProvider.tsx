"use client";

import { createContext, useCallback, useContext, useMemo, useRef, useState } from "react";

/** El id del detalle del sector, para `aria-controls` de quien lo abre. */
export const ZONE_DETAIL_ID = "zone-detail";

interface ZoneSelection {
  /** El sector abierto (id de `delivery_zones`), o null. */
  selected: string | null;
  /** Abre un sector; `from` es el control que lo abrió: al cerrar, el foco vuelve ahí. */
  select(zoneId: string, from?: HTMLElement | null): void;
  /** Cierra el detalle y devuelve el foco a la fila o al mapa que lo abrió. */
  close(): void;
}

const SelectionContext = createContext<ZoneSelection>({
  selected: null,
  select: () => undefined,
  close: () => undefined,
});

/**
 * El sector que se eligió en Marketing → Sectores (mapa por sectores), para
 * que el mapa, el detalle y la comparativa abran el mismo: al tocarlo en el
 * mapa o en la tabla se ve su detalle y el mapa lo resalta. Al cerrarlo, el
 * foco vuelve a quien lo abrió (regla E7): quien usa el teclado no pierde su
 * lugar en la tabla.
 */
export default function ZoneSelectionProvider({
  children,
}: {
  children: React.ReactNode;
}) {
  const [selected, setSelected] = useState<string | null>(null);
  const opener = useRef<HTMLElement | null>(null);
  const select = useCallback((zoneId: string, from?: HTMLElement | null) => {
    opener.current = from ?? null;
    setSelected(zoneId);
  }, []);
  const close = useCallback(() => {
    const back = opener.current;
    opener.current = null;
    setSelected(null);
    // Después de que el detalle se desmonte; si quien lo abrió ya no está, nada.
    if (back) requestAnimationFrame(() => back.isConnected && back.focus());
  }, []);
  const value = useMemo(() => ({ selected, select, close }), [selected, select, close]);
  return <SelectionContext.Provider value={value}>{children}</SelectionContext.Provider>;
}

/** El sector elegido y cómo cambiarlo, dentro de `ZoneSelectionProvider`. */
export function useZoneSelection(): ZoneSelection {
  return useContext(SelectionContext);
}
