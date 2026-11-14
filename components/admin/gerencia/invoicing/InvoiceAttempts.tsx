"use client";

import { useLocale, useTranslations } from "next-intl";
import { invoiceMoment, type InvoiceAttempt } from "@/lib/invoicing-pure";

/**
 * Los últimos intentos de una factura con el SRI (3.2): qué servicio, qué
 * respondió y quién lo despertó (el cobro, el reloj, una persona o un
 * reintento). Plegado: se abre sin JavaScript.
 */
export default function InvoiceAttempts({ attempts }: { attempts: InvoiceAttempt[] }) {
  const t = useTranslations("admin.invoicing.attempts");
  const locale = useLocale();
  if (attempts.length === 0) return null;
  return (
    <details
      className="basis-full text-xs text-ojo-cream/65"
      data-testid="invoice-attempts"
    >
      <summary className="cursor-pointer select-none hover:text-ojo-gold">
        {t("title", { count: attempts.length })}
      </summary>
      <ol className="mt-1 space-y-0.5 pl-4 list-disc">
        {attempts.map((a) => (
          <li key={`${a.at}-${a.service}`} className="tabular-nums">
            {invoiceMoment(a.at, locale)} ·{" "}
            {t.has(`services.${a.service}`) ? t(`services.${a.service}`) : a.service} ·{" "}
            {a.outcome}
            {a.origin && t.has(`origins.${a.origin}`) && ` · ${t(`origins.${a.origin}`)}`}
          </li>
        ))}
      </ol>
    </details>
  );
}
