"use client";

import { useTranslations } from "next-intl";
import { AlertTriangle } from "lucide-react";
import { cartTotals, lineUnitPrice, type CartLine } from "@/lib/cart-store";
import { linesByAccount } from "@/lib/guided-reservation-pure";
import { useMoney } from "@/lib/i18n/use-format";
import CartLineModifiers from "@/components/public/order/CartLineModifiers";

/** Lo agregado y las alergias de una línea: «+ Aguacate» y «Alergia: Huevo». */
export function LineExtras({ line }: { line: CartLine }) {
  const t = useTranslations("guided.review");
  const ta = useTranslations("allergens");
  const addons = line.addons ?? [];
  const allergens = line.allergens ?? [];
  return (
    <>
      <CartLineModifiers modifiers={line.modifiers ?? []} />
      {addons.length > 0 && (
        <p className="text-xs text-ojo-gold/80">
          {addons.map((a) => t("addon", { name: a.name })).join(" · ")}
        </p>
      )}
      {allergens.length > 0 && (
        <p className="mt-1 inline-flex items-start gap-1 rounded-full bg-ojo-warn/15 px-2.5 py-1 text-xs text-ojo-warn">
          <AlertTriangle className="mt-px h-3.5 w-3.5 flex-none" aria-hidden />
          <span>
            {t("allergy_line", { allergens: allergens.map((a) => ta(a)).join(", ") })}
          </span>
        </p>
      )}
    </>
  );
}

function SummaryLines({ lines }: { lines: CartLine[] }) {
  const money = useMoney();
  return (
    <ul className="divide-y divide-ojo-line" data-testid="guided-summary">
      {lines.map((line) => (
        <li key={line.id} className="py-3">
          <div className="flex items-start justify-between gap-3">
            <span className="min-w-0 text-sm font-semibold text-ojo-cream [overflow-wrap:anywhere]">
              {line.quantity} × {line.name}
              {line.variant_label ? ` · ${line.variant_label}` : ""}
            </span>
            <span className="flex-none text-sm tabular-nums text-ojo-cream">
              {money(lineUnitPrice(line) * line.quantity)}
            </span>
          </div>
          <LineExtras line={line} />
        </li>
      ))}
    </ul>
  );
}

/**
 * El pedido en corto (6.1): cada línea con su precio, lo cambiado y sus
 * alergias. En una reserva con cuentas separadas (parte B), agrupado por
 * cuenta con su subtotal.
 */
export default function CartSummary({
  cart,
  accounts,
}: {
  cart: CartLine[];
  /** Los nombres de las cuentas, si son separadas. */
  accounts?: string[];
}) {
  const t = useTranslations("guided.review");
  const ta = useTranslations("guided.accounts");
  const money = useMoney();
  if (cart.length === 0) {
    return <p className="text-sm text-ojo-cream/70">{t("summary_empty")}</p>;
  }
  if (!accounts || accounts.length < 2) return <SummaryLines lines={cart} />;
  const groups = linesByAccount(cart, accounts.length);
  return (
    <div className="space-y-3">
      {groups.map((lines, i) => (
        <section key={i} className="min-w-0" data-testid="guided-summary-account">
          <div className="flex items-baseline justify-between gap-3 border-b border-ojo-line pb-1">
            <h4 className="min-w-0 font-semibold text-ojo-gold [overflow-wrap:anywhere]">
              {accounts[i]}
            </h4>
            <span className="flex-none text-sm tabular-nums text-ojo-cream/80">
              {money(cartTotals(lines).total)}
            </span>
          </div>
          {lines.length > 0 ? (
            <SummaryLines lines={lines} />
          ) : (
            <p className="py-2 text-sm text-ojo-cream/70">{ta("empty")}</p>
          )}
        </section>
      ))}
    </div>
  );
}
