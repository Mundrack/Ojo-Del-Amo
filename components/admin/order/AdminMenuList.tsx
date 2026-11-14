"use client";

import { useMemo, useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { Search } from "lucide-react";
import { CATEGORY_LABELS, CATEGORY_ORDER } from "@/lib/menu-catalog";
import type { MenuItem } from "@/lib/types";
import { cn, formatMoney } from "@/lib/utils";

const ALL = "todos";

function Chip({
  active,
  onClick,
  children,
}: {
  active: boolean;
  onClick: () => void;
  children: React.ReactNode;
}) {
  return (
    <button
      onClick={onClick}
      aria-pressed={active}
      className={cn(
        "flex-none snap-start px-3 py-1.5 rounded-full text-xs border transition-all whitespace-nowrap",
        active
          ? "bg-ojo-gold text-ojo-black border-ojo-gold"
          : "border-ojo-line text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold"
      )}
    >
      {children}
    </button>
  );
}

/** La carta dentro del modal del panel: buscador, categorías y lista compacta. */
export default function AdminMenuList({
  items,
  onAdd,
}: {
  items: MenuItem[];
  onAdd: (item: MenuItem) => void;
}) {
  const t = useTranslations("admin.orders.menu_list");
  const locale = useLocale();
  const tc = useTranslations("categories");
  const [query, setQuery] = useState("");
  const [activeCat, setActiveCat] = useState<string>(ALL);
  const filtered = useMemo(() => {
    let arr = items;
    if (activeCat !== ALL) arr = arr.filter((i) => i.category === activeCat);
    if (query.trim()) {
      const q = query.toLowerCase();
      arr = arr.filter((i) => i.name.toLowerCase().includes(q));
    }
    return arr;
  }, [items, activeCat, query]);
  const categories = CATEGORY_ORDER.filter((c) => items.some((i) => i.category === c));
  return (
    <>
      <div className="mt-4 relative">
        <Search className="absolute left-4 top-1/2 -translate-y-1/2 w-4 h-4 text-ojo-muted" />
        <input
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          placeholder={t("search")}
          className="w-full h-11 pl-11 pr-4 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold"
        />
      </div>
      <div className="mt-3 flex gap-2 overflow-x-auto no-scrollbar snap-x snap-mandatory">
        <Chip active={activeCat === ALL} onClick={() => setActiveCat(ALL)}>
          {t("all")}
        </Chip>
        {categories.map((c) => (
          <Chip key={c} active={activeCat === c} onClick={() => setActiveCat(c)}>
            {tc.has(c) ? tc(c) : CATEGORY_LABELS[c]}
          </Chip>
        ))}
      </div>
      <div className="mt-4 grid grid-cols-1 gap-2">
        {filtered.map((it) => {
          const min =
            it.variants && it.variants.length > 0
              ? Math.min(...it.variants.map((v) => v.price))
              : (it.price ?? 0);
          return (
            <button
              key={it.id}
              onClick={() => onAdd(it)}
              className="text-left p-3 rounded-xl border border-ojo-line hover:border-ojo-gold/50 transition-all flex justify-between items-center"
            >
              <span className="text-sm text-ojo-cream truncate">{it.name}</span>
              <span className="text-xs text-ojo-gold-soft flex-none">
                {formatMoney(min, locale)}
              </span>
            </button>
          );
        })}
      </div>
    </>
  );
}
