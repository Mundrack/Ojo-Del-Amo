/**
 * El aviso de un campo de un formulario del panel (B9.4, regla F2): en lugar
 * de un aviso flotante, el campo queda marcado (`aria-invalid`), el mensaje va
 * debajo (`aria-describedby`) y el foco va al campo. Puro: lo usa el hook
 * `useFieldErrors` y lo prueban las unitarias.
 */
export interface FieldError {
  field: string;
  message: string;
}

/** El mensaje que va debajo del campo, con el id que nombra `aria-describedby`. */
export interface FieldNote {
  id: string;
  text: string;
}

/** Lo que lleva el control: su marca y, si el aviso es suyo, el enlace al mensaje. */
export interface FieldAria {
  "data-field": string;
  "aria-invalid"?: true;
  "aria-describedby"?: string;
}

/** La marca con la que se encuentra el campo para darle el foco. */
export function fieldMark(baseId: string, field: string): string {
  return `${baseId}:${field}`;
}

function fieldMessageId(baseId: string, field: string): string {
  return `${baseId}-${field}-error`;
}

/** Los atributos del campo: marcado y enlazado a su mensaje solo si el aviso es suyo. */
export function fieldAria(
  error: FieldError | null,
  baseId: string,
  field: string
): FieldAria {
  if (error?.field !== field) return { "data-field": fieldMark(baseId, field) };
  return {
    "data-field": fieldMark(baseId, field),
    "aria-invalid": true,
    "aria-describedby": fieldMessageId(baseId, field),
  };
}

/** El mensaje de un campo, si el aviso es suyo. */
export function fieldMessage(
  error: FieldError | null,
  baseId: string,
  field: string
): FieldNote | null {
  return error?.field === field
    ? { id: fieldMessageId(baseId, field), text: error.message }
    : null;
}
