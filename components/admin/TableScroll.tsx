"use client";

import { useEffect, useRef, useState } from "react";
import { overflowsSideways } from "@/lib/table-scroll-pure";
import { cn } from "@/lib/utils";

/**
 * Contenedor de una tabla del panel (fila 2.1, celular y tableta): si la
 * tabla no cabe, se desliza de lado dentro de su caja y la página entera
 * nunca se corre. Solo cuando no cabe (lo mide un `ResizeObserver`, de la
 * caja y de la tabla) la caja es una región con nombre que se enfoca con Tab
 * y se mueve con las flechas (axe, `scrollable-region-focusable`); si cabe,
 * no es región ni parada de teclado y en la PC nada cambia. `label` es el
 * título de esa tabla (en un bucle, el del asiento o del grupo), nunca un
 * texto genérico. Al imprimir no corta nada. Se usa también desde
 * componentes de servidor (las filas llegan como `children`).
 */
export default function TableScroll({
  label,
  className,
  children,
}: {
  /** Nombre de la región para el lector de pantalla: el título de la tabla. */
  label: string;
  className?: string;
  children: React.ReactNode;
}) {
  const box = useRef<HTMLDivElement>(null);
  const [slides, setSlides] = useState(false);

  useEffect(() => {
    const el = box.current;
    if (!el) return;
    const measure = () => setSlides(overflowsSideways(el.scrollWidth, el.clientWidth));
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    for (const child of Array.from(el.children)) observer.observe(child);
    return () => observer.disconnect();
  }, []);

  return (
    <div
      ref={box}
      role={slides ? "region" : undefined}
      aria-label={slides ? label : undefined}
      tabIndex={slides ? 0 : undefined}
      data-table-scroll=""
      data-slides={slides ? "true" : undefined}
      className={cn(
        "max-w-full overflow-x-auto overscroll-x-contain print:overflow-visible",
        "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ojo-gold",
        className
      )}
    >
      {children}
    </div>
  );
}
