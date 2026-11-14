"use client";

import {
  cloneElement,
  isValidElement,
  useId,
  type ReactElement,
  type ReactNode,
} from "react";
import type { GuidedFieldKey } from "@/lib/guided-order-pure";
import { useGuidedFieldError } from "./field-error";

/**
 * Clase de los campos del pedido guiado (6.1): alto cómodo para el dedo y
 * letra de 16 px, que evita el zoom automático de iOS al enfocar.
 */
export const FIELD_CLASS =
  "w-full h-12 rounded-xl border border-ojo-line bg-transparent px-4 text-base text-ojo-cream placeholder:text-ojo-muted focus:border-ojo-gold focus:outline-none aria-[invalid=true]:border-ojo-danger";

/**
 * Un campo con su etiqueta arriba y, si hace falta, una ayuda debajo. Con
 * `field` (B6.8), si el aviso del paso es de este campo, el control queda
 * marcado (`aria-invalid`) y el mensaje va debajo, enlazado con
 * `aria-describedby` junto con la ayuda; al escribir se borra.
 */
export default function GuidedField({
  label,
  hint,
  field,
  children,
}: {
  label: string;
  hint?: string;
  field?: GuidedFieldKey;
  children: ReactNode;
}) {
  const hintId = useId();
  const errorId = useId();
  const { message, clear } = useGuidedFieldError(field);
  const describedBy =
    [hint ? hintId : null, message ? errorId : null].filter(Boolean).join(" ") ||
    undefined;
  const control = isValidElement(children)
    ? cloneElement(children as ReactElement<Record<string, unknown>>, {
        "aria-invalid": message ? true : undefined,
        "aria-describedby": describedBy,
      })
    : children;
  return (
    <label className="block min-w-0" onChange={message ? clear : undefined}>
      <span className="mb-1.5 block text-sm font-medium text-ojo-cream">{label}</span>
      {control}
      {hint && (
        <span id={hintId} className="mt-1 block text-xs text-ojo-muted">
          {hint}
        </span>
      )}
      {message && (
        <span
          id={errorId}
          className="mt-1 block text-xs text-ojo-danger"
          data-testid="guided-field-error"
        >
          {message}
        </span>
      )}
    </label>
  );
}
