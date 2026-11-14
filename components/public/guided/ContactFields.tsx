"use client";

import { useTranslations } from "next-intl";
import type { CheckoutForm } from "@/lib/order-payload-pure";
import type { SetCheckoutField } from "@/lib/order-flow/use-checkout-form";
import { PHONE_MAX_LENGTH } from "@/lib/validation";
import GuidedField, { FIELD_CLASS } from "./GuidedField";

/** Tope de la base (`create_order`) para el nombre; el del teléfono es `PHONE_MAX_LENGTH`. */
const MAX_NAME = 120;

/** Nombre y teléfono de quien pide (6.1); en una cuenta, ya vienen del perfil. */
export default function ContactFields({
  form,
  set,
}: {
  form: CheckoutForm;
  set: SetCheckoutField;
}) {
  const t = useTranslations("guided.contact");
  return (
    <div className="space-y-4">
      <GuidedField label={t("name")} field="name">
        <input
          value={form.name}
          onChange={(e) => set("name", e.target.value)}
          autoComplete="name"
          maxLength={MAX_NAME}
          className={FIELD_CLASS}
          placeholder={t("name_placeholder")}
          data-testid="guided-name"
        />
      </GuidedField>
      <GuidedField label={t("phone")} hint={t("phone_hint")} field="phone">
        <input
          value={form.phone}
          onChange={(e) => set("phone", e.target.value)}
          inputMode="tel"
          autoComplete="tel"
          maxLength={PHONE_MAX_LENGTH}
          className={FIELD_CLASS}
          placeholder={t("phone_placeholder")}
          data-testid="guided-phone"
        />
      </GuidedField>
    </div>
  );
}
