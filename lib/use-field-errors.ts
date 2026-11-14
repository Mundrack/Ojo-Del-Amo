"use client";

import { useCallback, useEffect, useId, useState } from "react";
import { toast } from "sonner";
import {
  fieldAria,
  fieldMark,
  fieldMessage,
  type FieldAria,
  type FieldError,
} from "@/lib/field-errors-pure";

/** Lo que `field(campo)` pone en el control: la marca, el enlace y el borrado al corregir. */
export type FieldProps = FieldAria & { onInput?: () => void };

/**
 * El aviso de un campo en un formulario del panel (B9.4, regla F2; como el
 * de la web pública en B6.8). `show(campo, mensaje)` marca el campo, deja el
 * mensaje debajo y le da el foco; corregir el campo lo borra. `field(campo)`
 * va en el control y `message(campo)` en `FieldMessage`. Si el campo no
 * está en pantalla, el mensaje sale como aviso flotante: nunca se pierde.
 */
export function useFieldErrors() {
  const baseId = useId();
  const [error, setError] = useState<(FieldError & { at: number }) | null>(null);
  const clear = useCallback(() => setError(null), []);
  const show = useCallback((field: string, message: string) => {
    setError({ field, message, at: Date.now() });
  }, []);
  // El foco va al campo marcado cada vez que se avisa (también si se repite).
  useEffect(() => {
    if (!error) return;
    const target = document.querySelector<HTMLElement>(
      `[data-field="${CSS.escape(fieldMark(baseId, error.field))}"]`
    );
    if (target) target.focus();
    else toast.error(error.message);
  }, [error, baseId]);
  const field = (name: string): FieldProps => ({
    ...fieldAria(error, baseId, name),
    ...(error?.field === name ? { onInput: clear } : {}),
  });
  const message = (name: string) => fieldMessage(error, baseId, name);
  return { show, clear, field, message };
}

/** El hook entero, para los subcomponentes que pintan campos del mismo formulario. */
export type FieldErrors = ReturnType<typeof useFieldErrors>;
