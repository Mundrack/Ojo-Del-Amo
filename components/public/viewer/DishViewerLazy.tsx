"use client";

import dynamic from "next/dynamic";

/**
 * `DishViewer` con carga diferida (H29): three.js y React Three Fiber pesan
 * y solo hacen falta al abrir un plato con modelo; nunca entran en la carta
 * ni en el primer pintado (presupuesto de `rendimiento.spec`).
 */
const DishViewerLazy = dynamic(() => import("./DishViewer"), {
  ssr: false,
  loading: () => <div className="w-full h-64 md:h-72" aria-hidden />,
});

export default DishViewerLazy;
