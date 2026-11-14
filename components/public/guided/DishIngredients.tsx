"use client";

import { useTranslations } from "next-intl";
import { AlertTriangle, Minus, Plus } from "lucide-react";
import { useMoney } from "@/lib/i18n/use-format";
import {
  componentAbilities,
  modifierCount,
  setExtra,
  toggleAdd,
  toggleRemove,
  type CartModifier,
  type MenuComponent,
} from "@/lib/customization-pure";
import { riskyAllergens } from "@/lib/guided-menu-pure";
import type { Allergen } from "@/lib/types";
import { cn } from "@/lib/utils";

const ROUND =
  "grid h-11 w-11 flex-none place-items-center rounded-xl border border-ojo-line bg-ojo-graphite text-ojo-cream transition active:scale-95 disabled:opacity-30";

/**
 * Los ingredientes del plato (6.2 y H28), por niveles: Sin ← Normal → Extra.
 * «−» baja un nivel (primero los extras, después quita) y «+» sube uno (vuelve
 * a poner lo quitado, después pide extra hasta su tope). Lo que no viene se
 * agrega con su botón. Si la persona marcó una alergia para este plato, el
 * ingrediente que la contiene se resalta (6.5). El precio lo fija la base.
 */
export default function DishIngredients({
  components,
  modifiers,
  onChange,
  marked,
}: {
  components: MenuComponent[];
  modifiers: CartModifier[];
  onChange: (next: CartModifier[]) => void;
  /** Las alergias marcadas para este plato. */
  marked: Allergen[];
}) {
  const t = useTranslations("guided.dish");
  const ta = useTranslations("allergens");
  const money = useMoney();
  if (components.length === 0) return null;

  function down(c: MenuComponent, extras: number) {
    onChange(
      extras > 0 ? setExtra(modifiers, c, extras - 1) : toggleRemove(modifiers, c)
    );
  }
  function up(c: MenuComponent, extras: number, removed: boolean) {
    onChange(removed ? toggleRemove(modifiers, c) : setExtra(modifiers, c, extras + 1));
  }

  return (
    <section className="mt-6">
      <h3 className="text-xs font-semibold uppercase tracking-[0.18em] text-ojo-muted">
        {t("ingredients")}
      </h3>
      <p className="mt-1 text-sm text-ojo-cream/70">{t("ingredients_hint")}</p>
      <ul className="mt-3 space-y-2" data-testid="guided-ingredients">
        {components.map((c) => {
          const can = componentAbilities(c);
          const removed = modifierCount(modifiers, c.id, "remove") > 0;
          const added = modifierCount(modifiers, c.id, "add") > 0;
          const extras = modifierCount(modifiers, c.id, "extra");
          const risky = removed ? [] : riskyAllergens(c, marked);
          const status = removed
            ? t("removed")
            : extras > 0
              ? t("extra_n", { count: extras })
              : can.remove || can.extra
                ? t("normal")
                : t("always");
          const canDown = extras > 0 || (can.remove && !removed);
          const canUp = removed || (can.extra && extras < c.max_extra);
          return (
            <li
              key={c.id}
              data-component={c.name}
              className={cn(
                "flex items-center justify-between gap-3 rounded-2xl border p-3",
                risky.length > 0 ? "border-ojo-warn bg-ojo-warn/10" : "border-ojo-line",
                removed && "opacity-60"
              )}
            >
              <div className="min-w-0 flex-1">
                <p
                  className={cn(
                    "text-base text-ojo-cream [overflow-wrap:anywhere]",
                    removed && "line-through"
                  )}
                >
                  {c.name}
                </p>
                {risky.length > 0 && (
                  <p className="mt-0.5 flex items-start gap-1 text-xs text-ojo-warn">
                    <AlertTriangle className="mt-px h-3.5 w-3.5 flex-none" aria-hidden />
                    <span>
                      {t("risky", { allergens: risky.map((a) => ta(a)).join(", ") })}
                    </span>
                  </p>
                )}
                {c.extra_price > 0 && (can.extra || can.add) && (
                  <p className="text-xs text-ojo-gold-soft">+{money(c.extra_price)}</p>
                )}
              </div>
              {c.default_included ? (
                can.remove || can.extra ? (
                  <div className="flex flex-none items-center gap-1.5">
                    <button
                      type="button"
                      onClick={() => down(c, extras)}
                      disabled={!canDown}
                      aria-label={t("less", { name: c.name })}
                      className={ROUND}
                    >
                      <Minus className="h-5 w-5" aria-hidden />
                    </button>
                    <span className="w-[4.5rem] text-center text-xs text-ojo-muted">
                      {status}
                    </span>
                    <button
                      type="button"
                      onClick={() => up(c, extras, removed)}
                      disabled={!canUp}
                      aria-label={t("more", { name: c.name })}
                      className={ROUND}
                    >
                      <Plus className="h-5 w-5" aria-hidden />
                    </button>
                  </div>
                ) : (
                  <span className="flex-none text-xs text-ojo-muted">{status}</span>
                )
              ) : (
                <button
                  type="button"
                  onClick={() => onChange(toggleAdd(modifiers, c))}
                  aria-pressed={added}
                  className={cn(
                    "min-h-11 flex-none rounded-xl border px-3 text-sm transition active:scale-95",
                    added
                      ? "border-ojo-gold bg-ojo-gold/10 text-ojo-gold"
                      : "border-ojo-line text-ojo-cream"
                  )}
                >
                  {added ? t("added_component") : t("add_component")}
                </button>
              )}
            </li>
          );
        })}
      </ul>
    </section>
  );
}
