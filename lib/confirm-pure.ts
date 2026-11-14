/**
 * Cuadro de confirmación del panel (G02b, pedido del dueño el 2026-10-14):
 * antes de borrar o cambiar algo importante se pregunta una sola vez, con un
 * cuadro accesible igual en todas las pantallas. Puro: tipos y normalización;
 * el cuadro vive en `components/admin/ConfirmProvider` y el hook en
 * `lib/use-confirm`.
 */

/** Lo que se pregunta antes de una acción importante. */
export interface ConfirmOptions {
  /** La pregunta, con lo que se va a hacer y a qué. */
  message: string;
  /** Título corto; por defecto «¿Seguro que quieres seguir?». */
  title?: string;
  /** Texto del botón que confirma; por defecto «Sí, continuar» o «Sí, eliminar». */
  okLabel?: string;
  /** true si borra o no se puede deshacer: botón de peligro y «Sí, eliminar». */
  danger?: boolean;
}

/** Pregunta y resuelve true solo si la persona confirmó. */
export type Ask = (input: ConfirmOptions | string) => Promise<boolean>;

/** Normaliza lo que recibe `ask`: una cadena es solo el mensaje. */
export function confirmOptions(input: ConfirmOptions | string): ConfirmOptions {
  return typeof input === "string" ? { message: input } : input;
}
