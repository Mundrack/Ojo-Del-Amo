"use client";

import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useState,
  type ReactNode,
} from "react";
import {
  stepErrorField,
  type GuidedFieldKey,
  type StepError,
} from "@/lib/guided-order-pure";

/**
 * El aviso de un campo del pedido guiado (B6.8, i18n-a11y-perf-15 de
 * docs/26): antes, «falta el nombre» o «el teléfono no sirve» solo salían en
 * un aviso flotante y el foco se quedaba en el botón. Ahora el campo queda
 * marcado (`aria-invalid`), el mensaje va debajo (`aria-describedby`) y el
 * foco va al campo. `GuidedField` lo lee de aquí; el error se borra al
 * corregir el campo o al cambiar de paso.
 */
export interface GuidedFieldError {
  field: GuidedFieldKey;
  message: string;
}

interface ErrorContext {
  error: GuidedFieldError | null;
  clear: () => void;
}

const GuidedErrorContext = createContext<ErrorContext>({ error: null, clear: () => {} });

/** El mensaje de `field` si el aviso es suyo, y cómo borrarlo al corregir. */
export function useGuidedFieldError(field?: GuidedFieldKey): {
  message: string | null;
  clear: () => void;
} {
  const { error, clear } = useContext(GuidedErrorContext);
  return { message: field && error?.field === field ? error.message : null, clear };
}

/**
 * El estado del aviso del pedido guiado. `show` devuelve false si el error
 * no es de un campo (se avisa como antes). El aviso es del paso en que se
 * dio: al cambiar de paso deja de verse sin borrar nada en un efecto.
 */
export function useGuidedErrors(step: string) {
  const [state, setState] = useState<
    (GuidedFieldError & { step: string; at: number }) | null
  >(null);
  const current = state && state.step === step ? state : null;
  const clear = useCallback(() => setState(null), []);
  const show = useCallback(
    (error: StepError, message: string): boolean => {
      const field = stepErrorField(error);
      if (!field) return false;
      setState({ field, message, step, at: Date.now() });
      return true;
    },
    [step]
  );
  // El foco va al campo marcado cada vez que se avisa (también si se repite).
  useEffect(() => {
    if (current) document.querySelector<HTMLElement>('[aria-invalid="true"]')?.focus();
  }, [current]);
  const value = useMemo<ErrorContext>(
    () => ({
      error: current ? { field: current.field, message: current.message } : null,
      clear,
    }),
    [current, clear]
  );
  return { show, value };
}

export function GuidedErrorProvider({
  value,
  children,
}: {
  value: ErrorContext;
  children: ReactNode;
}) {
  return (
    <GuidedErrorContext.Provider value={value}>{children}</GuidedErrorContext.Provider>
  );
}
