"use client";

import { useEffect, useMemo, useState } from "react";
import { useTranslations } from "next-intl";
import { Layers } from "lucide-react";
import type { CartModifier, MenuComponent } from "@/lib/customization-pure";
import { hiddenLayers, portionsForSlots, type LayerOffsets } from "@/lib/viewer-pure";
import DishViewerLazy from "./DishViewerLazy";

/** ¿El navegador dibuja WebGL? Sin él la vista 2D (la lista de ingredientes) alcanza. */
function webglAvailable(): boolean {
  try {
    const canvas = document.createElement("canvas");
    return Boolean(canvas.getContext("webgl2") ?? canvas.getContext("webgl"));
  } catch {
    return false;
  }
}

/**
 * El marco del visor 3D (H29): decide si hay WebGL, respeta
 * `prefers-reduced-motion` (la vista despiezada queda estática) y ofrece
 * «Ver qué lleva». Las capas siguen a los cambios del selector; en un plato
 * servido (5.2), también la opción elegida y lo agregado con «Agrégale», que
 * va a las ranuras. Toda la información del plato está en HTML debajo: el 3D
 * es una capa encima.
 */
export default function DishViewerFrame({
  url,
  offsets,
  components,
  modifiers,
  variantKeys = [],
  variantKey = null,
  addonNames = [],
  labels,
}: {
  url: string;
  offsets: LayerOffsets;
  components: MenuComponent[];
  modifiers: CartModifier[];
  variantKeys?: string[];
  variantKey?: string | null;
  addonNames?: string[];
  /** El texto del botón de separar y juntar; si no viene, el del selector («Ver qué lleva»). */
  labels?: { explode: string; assemble: string };
}) {
  const t = useTranslations("picker");
  const [supported, setSupported] = useState<boolean | null>(null);
  const [reducedMotion, setReducedMotion] = useState(false);
  const [exploded, setExploded] = useState(false);
  useEffect(() => {
    const motion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    // Lo que el navegador puede hacer se sabe solo al montar (hidratación).
    // eslint-disable-next-line react-hooks/set-state-in-effect
    setSupported(webglAvailable());
    setReducedMotion(motion);
    if (motion) setExploded(true);
  }, []);
  const hidden = useMemo(
    () => hiddenLayers(components, modifiers),
    [components, modifiers]
  );
  // Por su texto: los arreglos llegan nuevos en cada pintado y el visor
  // pondría y quitaría las porciones cada vez.
  const keysText = variantKeys.join("|");
  const keys = useMemo(() => (keysText ? keysText.split("|") : []), [keysText]);
  const portionsText = portionsForSlots(addonNames).join("|");
  const portions = useMemo(
    () => (portionsText ? portionsText.split("|") : []),
    [portionsText]
  );

  if (supported === false) {
    return (
      <p className="text-xs text-ojo-cream/65" data-testid="viewer-fallback">
        {t("no_3d")}
      </p>
    );
  }
  return (
    <div
      className="mb-4"
      data-testid="dish-viewer"
      data-exploded={exploded}
      data-reduced-motion={reducedMotion}
      data-hidden-layers={Array.from(hidden).sort().join(" ")}
      data-variant={variantKey ?? ""}
      data-portions={portions.join(" ")}
    >
      <div className="h-64 md:h-72 rounded-2xl overflow-hidden border border-ojo-line/60 bg-ojo-black/40">
        {supported && (
          <DishViewerLazy
            url={url}
            exploded={exploded}
            hidden={hidden}
            offsets={offsets}
            reducedMotion={reducedMotion}
            variantKeys={keys}
            variantKey={variantKey}
            portions={portions}
          />
        )}
      </div>
      <div className="mt-2 flex items-center justify-between gap-2">
        <p className="text-[11px] text-ojo-cream/65">{t("rotate_hint")}</p>
        {!reducedMotion && (
          <button
            type="button"
            onClick={() => setExploded((v) => !v)}
            aria-pressed={exploded}
            className="inline-flex items-center gap-1.5 rounded-full border border-ojo-line px-3 py-1.5 text-xs text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold"
          >
            <Layers className="w-3.5 h-3.5" aria-hidden />
            {exploded
              ? (labels?.assemble ?? t("assemble"))
              : (labels?.explode ?? t("explode"))}
          </button>
        )}
      </div>
    </div>
  );
}
