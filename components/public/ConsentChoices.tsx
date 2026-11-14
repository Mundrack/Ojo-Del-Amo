"use client";

import { useTranslations } from "next-intl";
import {
  CONSENT_PURPOSES,
  type ConsentPurpose,
  type ConsentState,
} from "@/lib/loyalty-pure";

/**
 * Las dos casillas opcionales de clientes frecuentes (H16): separadas, sin
 * marcar por defecto y cada una con su explicación. Solo presenta: quien la
 * usa decide qué hacer con el cambio (registro o `set_my_consent`).
 */
export default function ConsentChoices({
  value,
  onChange,
  disabled = false,
  canGrant = true,
}: {
  value: ConsentState;
  onChange: (purpose: ConsentPurpose, granted: boolean) => void;
  disabled?: boolean;
  /** Con el módulo apagado solo se puede retirar lo que ya se dio. */
  canGrant?: boolean;
}) {
  const t = useTranslations("loyalty");
  return (
    <fieldset className="space-y-2.5" data-testid="loyalty-consents">
      <legend className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5">
        {t("legend")}
      </legend>
      {CONSENT_PURPOSES.map((purpose) => (
        <label
          key={purpose}
          className="flex items-start gap-2.5 text-xs text-ojo-cream/75 cursor-pointer"
        >
          <input
            type="checkbox"
            checked={value[purpose]}
            disabled={disabled || (!canGrant && !value[purpose])}
            onChange={(e) => onChange(purpose, e.target.checked)}
            className="mt-0.5 accent-ojo-gold w-4 h-4 flex-none"
            data-testid={`consent-${purpose}`}
          />
          <span>
            <span className="text-ojo-cream">{t(`${purpose}.label`)}</span>
            <span className="block text-ojo-cream/65">{t(`${purpose}.hint`)}</span>
          </span>
        </label>
      ))}
      <p className="text-[11px] text-ojo-cream/65">{t("withdraw_hint")}</p>
    </fieldset>
  );
}
