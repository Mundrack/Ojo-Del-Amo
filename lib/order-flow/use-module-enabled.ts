"use client";

import { useEffect, useState } from "react";
import type { ModuleKey } from "@/lib/modules-pure";
import { getModuleSwitches } from "@/lib/services/module-switches";

/**
 * ¿Está encendido un módulo? (H15b). Se pregunta al montar en el navegador;
 * mientras responde, o si falla, cuenta como apagado: un módulo nunca
 * aparece sin que la base lo confirme.
 */
export function useModuleEnabled(key: ModuleKey): boolean {
  const [enabled, setEnabled] = useState(false);
  useEffect(() => {
    let active = true;
    getModuleSwitches().then((switches) => {
      if (active) setEnabled(switches[key]);
    });
    return () => {
      active = false;
    };
  }, [key]);
  return enabled;
}
