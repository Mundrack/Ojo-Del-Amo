"use client";

import { useMemo, useState } from "react";
import { m, AnimatePresence } from "framer-motion";
import { CATEGORY_ORDER, groupByCategory } from "@/lib/menu-catalog";
import type { Category, MenuItem } from "@/lib/types";
import { LEGAL_DRINKING_AGE } from "@/lib/allergens";
import { useMoney, useQuantity } from "@/lib/i18n/use-format";
import Link from "next/link";
import { Search } from "lucide-react";
import { useLocale, useTranslations } from "next-intl";
import { isOnDay, sortedWeekdays } from "@/lib/menu-days-pure";
import { useQuitoWeekday } from "@/lib/use-quito-weekday";
import { formatWeekdayList } from "@/lib/utils";
import MenuItemImage from "./MenuItemImage";

export default function MenuBrowser({ items }: { items: MenuItem[] }) {
  const t = useTranslations("menu");
  const tc = useTranslations("categories");
  const [query, setQuery] = useState("");
  const [active, setActive] = useState<Category | "todos">("todos");

  const filtered = useMemo(() => {
    let arr = items;
    if (active !== "todos") arr = arr.filter((i) => i.category === active);
    if (query.trim()) {
      const q = query.toLowerCase();
      arr = arr.filter(
        (i) =>
          i.name.toLowerCase().includes(q) ||
          (i.description ?? "").toLowerCase().includes(q)
      );
    }
    return arr;
  }, [items, query, active]);

  const grouped = useMemo(() => groupByCategory(filtered), [filtered]);
  const categories = CATEGORY_ORDER.filter((c) => items.some((i) => i.category === c));

  return (
    <>
      {/* Buscador */}
      <div className="mx-auto max-w-3xl px-4 md:px-8 mt-10 md:mt-12">
        <div className="relative">
          <Search
            aria-hidden
            className="absolute left-5 top-1/2 -translate-y-1/2 w-4 h-4 text-ojo-muted"
          />
          {/* B6.8 (i18n-a11y-perf-15): un buscador con nombre, no solo un placeholder. */}
          <input
            type="search"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            aria-label={t("search_placeholder")}
            placeholder={t("search_placeholder")}
            className="w-full h-14 pl-12 pr-5 rounded-full glass text-ojo-cream placeholder:text-ojo-muted text-ellipsis placeholder:text-ellipsis focus:outline-none focus:border-ojo-gold transition-colors text-base"
          />
        </div>
      </div>

      {/* Chips categorías — scroll horizontal fluido en móvil */}
      <div className="sticky top-14 md:top-20 z-30 mt-6 md:mt-8 backdrop-blur-xl bg-ojo-black/80 border-y border-ojo-line/60">
        <div className="mx-auto max-w-7xl px-4 md:px-8 py-3 relative">
          <div className="flex gap-2 overflow-x-auto no-scrollbar snap-x snap-mandatory">
            <Chip active={active === "todos"} onClick={() => setActive("todos")}>
              {t("all")}
            </Chip>
            {categories.map((c) => (
              <Chip key={c} active={active === c} onClick={() => setActive(c)}>
                {tc(c)}
              </Chip>
            ))}
          </div>
          <div className="md:hidden pointer-events-none absolute right-0 top-0 bottom-0 w-8 bg-gradient-to-l from-ojo-black to-transparent" />
        </div>
      </div>

      {/* Contenido */}
      <div className="mx-auto max-w-7xl px-4 md:px-8 py-12 md:py-16 space-y-16 md:space-y-24">
        <AnimatePresence mode="wait">
          {grouped.size === 0 && (
            <m.p
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              className="text-center text-ojo-muted py-24"
            >
              {t("no_results", { query })}
            </m.p>
          )}
        </AnimatePresence>

        {Array.from(grouped.entries()).map(([cat, list]) => (
          <section key={cat}>
            <div className="flex items-baseline justify-between mb-6 md:mb-8">
              <h2 className="font-display text-2xl md:text-5xl text-ojo-cream">
                {tc(cat as Category)}
              </h2>
              <span className="text-[10px] md:text-xs tracking-[0.3em] uppercase text-ojo-muted">
                {t("items_count", { count: list.length })}
              </span>
            </div>
            <div className="grid gap-4 grid-cols-2 md:grid-cols-3 xl:grid-cols-4">
              {list.map((item, i) => (
                <MenuCard key={item.id} item={item} index={i} />
              ))}
            </div>
          </section>
        ))}
      </div>
    </>
  );
}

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
      className={`flex-none snap-start px-4 py-2 rounded-full text-xs md:text-sm border transition-all whitespace-nowrap ${
        active
          ? "bg-ojo-gold text-ojo-black border-ojo-gold"
          : "border-ojo-line text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold"
      }`}
    >
      {children}
    </button>
  );
}

function MenuCard({ item, index }: { item: MenuItem; index: number }) {
  const t = useTranslations("menu");
  const ta = useTranslations("allergens");
  const money = useMoney();
  const quantity = useQuantity();
  const locale = useLocale();
  // D126: un plato de ciertos días dice cuáles y, si hoy no es uno, que no
  // está hoy (en el navegador: la carta viene en caché).
  const today = useQuitoWeekday();
  const days = sortedWeekdays(item);
  const daysText = days.length > 0 ? formatWeekdayList(days, locale) : null;
  return (
    <m.article
      initial={{ opacity: 0, y: 20 }}
      whileInView={{ opacity: 1, y: 0 }}
      viewport={{ once: true, margin: "-40px" }}
      transition={{ duration: 0.5, delay: Math.min(index * 0.03, 0.3) }}
      className="card-elevated rounded-3xl overflow-hidden flex flex-col hover:border-ojo-gold/50 transition-all group"
    >
      <MenuItemImage url={item.image_url} alt={item.name} ratio="4/3" />
      <div className="p-4 md:p-6 flex flex-col flex-1">
        <div className="flex items-start justify-between gap-3">
          <div className="flex-1 min-w-0">
            <h3 className="font-display text-base md:text-2xl text-ojo-cream leading-tight">
              {item.name}
            </h3>
            {item.weight_grams && (
              <p className="mt-1 text-[10px] tracking-[0.3em] text-ojo-muted">
                {quantity(item.weight_grams, "g")}
              </p>
            )}
          </div>
          {item.price !== null && item.price !== undefined && (
            <p className="font-display text-base md:text-xl gradient-text-gold flex-none">
              {money(item.price)}
            </p>
          )}
        </div>

        {item.description && (
          <p className="mt-3 text-xs md:text-sm text-ojo-cream/70 leading-relaxed line-clamp-3">
            {item.description}
          </p>
        )}

        {item.variants && item.variants.length > 0 && (
          <div className="mt-4 flex flex-wrap gap-1.5">
            {item.variants.map((v) => (
              <span
                key={v.key}
                className="text-[10px] md:text-xs px-2.5 py-1 rounded-full border border-ojo-line text-ojo-cream/80"
              >
                {v.label} · {money(v.price)}
              </span>
            ))}
          </div>
        )}

        {item.combo_extra_price && (
          <p className="mt-2 text-[10px] md:text-xs text-ojo-gold-soft">
            {t("combo", {
              description: item.combo_description ?? "",
              price: money(item.combo_extra_price),
            })}
          </p>
        )}

        {((item.allergens && item.allergens.length > 0) || item.is_alcohol) && (
          <ul className="mt-2 flex flex-wrap gap-1" aria-label={t("notices")}>
            {item.is_alcohol && (
              <li className="text-[10px] px-2 py-0.5 rounded-full border border-ojo-gold/50 text-ojo-gold">
                +{LEGAL_DRINKING_AGE}
              </li>
            )}
            {(item.allergens ?? []).map((a) => (
              <li
                key={a}
                className="text-[10px] px-2 py-0.5 rounded-full border border-ojo-ember/40 text-ojo-ember/90"
              >
                {ta(a)}
              </li>
            ))}
          </ul>
        )}

        {item.availability_note && (
          <p className="mt-2 text-[10px] md:text-xs text-ojo-ember/90">
            {item.availability_note}
          </p>
        )}

        {daysText && (
          <p
            className="mt-2 text-[10px] md:text-xs text-ojo-ember/90"
            data-testid="menu-item-days"
          >
            {today !== null && !isOnDay(item, today)
              ? t("not_today", { days: daysText })
              : t("only_days", { days: daysText })}
          </p>
        )}

        {/* Hallazgo 95: el espacio que sobra en la fila va aquí, no en la
            descripción (estirada, pintaba líneas debajo de los «…»). */}
        <div aria-hidden className="flex-1" />
        <Link
          href={`/pedido?item=${encodeURIComponent(item.name)}`}
          className="mt-4 inline-flex items-center justify-center rounded-full border border-ojo-line group-hover:border-ojo-gold group-hover:bg-ojo-gold/10 text-ojo-cream group-hover:text-ojo-gold text-xs md:text-sm py-2 md:py-2.5 transition-all"
        >
          {t("order")}
        </Link>
      </div>
    </m.article>
  );
}
