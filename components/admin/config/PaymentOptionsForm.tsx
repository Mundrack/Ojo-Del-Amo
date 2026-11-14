"use client";

import { useId, useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import { toast } from "sonner";
import { PAYMENT_OPTION_KEYS, parsePaymentOptions } from "@/lib/payment-options-pure";
import { failureMessage, updatePaymentOptions } from "@/lib/services/settings";
import type { PaymentOptions } from "@/lib/types";

type OptionKey = keyof PaymentOptions;

/**
 * Configuración → Pagos, «Formas de pago en la web» (1.7): tarjeta en el
 * local, efectivo al retirar y efectivo contra entrega. Cada interruptor se
 * guarda al instante con `update_payment_options` (solo el dueño, con la
 * cuenta ya guardada); si la base lo rechaza se muestra su mensaje tal cual.
 * La transferencia y el efectivo en la mesa no tienen interruptor.
 */
export default function PaymentOptionsForm({
  initial,
  configured,
}: {
  initial: PaymentOptions;
  /** Sin la cuenta guardada la base responde `not_configured`: se avisa antes. */
  configured: boolean;
}) {
  const t = useTranslations("admin.config.payments.options");
  const router = useRouter();
  // Ids del nombre y de la ayuda de cada interruptor: el lector de pantalla
  // anuncia «Tarjeta en el local, interruptor, encendido» y no solo «Encendido».
  const baseId = useId();
  const [values, setValues] = useState(initial);
  const [busy, setBusy] = useState<OptionKey | null>(null);

  async function toggle(key: OptionKey) {
    const next = !values[key];
    setBusy(key);
    const res = await updatePaymentOptions({ [key]: next });
    setBusy(null);
    const failure = failureMessage(res);
    if (failure) return toast.error(failure);
    setValues((v) => parsePaymentOptions(res.result) ?? { ...v, [key]: next });
    toast.success(t(next ? "enabled" : "disabled", { option: t(`keys.${key}`) }));
    router.refresh();
  }

  return (
    <section className="card-elevated rounded-3xl p-5 md:p-6 space-y-4 mt-6">
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("hint")}</p>
        {!configured && (
          <p className="mt-2 text-xs text-ojo-warn" role="status">
            {t("need_account")}
          </p>
        )}
      </div>
      <ul className="divide-y divide-ojo-line/60">
        {PAYMENT_OPTION_KEYS.map((key) => (
          <li key={key} className="flex items-center justify-between gap-4 py-3">
            <div className="min-w-0">
              <p id={`${baseId}-${key}-name`} className="text-sm text-ojo-cream">
                {t(`keys.${key}`)}
              </p>
              <p id={`${baseId}-${key}-about`} className="text-xs text-ojo-muted">
                {t(`about.${key}`)}
              </p>
            </div>
            <label className="inline-flex items-center gap-2 text-xs text-ojo-cream/70 cursor-pointer">
              {busy === key && <Loader2 className="w-4 h-4 animate-spin" aria-hidden />}
              <input
                type="checkbox"
                role="switch"
                aria-labelledby={`${baseId}-${key}-name`}
                aria-describedby={`${baseId}-${key}-about`}
                checked={values[key] === true}
                disabled={!configured || busy !== null}
                onChange={() => toggle(key)}
                data-testid={`payment-option-${key}`}
                className="accent-ojo-gold w-4 h-4"
              />
              {/* El estado ya lo dice el interruptor: el texto es solo visual. */}
              <span aria-hidden>{values[key] === true ? t("on") : t("off")}</span>
            </label>
          </li>
        ))}
      </ul>
    </section>
  );
}
