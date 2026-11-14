"use client";

import { useCallback, useEffect, useState } from "react";
import { PRIVACY_VERSION } from "@/lib/legal";
import { useRememberedConsent } from "@/lib/legal-consent";
import { consentNeed } from "@/lib/legal-consent-pure";
import { EMPTY_CHECKOUT_FORM, type CheckoutForm } from "@/lib/order-payload-pure";
import { sessionProfile } from "@/lib/services/orders";

/**
 * Datos del checkout (H13a): los campos, el tipo de comprobante y el
 * consentimiento. Al abrir, si hay sesión, rellena lo que ya se sabe del
 * perfil sin pisar lo escrito. Si la cuenta ya aceptó la versión vigente de
 * la política no se vuelve a pedir; desde 6.6 (B6.2) tampoco a quien pidió
 * sin cuenta desde este teléfono y aceptó la vigente (`lib/legal-consent.ts`).
 * Si no, casilla sin marcar; `consent` dice qué muestra «Confirmar».
 */
export function useCheckoutForm(open: boolean) {
  const [form, setForm] = useState<CheckoutForm>(EMPTY_CHECKOUT_FORM);
  const [userId, setUserId] = useState<string | null>(null);
  const [profileConsent, setProfileConsent] = useState<string | null>(null);
  const [profileConsentAt, setProfileConsentAt] = useState<string | null>(null);
  const remembered = useRememberedConsent();

  const set = useCallback(
    <K extends keyof CheckoutForm>(key: K, value: CheckoutForm[K]) =>
      setForm((f) => ({ ...f, [key]: value })),
    []
  );

  useEffect(() => {
    if (!open) return;
    let cancelled = false;
    sessionProfile().then((profile) => {
      if (!profile || cancelled) return;
      setUserId(profile.userId);
      setProfileConsent(profile.consentVersion);
      setProfileConsentAt(profile.consentAt);
      setForm((f) => ({
        ...f,
        name: f.name || profile.fullName || "",
        phone: f.phone || profile.phone || "",
        billingId: f.billingId || profile.cedula || "",
        email: f.email || profile.email || "",
      }));
    });
    return () => {
      cancelled = true;
    };
  }, [open]);

  const consent = consentNeed({
    current: PRIVACY_VERSION,
    signedIn: userId !== null,
    profileVersion: profileConsent,
    profileAt: profileConsentAt,
    remembered,
  });
  return {
    form,
    set,
    userId,
    needsConsent: consent.kind === "ask",
    consent,
  };
}

export type SetCheckoutField = ReturnType<typeof useCheckoutForm>["set"];
