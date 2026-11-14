"use client";

import { useTranslations } from "next-intl";
import { Store } from "lucide-react";
import type { CheckoutForm } from "@/lib/order-payload-pure";
import type { SetCheckoutField } from "@/lib/order-flow/use-checkout-form";
import ContactFields from "./ContactFields";

/**
 * Paso del retiro (6.1): dónde se retira y a nombre de quién. Con varios
 * locales, `BranchPicker` va encima para elegir dónde.
 */
export default function StepPickup({
  form,
  setField,
}: {
  form: CheckoutForm;
  setField: SetCheckoutField;
}) {
  const t = useTranslations("guided.pickup");
  return (
    <div className="space-y-5">
      <div className="flex items-center gap-4 rounded-3xl border border-ojo-gold/50 bg-ojo-gold/5 p-4">
        <span className="grid h-12 w-12 flex-none place-items-center rounded-2xl bg-ojo-gold/10 text-ojo-gold">
          <Store className="h-6 w-6" aria-hidden />
        </span>
        <span className="min-w-0">
          <span className="block font-semibold text-ojo-cream">{t("where")}</span>
          <span className="block text-sm text-ojo-cream/70">{t("hint")}</span>
        </span>
      </div>
      <ContactFields form={form} set={setField} />
    </div>
  );
}
