"use client";

import { useMemo, useState } from "react";
import { useTranslations } from "next-intl";
import type { CartLine } from "@/lib/cart-store";
import { menuSections } from "@/lib/guided-menu-pure";
import type { Category, MenuItem } from "@/lib/types";
import CartSummary from "./CartSummary";
import DishCard from "./DishCard";
import MenuCategories from "./MenuCategories";

/**
 * La carta (6.1, docs/42), como un quiosco: categorías con imagen y platos
 * grandes. En el teléfono y la tableta, las categorías van en una fila que se
 * desliza; en PC, a la izquierda, con el pedido a la derecha. Tocar un plato
 * abre la pantalla del plato. En una reserva grande, los especiales van primero;
 * con cuentas separadas (6.1 B), el pedido de la derecha va por cuenta.
 * `soldOut` (28-oct) marca los platos agotados: lo pasan «Nueva orden» del
 * panel y, desde F-244, la web (`menu_sold_out`), fuera de una reserva.
 * `notOnDay` (D126): el plato no se vende ese día (la web lo apaga, el panel
 * avisa).
 */
export default function StepMenu({
  items,
  cart,
  specialsOpen,
  onOpenDish,
  accounts,
  soldOut,
  notOnDay,
}: {
  items: MenuItem[];
  cart: CartLine[];
  specialsOpen: boolean;
  onOpenDish: (item: MenuItem) => void;
  accounts?: string[];
  soldOut?: (item: MenuItem) => boolean;
  notOnDay?: (item: MenuItem) => "block" | "warn" | undefined;
}) {
  const t = useTranslations("guided.menu");
  const tc = useTranslations("categories");
  const sections = useMemo(
    () => menuSections(items, specialsOpen),
    [items, specialsOpen]
  );
  const [picked, setPicked] = useState<Category | null>(null);
  const active = picked ?? sections[0]?.category ?? null;
  const section = sections.find((s) => s.category === active);

  return (
    <div className="lg:mx-auto lg:grid lg:max-w-7xl lg:grid-cols-[13rem_minmax(0,1fr)_20rem] lg:gap-6 lg:px-8">
      <div className="lg:hidden">
        <MenuCategories
          sections={sections}
          active={active}
          onPick={setPicked}
          layout="row"
        />
      </div>
      <aside className="hidden lg:block">
        <div className="sticky top-24">
          <MenuCategories
            sections={sections}
            active={active}
            onPick={setPicked}
            layout="column"
          />
        </div>
      </aside>

      <section className="min-w-0 px-4 md:px-8 lg:px-0" aria-live="polite">
        {section && (
          <>
            <h2 className="mb-3 font-display text-xl text-ojo-cream sm:text-2xl">
              {tc(section.category)}
            </h2>
            <ul className="grid grid-cols-2 gap-3 md:grid-cols-3 lg:gap-4">
              {section.items.map((item) => (
                <li key={item.id} className="min-w-0">
                  <DishCard
                    item={item}
                    onOpen={() => onOpenDish(item)}
                    soldOut={soldOut?.(item)}
                    notOnDay={notOnDay?.(item)}
                  />
                </li>
              ))}
            </ul>
          </>
        )}
      </section>

      <aside className="hidden lg:block" aria-label={t("summary")}>
        <div className="sticky top-24 rounded-3xl border border-ojo-line bg-ojo-charcoal p-4">
          <h2 className="font-display text-xl text-ojo-cream">{t("summary")}</h2>
          <div className="mt-2 max-h-[60vh] overflow-y-auto">
            <CartSummary cart={cart} accounts={accounts} />
          </div>
        </div>
      </aside>
    </div>
  );
}
