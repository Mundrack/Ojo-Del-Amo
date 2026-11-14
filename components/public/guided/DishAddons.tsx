"use client";

import { useTranslations } from "next-intl";
import { Check, Plus } from "lucide-react";
import { useMoney } from "@/lib/i18n/use-format";
import type { CartAddon } from "@/lib/cart-store";
import type { MenuItem } from "@/lib/types";
import { cn } from "@/lib/utils";

/**
 * «Agrégale» (6.1, docs/42): los productos de Extras y Porciones, en cualquier
 * plato, con su precio de la carta. Uno de cada uno por unidad del plato; la
 * cocina los ve con su plato. El precio lo fija la base.
 */
export default function DishAddons({
  options,
  chosen,
  onToggle,
}: {
  options: MenuItem[];
  chosen: CartAddon[];
  onToggle: (item: MenuItem) => void;
}) {
  const t = useTranslations("guided.dish");
  const money = useMoney();
  if (options.length === 0) return null;
  return (
    <section className="mt-6">
      <h3 className="text-xs font-semibold uppercase tracking-[0.18em] text-ojo-muted">
        {t("addons")}
      </h3>
      <p className="mt-1 text-sm text-ojo-cream/70">{t("addons_hint")}</p>
      <ul className="mt-3 grid grid-cols-1 gap-2 min-[380px]:grid-cols-2">
        {options.map((item) => {
          const on = chosen.some((a) => a.menu_item_id === item.id);
          return (
            <li key={item.id} className="min-w-0">
              <button
                type="button"
                onClick={() => onToggle(item)}
                aria-pressed={on}
                data-testid="guided-addon"
                className={cn(
                  "flex min-h-12 w-full items-center justify-between gap-2 rounded-xl border px-3 text-left text-sm transition active:scale-[0.99]",
                  on
                    ? "border-ojo-gold bg-ojo-gold/10 text-ojo-cream"
                    : "border-ojo-line text-ojo-cream/90 hover:border-ojo-gold/60"
                )}
              >
                <span className="flex min-w-0 items-center gap-1.5">
                  {on ? (
                    <Check className="h-4 w-4 flex-none text-ojo-gold" aria-hidden />
                  ) : (
                    <Plus className="h-4 w-4 flex-none text-ojo-muted" aria-hidden />
                  )}
                  <span className="min-w-0 [overflow-wrap:anywhere]">{item.name}</span>
                </span>
                <span className="flex-none text-xs tabular-nums text-ojo-gold-soft">
                  {money(item.price ?? 0)}
                </span>
              </button>
            </li>
          );
        })}
      </ul>
    </section>
  );
}
