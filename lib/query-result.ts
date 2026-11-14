/**
 * Fallo ≠ vacío (regla C11 de docs/00, H06d): una consulta que falla no se
 * muestra como «no hay datos». Las páginas del panel y «Mis pedidos» pasan
 * el `{data, error}` de Supabase por aquí y pintan un aviso cuando
 * `degraded` es true (hallazgo rutas-errores-7 de docs/26).
 */
import { logError } from "@/lib/log";

export interface RowsResult<T> {
  rows: T[];
  /** true cuando la consulta falló: las filas están vacías pero NO son reales. */
  degraded: boolean;
}

/** Las filas de una consulta o, si falló, ninguna con `degraded: true` y el error anotado. */
export function rowsOrDegraded<T>(
  scope: string,
  result: { data: T[] | null; error: unknown }
): RowsResult<T> {
  if (result.error) {
    logError(scope, result.error);
    return { rows: [], degraded: true };
  }
  return { rows: result.data ?? [], degraded: false };
}
