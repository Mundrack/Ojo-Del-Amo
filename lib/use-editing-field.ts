"use client";

import { useEffect, useState } from "react";
import { isEditingField } from "@/lib/editing-field-pure";

function editing(target: EventTarget | null): boolean {
  return (
    target instanceof HTMLElement &&
    !target.isContentEditable &&
    isEditingField(target.tagName, target.getAttribute("type"))
  );
}

/**
 * true mientras la persona está en un campo que abre el teclado o la rueda
 * del celular (`isEditingField`). Escucha el foco de toda la página: al pasar
 * de un campo a otro sigue en true y al salir de todos vuelve a false.
 */
export function useEditingField(): boolean {
  const [active, setActive] = useState(false);
  useEffect(() => {
    const onFocusIn = (e: FocusEvent) => setActive(editing(e.target));
    // Al salir, `relatedTarget` es lo que recibe el foco (null si nada).
    const onFocusOut = (e: FocusEvent) => setActive(editing(e.relatedTarget));
    document.addEventListener("focusin", onFocusIn);
    document.addEventListener("focusout", onFocusOut);
    return () => {
      document.removeEventListener("focusin", onFocusIn);
      document.removeEventListener("focusout", onFocusOut);
    };
  }, []);
  return active;
}
