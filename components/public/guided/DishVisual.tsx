"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { Layers, UtensilsCrossed } from "lucide-react";
import type { CartModifier, MenuComponent } from "@/lib/customization-pure";
import type { Layer } from "@/lib/guided-menu-pure";
import type { MenuItem } from "@/lib/types";
import { supabaseEnv } from "@/lib/env";
import { modelUrl } from "@/lib/viewer-pure";
import { cn } from "@/lib/utils";
import MenuItemImage from "@/components/public/MenuItemImage";
import DishViewerFrame from "@/components/public/viewer/DishViewerFrame";
import BurgerLayers from "./BurgerLayers";

/** Alto del dibujo por capas: en el teléfono deja ver los controles; en PC, grande. */
const LAYERS_HEIGHT = { phone: 220, wide: 380 } as const;

/**
 * Lo que se ve del plato (6.2, docs/42): el modelo 3D si lo tiene (H29, y
 * desde 5.2 los platos servidos con su opción y sus porciones); si no, las
 * capas en 2D cuando sus ingredientes las traen (5.3); si no, la foto. Con 3D
 * o capas y foto, la persona elige cuál ver.
 */
export default function DishVisual({
  item,
  layers,
  components,
  modifiers,
  wide,
  variantKey = null,
  addonNames = [],
}: {
  item: MenuItem;
  layers: Layer[];
  components: MenuComponent[];
  modifiers: CartModifier[];
  wide: boolean;
  /** 5.2: la opción elegida (papas cocinadas o fritas) y lo agregado con «Agrégale». */
  variantKey?: string | null;
  addonNames?: string[];
}) {
  const t = useTranslations("guided.dish");
  const [exploded, setExploded] = useState(false);
  const [photo, setPhoto] = useState(false);
  const chip =
    "min-h-11 rounded-full border px-4 text-sm font-medium transition active:scale-95";

  if (item.model && !(photo && item.image_url)) {
    return (
      <div>
        <DishViewerFrame
          url={modelUrl(supabaseEnv().url, item.model.path)}
          offsets={item.model.layer_offsets}
          components={components}
          modifiers={modifiers}
          variantKeys={(item.variants ?? []).map((v) => v.key)}
          variantKey={variantKey}
          addonNames={addonNames}
          labels={{ explode: t("separate"), assemble: t("join") }}
        />
        {item.image_url && (
          <div className="flex justify-center pb-2">
            <button
              type="button"
              onClick={() => setPhoto(true)}
              className={cn(chip, "border-ojo-line bg-ojo-black/60 text-ojo-cream")}
              data-testid="guided-show-photo"
            >
              {t("show_photo")}
            </button>
          </div>
        )}
      </div>
    );
  }

  const canLayers = layers.length > 0;
  const showLayers = canLayers && (!photo || !item.image_url);
  return (
    <div className="relative overflow-hidden rounded-3xl bg-[radial-gradient(circle_at_50%_70%,rgba(201,162,75,0.18),transparent_70%)]">
      {showLayers ? (
        <BurgerLayers
          layers={layers}
          exploded={exploded}
          height={wide ? LAYERS_HEIGHT.wide : LAYERS_HEIGHT.phone}
          className="pt-4"
        />
      ) : item.image_url ? (
        <MenuItemImage url={item.image_url} alt={item.name} ratio="4/3" />
      ) : (
        <div
          className="grid place-items-center text-ojo-gold/70"
          style={{ height: wide ? LAYERS_HEIGHT.wide : LAYERS_HEIGHT.phone }}
        >
          <UtensilsCrossed className="h-16 w-16" aria-hidden />
        </div>
      )}

      {(canLayers || item.image_url) && (
        <div className="flex flex-wrap items-center justify-center gap-2 p-3">
          {item.model && (
            <button
              type="button"
              onClick={() => setPhoto(false)}
              className={cn(chip, "border-ojo-gold bg-ojo-black/60 text-ojo-gold")}
              data-testid="guided-show-3d"
            >
              {t("show_3d")}
            </button>
          )}
          {showLayers && (
            <button
              type="button"
              onClick={() => setExploded((v) => !v)}
              aria-pressed={exploded}
              data-testid="guided-explode"
              className={cn(chip, "border-ojo-gold bg-ojo-black/60 text-ojo-gold")}
            >
              <Layers className="mr-1.5 inline h-4 w-4 align-[-2px]" aria-hidden />
              {exploded ? t("join") : t("separate")}
            </button>
          )}
          {/* Con modelo, «Ver en 3D» ya vuelve del todo: las capas 2D son para los platos sin modelo. */}
          {canLayers && item.image_url && !item.model && (
            <button
              type="button"
              onClick={() => setPhoto((v) => !v)}
              className={cn(chip, "border-ojo-line bg-ojo-black/60 text-ojo-cream")}
            >
              {photo ? t("show_layers") : t("show_photo")}
            </button>
          )}
        </div>
      )}
    </div>
  );
}
