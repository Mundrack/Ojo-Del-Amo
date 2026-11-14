"use client";

import { useTranslations } from "next-intl";
import { Receipt } from "lucide-react";

/**
 * El comprobante de una reserva con cuentas separadas (6.1, parte B): cada
 * cuenta tiene su factura y la da al pagar en el local (consumidor final o
 * con datos; si su cuenta pasa del tope, con datos sí o sí). Aquí solo se
 * explica: no se pide nada.
 */
export default function BillingAccountsNote({
  names,
  capText,
}: {
  names: string[];
  capText: string;
}) {
  const t = useTranslations("guided.billing_accounts");
  return (
    <div className="space-y-4" data-testid="guided-billing-accounts">
      <p className="rounded-2xl border border-ojo-line bg-ojo-charcoal p-4 text-base text-ojo-cream">
        {t("title")}
      </p>
      <ul className="grid gap-3 sm:grid-cols-2">
        {names.map((name, i) => (
          <li
            key={i}
            className="flex min-w-0 items-center gap-3 rounded-3xl border border-ojo-line p-4"
          >
            <Receipt className="h-6 w-6 flex-none text-ojo-gold" aria-hidden />
            <span className="min-w-0">
              <span className="block font-semibold text-ojo-cream [overflow-wrap:anywhere]">
                {name}
              </span>
              <span className="block text-sm text-ojo-cream/70">{t("card")}</span>
            </span>
          </li>
        ))}
      </ul>
      <p className="text-sm text-ojo-cream/70">
        {t("hint")}
        {capText ? ` ${t("hint_cap", { cap: capText })}` : ""}
      </p>
    </div>
  );
}
