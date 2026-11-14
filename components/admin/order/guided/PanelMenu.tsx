"use client";

import { useMemo, useState } from "react";
import { useTranslations } from "next-intl";
import { Search } from "lucide-react";
import AccountChips from "@/components/public/guided/AccountChips";
import DishCard from "@/components/public/guided/DishCard";
import { StepMenu } from "@/components/public/guided/lazy-steps";
import type { CartLine } from "@/lib/cart-store";
import { menuSections } from "@/lib/guided-menu-pure";
import { isOnDay, localDateWeekday } from "@/lib/menu-days-pure";
import type { MenuItem } from "@/lib/types";
import { useQuitoWeekday } from "@/lib/use-quito-weekday";

/** Cuántos platos muestra la búsqueda como mucho. */
const MAX_RESULTS = 24;

/**
 * La carta de «Nueva orden» en el panel (6.1, parte C): la misma del pedido
 * guiado (categorías y platos grandes) con el buscador de siempre arriba,
 * que muestra los platos que coinciden. En una reserva con cuentas
 * separadas, «Pidiendo para» elige la cuenta. `soldOut` marca los platos
 * agotados (28-oct; en una reserva no se pasa: su stock se descuenta el día
 * que la cocina la empieza). D126: un plato que no se vende ese día (hoy, o
 * el de la reserva con `reservationAt`) lleva el aviso, pero se puede elegir:
 * el personal registra igual (`create_order` solo frena al público).
 */
export default function PanelMenu({
  items,
  lines,
  specialsOpen,
  accounts,
  active,
  onPickAccount,
  onOpenDish,
  soldOut,
  reservationAt,
}: {
  items: MenuItem[];
  lines: CartLine[];
  specialsOpen: boolean;
  accounts?: string[];
  active: number;
  onPickAccount: (i: number) => void;
  onOpenDish: (item: MenuItem) => void;
  soldOut?: (item: MenuItem) => boolean;
  /** La hora de la reserva (`YYYY-MM-DDTHH:MM`, de Ecuador), si es una reserva. */
  reservationAt?: string;
}) {
  const t = useTranslations("admin.guided_order");
  const today = useQuitoWeekday();
  const day = reservationAt ? localDateWeekday(reservationAt) : today;
  const notOnDay = (item: MenuItem) =>
    day !== null && !isOnDay(item, day) ? ("warn" as const) : undefined;
  const [query, setQuery] = useState("");
  const found = useMemo(() => {
    const q = query.trim().toLocaleLowerCase("es");
    if (!q) return null;
    const offered = menuSections(items, specialsOpen).flatMap((s) => s.items);
    return offered
      .filter((i) => i.name.toLocaleLowerCase("es").includes(q))
      .slice(0, MAX_RESULTS);
  }, [items, query, specialsOpen]);

  return (
    <div className="space-y-4">
      <div className="space-y-3 px-4 md:px-6">
        <label className="relative block">
          <span className="sr-only">{t("search")}</span>
          <Search
            className="absolute left-4 top-1/2 h-4 w-4 -translate-y-1/2 text-ojo-muted"
            aria-hidden
          />
          <input
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder={t("search")}
            className="h-12 w-full rounded-2xl border border-ojo-line bg-transparent pl-11 pr-4 text-base text-ojo-cream focus:border-ojo-gold focus:outline-none"
            data-testid="panel-order-search"
          />
        </label>
        {accounts && (
          <AccountChips names={accounts} active={active} onPick={onPickAccount} />
        )}
      </div>
      {found ? (
        <ul
          className="grid grid-cols-2 gap-3 px-4 md:grid-cols-3 md:px-6"
          data-testid="panel-order-found"
        >
          {found.map((item) => (
            <li key={item.id} className="min-w-0">
              <DishCard
                item={item}
                onOpen={() => onOpenDish(item)}
                soldOut={soldOut?.(item)}
                notOnDay={notOnDay(item)}
              />
            </li>
          ))}
        </ul>
      ) : (
        <StepMenu
          items={items}
          cart={lines}
          specialsOpen={specialsOpen}
          onOpenDish={onOpenDish}
          accounts={accounts}
          soldOut={soldOut}
          notOnDay={notOnDay}
        />
      )}
    </div>
  );
}
