"use client";

import { useTranslations } from "next-intl";
import { UtensilsCrossed } from "lucide-react";
import { fromPrice, hasPriceRange } from "@/lib/guided-menu-pure";
import { useMoney } from "@/lib/i18n/use-format";
import type { MenuItem } from "@/lib/types";
import MenuItemImage from "@/components/public/MenuItemImage";

const CARD =
  "relative flex h-full w-full min-w-0 flex-col overflow-hidden rounded-3xl border border-ojo-line bg-ojo-charcoal text-left transition hover:border-ojo-gold/60 active:scale-[0.99]";
/** Agotado (28-oct): la tarjeta queda apagada y sin abrir el plato. */
const CARD_SOLD_OUT =
  "relative flex h-full w-full min-w-0 flex-col overflow-hidden rounded-3xl border border-ojo-line bg-ojo-charcoal text-left opacity-60 cursor-not-allowed";

/** D126: la etiqueta de arriba de la foto (agotado o fuera de su día). */
const BADGE =
  "absolute left-2 top-2 z-10 rounded-full border bg-ojo-black/85 px-2.5 py-1 text-xs font-semibold uppercase tracking-[0.12em]";

/**
 * Un plato en la carta (6.1): la foto grande, el nombre y el precio («desde»
 * si sus opciones cuestan distinto). `soldOut` (28-oct; lo pasan «Nueva orden»
 * del panel con las porciones y, desde F-244, la web con el sí o no de la
 * base) le pone «Agotado» y la desactiva; sin él, la tarjeta es la de siempre.
 * `notOnDay` (D126): el plato no se vende ese día; la web lo apaga
 * («No disponible hoy», `block`) y el panel solo avisa (`warn`).
 */
export default function DishCard({
  item,
  onOpen,
  soldOut,
  notOnDay,
}: {
  item: MenuItem;
  onOpen: () => void;
  soldOut?: boolean;
  notOnDay?: "block" | "warn";
}) {
  const t = useTranslations("guided.menu");
  const td = useTranslations("guided.dish");
  const money = useMoney();
  const price = money(fromPrice(item));
  const off = soldOut || notOnDay === "block";
  return (
    <button
      type="button"
      onClick={onOpen}
      disabled={off || undefined}
      data-testid="guided-dish-card"
      className={off ? CARD_SOLD_OUT : CARD}
    >
      {notOnDay && (
        <span
          className={`${BADGE} ${notOnDay === "block" ? "border-ojo-ember/60 text-ojo-ember" : "border-ojo-warn/60 text-ojo-warn"}`}
          data-testid="guided-dish-not-today"
        >
          {td(notOnDay === "block" ? "not_today" : "not_today_staff")}
        </span>
      )}
      {soldOut && !notOnDay && (
        <span
          className="absolute left-2 top-2 z-10 rounded-full border border-ojo-ember/60 bg-ojo-black/85 px-2.5 py-1 text-xs font-semibold uppercase tracking-[0.12em] text-ojo-ember"
          data-testid="guided-dish-sold-out"
        >
          {td("sold_out")}
        </span>
      )}
      {item.image_url ? (
        <MenuItemImage url={item.image_url} alt={item.name} ratio="4/3" />
      ) : (
        <span className="grid aspect-[4/3] w-full place-items-center bg-[radial-gradient(circle_at_50%_60%,rgba(201,162,75,0.18),transparent_70%)] text-ojo-gold/70">
          <UtensilsCrossed className="h-10 w-10" aria-hidden />
        </span>
      )}
      <span className="flex flex-1 flex-col p-3 sm:p-4">
        <span className="text-base font-semibold leading-snug text-ojo-cream [overflow-wrap:anywhere]">
          {item.name}
        </span>
        <span className="mt-auto pt-2 text-base font-semibold tabular-nums text-ojo-gold">
          {hasPriceRange(item) ? t("from", { price }) : price}
        </span>
      </span>
    </button>
  );
}
