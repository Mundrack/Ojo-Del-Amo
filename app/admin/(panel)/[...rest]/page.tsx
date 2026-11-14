import { notFound } from "next/navigation";

/**
 * Atrapa cualquier ruta de /admin que no exista y la manda a la 404 del
 * panel (`../not-found.tsx`), que conserva el menú lateral (DR38, H06d). Un
 * `not-found.tsx` anidado solo no basta: sin este catch-all, Next usa la 404
 * pública (hallazgo rutas-errores-12 de docs/26).
 */
export default function PanelCatchAll() {
  notFound();
}
