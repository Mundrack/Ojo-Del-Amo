"use client";

import { useId } from "react";
import Link from "next/link";
import { useTranslations } from "next-intl";
import { useDate } from "@/lib/i18n/use-format";
import { PRIVACY_VERSION } from "@/lib/legal";
import { changelogKey, type ConsentNeed } from "@/lib/legal-consent-pure";
import type { CheckoutForm } from "@/lib/order-payload-pure";
import type { SetCheckoutField } from "@/lib/order-flow/use-checkout-form";
import { useGuidedFieldError } from "./field-error";

const LINK = "text-ojo-gold underline";

/**
 * 6.6 (B6.2): los términos al confirmar. Si ya se aceptó la versión vigente
 * (con la cuenta o, sin cuenta, en este teléfono), una línea que lo dice; si
 * no, la casilla. Si había aceptado una versión anterior, avisa que cambió y
 * enlaza «Qué cambió»: la lista de `legal.changelog.<versión>` (el contenido
 * llega con 9.1) o, mientras no exista, los términos completos.
 */
export default function ConsentBlock({
  consent,
  form,
  setField,
}: {
  consent: ConsentNeed;
  form: CheckoutForm;
  setField: SetCheckoutField;
}) {
  const t = useTranslations("guided.confirm");
  const tc = useTranslations("checkout");
  const tl = useTranslations("legal");
  const date = useDate();
  // B6.8: «Acepta los términos» se marca en la casilla, con el foco ahí.
  const errorId = useId();
  const { message, clear } = useGuidedFieldError("consent");

  if (consent.kind === "accepted") {
    return (
      <p className="text-xs text-ojo-cream/70" data-testid="consent-accepted">
        {consent.at
          ? t("consent_accepted", { version: consent.version, date: date(consent.at) })
          : t("consent_accepted_undated", { version: consent.version })}{" "}
        <Link href="/terminos" target="_blank" className={LINK}>
          {t("consent_terms_link")}
        </Link>
      </p>
    );
  }

  const changesKey = `changelog.${changelogKey(PRIVACY_VERSION)}`;
  const changes =
    consent.previous && tl.has(changesKey) ? (tl.raw(changesKey) as string[]) : null;
  return (
    <div className="space-y-2">
      {consent.previous && (
        <div
          className="rounded-2xl border border-ojo-gold/40 bg-ojo-gold/5 p-3 text-xs text-ojo-cream/80"
          data-testid="consent-changed"
        >
          <p>{t("consent_changed", { version: consent.previous })}</p>
          {changes ? (
            <details className="mt-1">
              <summary className={`cursor-pointer ${LINK}`}>
                {t("consent_what_changed")}
              </summary>
              <ul className="mt-1 list-disc space-y-0.5 pl-5">
                {changes.map((change) => (
                  <li key={change}>{change}</li>
                ))}
              </ul>
            </details>
          ) : (
            <Link href="/terminos" target="_blank" className={LINK}>
              {t("consent_what_changed")}
            </Link>
          )}
        </div>
      )}
      <label className="flex items-start gap-3 text-sm text-ojo-cream/80">
        <input
          type="checkbox"
          checked={form.consentChecked}
          onChange={(e) => {
            setField("consentChecked", e.target.checked);
            if (message) clear();
          }}
          aria-invalid={message ? true : undefined}
          aria-describedby={message ? errorId : undefined}
          className="mt-0.5 h-5 w-5 flex-none accent-ojo-gold"
          data-testid="consent-checkbox"
        />
        <span>
          {tc.rich("consent_text", {
            privacy: (chunks) => (
              <Link href="/privacidad" target="_blank" className={LINK}>
                {chunks}
              </Link>
            ),
            terms: (chunks) => (
              <Link href="/terminos" target="_blank" className={LINK}>
                {chunks}
              </Link>
            ),
          })}
        </span>
      </label>
      {message && (
        <p
          id={errorId}
          className="text-xs text-ojo-danger"
          data-testid="guided-field-error"
        >
          {message}
        </p>
      )}
    </div>
  );
}
