"use client";

import { useEffect, useState } from "react";
import { DEFAULT_GUIDED_CONFIG, type GuidedConfig } from "@/lib/guided-config-pure";
import { fetchGuidedConfig } from "@/lib/services/guided";

/**
 * La configuración pública del pedido guiado (6.1): se pide una vez al montar.
 * Mientras responde, o si falla, vale la de fábrica (un local, 9 mesas,
 * especiales desde 20 personas); `create_order` aplica la regla de verdad.
 */
export function useGuidedConfig(): GuidedConfig {
  const [config, setConfig] = useState<GuidedConfig>(DEFAULT_GUIDED_CONFIG);
  useEffect(() => {
    let active = true;
    void fetchGuidedConfig().then((loaded) => {
      if (active && loaded) setConfig(loaded);
    });
    return () => {
      active = false;
    };
  }, []);
  return config;
}
