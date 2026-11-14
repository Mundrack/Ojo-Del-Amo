"use client";

import { useEffect } from "react";
import { preloadBrowserClient } from "@/lib/supabase/lazy-client";

/**
 * Precarga el cliente de Supabase cuando el navegador queda libre (H33): no
 * está en el JavaScript inicial, pero tiene que estar listo antes del primer
 * clic que lo use. No dibuja nada.
 */
export default function BrowserClientPreload() {
  useEffect(() => {
    preloadBrowserClient();
  }, []);
  return null;
}
