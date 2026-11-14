"use client";

import type { CSSProperties } from "react";
import type { Layer, LayerKind } from "@/lib/guided-menu-pure";
import { cn } from "@/lib/utils";

/**
 * La hamburguesa por capas en 2D (5.3, docs/42), mientras no haya modelo 3D:
 * cada ingrediente es una capa apilada de abajo hacia arriba. Al separar, la
 * torre se corre a la izquierda, las capas se abren y su nombre aparece a la
 * derecha, siempre dentro del recuadro. React conserva cada capa entre
 * cambios, así que el movimiento es una transición, no un salto.
 */

/** Alto (px), ancho (% de la torre), fondo y forma de cada capa. Son colores de comida: no cambian con el tema. */
const STYLE: Record<
  LayerKind,
  { h: number; w: number; bg: string; radius: string; clip?: string }
> = {
  bun_bottom: {
    h: 26,
    w: 90,
    bg: "linear-gradient(#e2a85c,#b8742e)",
    radius: "14px 14px 40px 40px",
  },
  bun_top: {
    h: 52,
    w: 94,
    bg: "radial-gradient(circle at 40% 30%,#f1bb6b,#c27a2c 72%)",
    radius: "50% 50% 16% 16% / 72% 72% 28% 28%",
  },
  patty_lamb: { h: 22, w: 92, bg: "linear-gradient(#5b3424,#3a2016)", radius: "40px" },
  patty_beef: { h: 20, w: 90, bg: "linear-gradient(#6b3b26,#45261a)", radius: "40px" },
  chicken: { h: 18, w: 88, bg: "linear-gradient(#e6b26a,#c98a3d)", radius: "40px" },
  cheddar: {
    h: 8,
    w: 98,
    bg: "#f2b632",
    radius: "6px",
    clip: "polygon(0 0,100% 0,100% 55%,90% 100%,80% 55%,64% 100%,48% 55%,32% 100%,16% 55%,0 100%)",
  },
  provolone: {
    h: 8,
    w: 98,
    bg: "#f1e2b2",
    radius: "6px",
    clip: "polygon(0 0,100% 0,100% 55%,88% 100%,76% 55%,60% 100%,44% 55%,28% 100%,12% 55%,0 100%)",
  },
  bacon: {
    h: 8,
    w: 92,
    bg: "repeating-linear-gradient(90deg,#a5443a 0 14px,#e6a993 14px 20px)",
    radius: "8px",
  },
  lettuce: {
    h: 11,
    w: 100,
    bg: "#76a845",
    radius: "10px",
    clip: "polygon(0 40%,8% 0,16% 50%,26% 0,36% 50%,46% 0,56% 50%,66% 0,76% 50%,86% 0,94% 50%,100% 30%,100% 100%,0 100%)",
  },
  onion: { h: 8, w: 86, bg: "#9b5f22", radius: "8px" },
  pineapple: { h: 9, w: 82, bg: "#f0c93c", radius: "8px" },
  egg: {
    h: 12,
    w: 70,
    bg: "radial-gradient(circle,#f2a92c 0 28%,#fbf6ea 30%)",
    radius: "50%",
  },
  avocado: { h: 8, w: 76, bg: "#8fbf3e", radius: "8px" },
  sauce_house: { h: 5, w: 84, bg: "#ead6a3", radius: "6px" },
  sauce_dark: { h: 5, w: 84, bg: "#5a3a1f", radius: "6px" },
  sauce_red: { h: 5, w: 84, bg: "#7a2a1c", radius: "6px" },
  sauce_mustard: { h: 5, w: 84, bg: "#d9a92b", radius: "6px" },
  generic: { h: 8, w: 86, bg: "#b9a98a", radius: "8px" },
};
/** Aire entre capas al separarlas (px). */
const SPREAD_GAP = 14;
/** El ajonjolí negro de la tapa, como en las fotos del local. */
const SESAME = "radial-gradient(circle,#1d1d1d 1.4px,transparent 1.8px) 0 0 / 14px 9px";
const EASE = "450ms cubic-bezier(.2,.8,.2,1)";

/** Dónde queda cada capa (su base, en px desde abajo) y el alto total. */
function stack(
  layers: Layer[],
  exploded: boolean
): { bottoms: number[]; height: number } {
  const gap = exploded ? SPREAD_GAP : 0;
  const bottoms: number[] = [];
  let y = 0;
  for (const layer of layers) {
    bottoms.push(y);
    y += STYLE[layer.kind].h + gap;
  }
  return { bottoms, height: Math.max(1, y - gap) };
}

export default function BurgerLayers({
  layers,
  exploded,
  height,
  className,
}: {
  layers: Layer[];
  exploded: boolean;
  /** Alto disponible del dibujo (px): si la torre no cabe, se achica entera. */
  height: number;
  className?: string;
}) {
  const { bottoms, height: total } = stack(layers, exploded);
  const scale = Math.min(1, height / total);
  const tower: CSSProperties = {
    height: total,
    transform: `translateX(${exploded ? "-82%" : "-50%"}) scale(${scale.toFixed(3)})`,
    transformOrigin: "bottom center",
    transition: `transform ${EASE}`,
  };
  return (
    <div
      className={cn("relative w-full overflow-hidden", className)}
      style={{ height }}
      role="img"
      aria-label={layers.map((l) => l.label).join(", ")}
    >
      <div className="absolute bottom-0 left-1/2 w-[58%] max-w-72" style={tower}>
        {layers.map((layer, i) => {
          const s = STYLE[layer.kind];
          return (
            <div
              key={`${i}-${layer.kind}`}
              className="absolute left-1/2"
              style={{
                bottom: bottoms[i],
                width: `${s.w}%`,
                height: s.h,
                transform: "translateX(-50%)",
                transition: `bottom ${EASE}`,
              }}
            >
              <div
                className="h-full w-full shadow-sm"
                style={{ background: s.bg, borderRadius: s.radius, clipPath: s.clip }}
              />
              {layer.kind === "bun_top" && (
                <div
                  className="absolute inset-x-[18%] top-[18%] h-[30%]"
                  style={{ background: SESAME }}
                />
              )}
            </div>
          );
        })}
      </div>
      <ul
        aria-hidden
        className={cn(
          "absolute bottom-0 right-0 w-[40%] transition-opacity",
          exploded ? "opacity-100" : "opacity-0"
        )}
        style={{ height }}
      >
        {layers.map((layer, i) => (
          <li
            key={`${i}-${layer.kind}`}
            className="absolute right-1 left-0 truncate text-[11px] leading-none text-ojo-cream/85"
            style={{
              bottom: (bottoms[i] + STYLE[layer.kind].h / 2) * scale,
              transform: "translateY(50%)",
              transition: `bottom ${EASE}`,
            }}
          >
            {layer.label}
          </li>
        ))}
      </ul>
    </div>
  );
}
