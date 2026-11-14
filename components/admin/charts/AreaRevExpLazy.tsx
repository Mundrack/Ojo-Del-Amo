"use client";

import dynamic from "next/dynamic";

/**
 * `AreaRevExp` con carga diferida (H33, PERF-07 de docs/11): Recharts pesa unos
 * 130 kB (gzip) y solo dibuja en el navegador, porque mide su contenedor; se
 * descarga después del primer pintado. Mientras tanto queda un hueco del
 * mismo alto, para que la página no salte.
 */
const AreaRevExpLazy = dynamic(() => import("./AreaRevExp"), {
  ssr: false,
  loading: () => <div className="w-full h-72 md:h-96" aria-hidden />,
});

export default AreaRevExpLazy;
