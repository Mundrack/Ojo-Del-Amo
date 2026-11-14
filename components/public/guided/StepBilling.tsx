"use client";

import { useEffect } from "react";
import { useTranslations } from "next-intl";
import { FileText, Receipt } from "lucide-react";
import type { CheckoutForm } from "@/lib/order-payload-pure";
import type { SetCheckoutField } from "@/lib/order-flow/use-checkout-form";
import { isValidRuc, rucPassesCheckDigit } from "@/lib/validation";
import { cn } from "@/lib/utils";
import GuidedField, { FIELD_CLASS } from "./GuidedField";

/** Topes de la base: identificación (13), nombre (120), correo (254) y dirección (300). */
const MAX_ID = 13;
const MAX_NAME = 120;
const MAX_EMAIL = 254;
const MAX_ADDRESS = 300;

/**
 * El comprobante (6.1): consumidor final o factura con datos. Si el pedido
 * pasa del tope de consumidor final (3.3, con Facturación encendida), va
 * directo a los datos con el mensaje del dueño: «Como el monto es de más de
 * $50, necesitamos tus datos para facturar». La base lo vuelve a exigir.
 */
export default function StepBilling({
  form,
  set,
  overCap,
  capText,
}: {
  form: CheckoutForm;
  set: SetCheckoutField;
  overCap: boolean;
  capText: string;
}) {
  const t = useTranslations("guided.billing");
  const tc = useTranslations("checkout");
  const invoice = form.billingType === "factura";

  useEffect(() => {
    if (overCap && !invoice) set("billingType", "factura");
  }, [overCap, invoice, set]);

  const tile = (on: boolean) =>
    cn(
      "flex w-full items-center gap-4 rounded-3xl border p-4 text-left transition active:scale-[0.99]",
      on
        ? "border-ojo-gold bg-ojo-gold/10"
        : "border-ojo-line bg-ojo-charcoal hover:border-ojo-gold/60"
    );
  const rucWarning =
    invoice && isValidRuc(form.billingId) && !rucPassesCheckDigit(form.billingId);
  return (
    <div className="space-y-4">
      {overCap ? (
        <p
          role="status"
          className="rounded-2xl border border-ojo-warn/60 bg-ojo-warn/10 p-4 text-base text-ojo-cream"
        >
          {t("over_cap", { cap: capText })}
        </p>
      ) : (
        <div className="grid gap-3 sm:grid-cols-2">
          <button
            type="button"
            onClick={() => set("billingType", "consumidor_final")}
            aria-pressed={!invoice}
            className={tile(!invoice)}
            data-testid="guided-billing-cf"
          >
            <Receipt className="h-7 w-7 flex-none text-ojo-gold" aria-hidden />
            <span className="min-w-0">
              <span className="block font-semibold text-ojo-cream">
                {t("final_consumer")}
              </span>
              <span className="block text-sm text-ojo-cream/70">
                {t("final_consumer_hint")}
              </span>
            </span>
          </button>
          <button
            type="button"
            onClick={() => set("billingType", "factura")}
            aria-pressed={invoice}
            className={tile(invoice)}
            data-testid="guided-billing-invoice"
          >
            <FileText className="h-7 w-7 flex-none text-ojo-gold" aria-hidden />
            <span className="min-w-0">
              <span className="block font-semibold text-ojo-cream">{t("invoice")}</span>
              <span className="block text-sm text-ojo-cream/70">{t("invoice_hint")}</span>
            </span>
          </button>
        </div>
      )}

      {invoice && (
        <div className="space-y-4">
          <GuidedField
            label={t("id")}
            hint={rucWarning ? tc("billing_id_ruc_check") : undefined}
            field="billing_id"
          >
            <input
              value={form.billingId}
              onChange={(e) => set("billingId", e.target.value)}
              inputMode="numeric"
              maxLength={MAX_ID}
              className={FIELD_CLASS}
              data-testid="guided-billing-id"
            />
          </GuidedField>
          <GuidedField label={t("name")} field="name">
            <input
              value={form.name}
              onChange={(e) => set("name", e.target.value)}
              autoComplete="name"
              maxLength={MAX_NAME}
              className={FIELD_CLASS}
            />
          </GuidedField>
          <GuidedField label={t("email")} field="billing_email">
            <input
              value={form.email}
              onChange={(e) => set("email", e.target.value)}
              type="email"
              inputMode="email"
              autoComplete="email"
              maxLength={MAX_EMAIL}
              className={FIELD_CLASS}
              data-testid="guided-billing-email"
            />
          </GuidedField>
          <GuidedField label={t("address")} field="billing_address">
            <input
              value={form.billingAddr}
              onChange={(e) => set("billingAddr", e.target.value)}
              autoComplete="street-address"
              maxLength={MAX_ADDRESS}
              className={FIELD_CLASS}
              data-testid="guided-billing-address"
            />
          </GuidedField>
        </div>
      )}
      <p className="text-sm text-ojo-cream/70">{t("sri_note")}</p>
    </div>
  );
}
