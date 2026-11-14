"use client";

import { createContext, useContext, useState } from "react";
import { can, canOpen, sectionOf, type PanelAccess } from "@/lib/panel-sections-pure";

const EMPTY: PanelAccess = { admin: false, permissions: [] };
const PanelAccessContext = createContext<PanelAccess>(EMPTY);
const PanelAccessUpdateContext = createContext<(next: PanelAccess) => void>(
  () => undefined
);

/**
 * Lo que la persona puede hacer, para los componentes del panel (G03). El
 * servidor manda `access` en cada render del layout; desde G03b el vigilante
 * del panel puede adelantarlo (`usePanelAccessUpdate`) cuando la base avisa
 * que los permisos cambiaron. El valor adelantado vale solo hasta que el
 * servidor manda otro: lo que dice el servidor siempre gana.
 */
export default function PanelAccessProvider({
  access,
  children,
}: {
  access: PanelAccess;
  children: React.ReactNode;
}) {
  const [override, setOverride] = useState<{
    base: PanelAccess;
    value: PanelAccess;
  } | null>(null);
  const current = override && override.base === access ? override.value : access;
  const update = (next: PanelAccess) => setOverride({ base: access, value: next });
  return (
    <PanelAccessUpdateContext.Provider value={update}>
      <PanelAccessContext.Provider value={current}>
        {children}
      </PanelAccessContext.Provider>
    </PanelAccessUpdateContext.Provider>
  );
}

/**
 * Permisos de la sesión en los componentes del panel. Solo decide qué
 * botones se muestran: la base vuelve a validar cada acción.
 */
export function usePanelAccess() {
  const access = useContext(PanelAccessContext);
  return {
    access,
    admin: access.admin,
    can: (key: string) => can(access, key),
    /** true si la sección del menú se abre para esta persona. */
    opens: (href: string) => {
      const section = sectionOf(href);
      return section !== null && canOpen(access, section);
    },
  };
}

/** Adelanta los permisos en el navegador (G03b); el servidor los confirma al refrescar. */
export function usePanelAccessUpdate() {
  return useContext(PanelAccessUpdateContext);
}
