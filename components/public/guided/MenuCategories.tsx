"use client";

import { useTranslations } from "next-intl";
import {
  Baby,
  Beer,
  ChefHat,
  CupSoda,
  Flame,
  Martini,
  Salad,
  Sandwich,
  Soup,
  UtensilsCrossed,
  Wine,
  type LucideIcon,
} from "lucide-react";
import type { MenuSection } from "@/lib/guided-menu-pure";
import type { Category } from "@/lib/types";
import { cn } from "@/lib/utils";

/** Un ícono por categoría, mientras no tengan foto propia. */
const ICONS: Partial<Record<Category, LucideIcon>> = {
  especialidades: ChefHat,
  tradicion: Soup,
  parrilla: Flame,
  entradas: UtensilsCrossed,
  hamburguesas_cordero: Sandwich,
  hamburguesas_res: Sandwich,
  hamburguesas_pollo: Sandwich,
  menu_infantil: Baby,
  porciones: Salad,
  bebidas: CupSoda,
  cocteles: Wine,
  cervezas: Beer,
  micheladas: Martini,
};

/**
 * Las categorías de la carta (6.1), como en un quiosco: en el teléfono, una
 * fila que se desliza con imagen y nombre; en PC, una columna a la izquierda.
 */
export default function MenuCategories({
  sections,
  active,
  onPick,
  layout,
}: {
  sections: MenuSection[];
  active: Category | null;
  onPick: (c: Category) => void;
  layout: "row" | "column";
}) {
  const t = useTranslations("categories");
  const tg = useTranslations("guided.menu");
  const row = layout === "row";
  return (
    <nav aria-label={tg("categories")}>
      <ul
        className={cn(
          row
            ? "flex snap-x scroll-px-4 gap-2.5 overflow-x-auto px-4 pb-3 [scrollbar-width:none] md:scroll-px-8 md:px-8"
            : "space-y-1.5"
        )}
      >
        {sections.map(({ category }) => {
          const Icon = ICONS[category] ?? UtensilsCrossed;
          const on = active === category;
          return (
            <li key={category} className={cn(row && "snap-start")}>
              <button
                type="button"
                onClick={() => onPick(category)}
                aria-current={on ? "true" : undefined}
                data-testid={`guided-category-${category}`}
                className={cn(
                  "transition active:scale-95",
                  row
                    ? "flex w-24 flex-col items-center text-center"
                    : "flex w-full items-center gap-3 rounded-2xl p-2 text-left hover:bg-ojo-graphite",
                  !row && on && "bg-ojo-graphite ring-1 ring-ojo-gold"
                )}
              >
                <span
                  className={cn(
                    "grid flex-none place-items-center rounded-2xl border",
                    row ? "h-20 w-24" : "h-11 w-11",
                    on
                      ? "border-ojo-gold bg-ojo-gold/10 text-ojo-gold"
                      : "border-ojo-line bg-ojo-charcoal text-ojo-gold/80"
                  )}
                >
                  <Icon className={row ? "h-8 w-8" : "h-5 w-5"} aria-hidden />
                </span>
                <span
                  className={cn(
                    "min-w-0 leading-tight [overflow-wrap:anywhere]",
                    row ? "mt-1.5 text-xs" : "text-sm",
                    on ? "font-semibold text-ojo-gold" : "text-ojo-cream/80"
                  )}
                >
                  {t(category)}
                </span>
              </button>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}
