"use client";

import { createContext, useContext } from "react";
import { confirmOptions, type Ask } from "@/lib/confirm-pure";

/**
 * Contexto del cuadro de confirmación (G02b). Lo provee
 * `components/admin/ConfirmProvider` en el layout del panel. Fuera del
 * proveedor (no debería pasar en el panel) se usa el del navegador: es el
 * único `window.confirm` permitido, y `tests/unit/confirmaciones.test.ts`
 * vigila que no vuelva a aparecer en las pantallas.
 */
export const ConfirmContext = createContext<Ask>(async (input) =>
  window.confirm(confirmOptions(input).message)
);

/**
 * Pregunta antes de seguir; resuelve true solo si la persona confirmó.
 * Uso: `const ask = useConfirm(); if (!(await ask({ message, danger: true }))) return;`
 */
export function useConfirm(): Ask {
  return useContext(ConfirmContext);
}
