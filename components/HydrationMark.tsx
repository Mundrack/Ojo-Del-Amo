"use client";

import { useEffect } from "react";

/**
 * Marca `<html data-hydrated>` cuando React ya tomó la página (T3, B9.4). Las
 * e2e la esperan antes de tocar (`settle`): en WebKit la hidratación tarda más
 * y un toque anterior se perdía sin aviso. No dibuja nada.
 */
export default function HydrationMark() {
  useEffect(() => {
    document.documentElement.dataset.hydrated = "";
  }, []);
  return null;
}
