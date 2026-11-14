"use client";

import dynamic from "next/dynamic";

/**
 * `ExpenseDonut` con carga diferida (H33, PERF-07 de docs/11): Recharts pesa unos
 * 130 kB (gzip) y solo dibuja en el navegador, porque mide su contenedor; se
 * descarga después del primer pintado. Mientras tanto queda un hueco del
 * mismo alto, para que la página no salte.
 */
const ExpenseDonutLazy = dynamic(() => import("./ExpenseDonut"), {
  ssr: false,
  loading: () => <div className="w-full h-64 md:h-72" aria-hidden />,
});

export default ExpenseDonutLazy;
