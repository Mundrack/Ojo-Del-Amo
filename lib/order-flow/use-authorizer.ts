"use client";

import { useEffect, useState } from "react";
import { useTranslations } from "next-intl";
import {
  panelSession,
  withAuthorizer,
  type AuthorizeFailure,
  type AuthorizeOutcome,
  type AuthorizerCredentials,
} from "@/lib/services/authorize";
import type { IsolatedClient } from "@/lib/services/isolated-auth";
import type { ServiceResult } from "@/lib/services/settings";
import { totpOk } from "@/lib/strong-auth-pure";

const EMPTY: Required<AuthorizerCredentials> = { email: "", password: "", code: "" };

/**
 * El estado de «quién autoriza» de un cuadro (filas 3.4 y 3.5): el correo
 * arranca con el de la sesión del panel, el código aparece solo si la cuenta
 * lo pide (`needs_code`) y cada intento borra el código (uno usado ya no
 * sirve). `requestedBy` es la cuenta en sesión, que viaja como dato. El
 * cuadro lo monta con `key` (o lo desmonta al cerrar) para empezar limpio.
 */
export function useAuthorizer(open: boolean) {
  const tAuth = useTranslations("admin.orders.authorize");
  const tStrong = useTranslations("admin.strong_auth");
  const [credentials, setCredentials] = useState(EMPTY);
  const [needsCode, setNeedsCode] = useState(false);
  const [requestedBy, setRequestedBy] = useState<string | null>(null);

  useEffect(() => {
    if (!open) return;
    let alive = true;
    panelSession().then((session) => {
      if (!alive || !session) return;
      setRequestedBy(session.userId);
      setCredentials((c) => (c.email ? c : { ...c, email: session.email }));
    });
    return () => {
      alive = false;
    };
  }, [open]);

  const ready =
    credentials.email.trim() !== "" &&
    credentials.password !== "" &&
    (!needsCode || totpOk(credentials.code));

  /** Entra como quien autoriza y corre la acción con su cliente; nunca lanza. */
  async function authorize<T extends ServiceResult>(
    action: (client: IsolatedClient) => Promise<T>
  ): Promise<AuthorizeOutcome<T>> {
    const outcome = await withAuthorizer(credentials, action);
    setCredentials((c) => ({ ...c, code: "" }));
    if ("failure" in outcome && outcome.failure === "needs_code") setNeedsCode(true);
    return outcome;
  }

  /** El texto de un paso que falló antes de llegar a la base. */
  function failureText(failure: AuthorizeFailure): string {
    return failure === "needs_code" ? tAuth("needs_code") : tStrong(`failure.${failure}`);
  }

  return {
    credentials,
    setCredentials,
    needsCode,
    requestedBy,
    ready,
    authorize,
    failureText,
  };
}
