"use client";

import { useCallback, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import { errorKey } from "@/lib/errors";
import { PRIVACY_VERSION } from "@/lib/legal";
import { logError } from "@/lib/log";
import { NO_CONSENTS, type ConsentPurpose, type ConsentState } from "@/lib/loyalty-pure";
import {
  EMPTY_REGISTER_FORM,
  registerFormError,
  signupErrorKey,
  signupMetadata,
  type RegisterForm,
  type RegisterFormError,
  type SignupErrorKey,
} from "./register-pure";

export type RegisterOutcome =
  | { kind: "invalid"; key: RegisterFormError }
  | { kind: "signup_failed"; key: SignupErrorKey; error: unknown }
  | { kind: "pending_confirm" }
  | { kind: "signed_in" };

/**
 * Estado y envío del registro (H16 parte la página): signUp con los
 * metadatos y, si el proyecto no exige confirmar el correo, entrada directa.
 * La página solo pinta y muestra los avisos según el resultado.
 */
export function useRegister() {
  const [form, setForm] = useState<RegisterForm>(EMPTY_REGISTER_FORM);
  const [optIns, setOptIns] = useState<ConsentState>(NO_CONSENTS);
  const [loading, setLoading] = useState(false);

  const set = useCallback(
    <K extends keyof RegisterForm>(key: K, value: RegisterForm[K]) =>
      setForm((f) => ({ ...f, [key]: value })),
    []
  );
  const setOptIn = useCallback(
    (purpose: ConsentPurpose, granted: boolean) =>
      setOptIns((s) => ({ ...s, [purpose]: granted })),
    []
  );

  const submit = useCallback(
    async (offerOptIns: boolean): Promise<RegisterOutcome> => {
      const invalid = registerFormError(form);
      if (invalid) return { kind: "invalid", key: invalid };
      setLoading(true);
      const supabase = createClient();
      let signErr: unknown = null;
      try {
        const res = await supabase.auth.signUp({
          email: form.email.trim(),
          password: form.password,
          options: {
            // Las casillas opcionales solo viajan si se ofrecieron (módulo encendido).
            data: signupMetadata(
              form,
              offerOptIns ? optIns : NO_CONSENTS,
              PRIVACY_VERSION
            ),
          },
        });
        signErr = res.error;
      } catch (netErr) {
        signErr = netErr;
      }
      if (signErr) {
        setLoading(false);
        const key = errorKey(signErr);
        logError("registro", signErr, { code: key ?? undefined });
        const message = (signErr as { message?: string }).message ?? "";
        return {
          kind: "signup_failed",
          key: signupErrorKey(message, key),
          error: signErr,
        };
      }
      // Si el proyecto no exige confirmar el correo, entra directo.
      const { error: signInErr } = await supabase.auth.signInWithPassword({
        email: form.email.trim(),
        password: form.password,
      });
      setLoading(false);
      return signInErr ? { kind: "pending_confirm" } : { kind: "signed_in" };
    },
    [form, optIns]
  );

  return { form, set, optIns, setOptIn, loading, submit };
}
