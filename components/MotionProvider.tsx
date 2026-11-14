"use client";

import { LazyMotion, MotionConfig } from "framer-motion";

/** Las funciones de animación bajan aparte, después de la carga inicial. */
const loadFeatures = () => import("./motion-features").then((mod) => mod.default);

/**
 * Animaciones de toda la app (H33, PERF-07 y A11Y-05 de docs/11).
 *
 * - `LazyMotion`: los componentes usan `m.*` en lugar de `motion.*`, que traía
 *   todas las funciones de Framer Motion (arrastre, layout…) a cada página.
 *   Las que sí se usan (`domAnimation`) se descargan aparte, como recomienda
 *   el fabricante. `strict` hace fallar un `motion.*` olvidado.
 * - `MotionConfig reducedMotion="user"`: si la persona pidió menos movimiento
 *   en su sistema (`prefers-reduced-motion`), no hay desplazamientos ni
 *   escalas; los cambios de opacidad se mantienen.
 */
export default function MotionProvider({ children }: { children: React.ReactNode }) {
  return (
    <LazyMotion features={loadFeatures} strict>
      <MotionConfig reducedMotion="user">{children}</MotionConfig>
    </LazyMotion>
  );
}
