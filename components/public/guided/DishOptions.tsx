"use client";

import { useTranslations } from "next-intl";
import { AlertTriangle, Check } from "lucide-react";
import { LEGAL_DRINKING_AGE } from "@/lib/allergens";
import { useMoney } from "@/lib/i18n/use-format";
import type { Allergen, MenuItem, MenuVariant } from "@/lib/types";
import { cn } from "@/lib/utils";

/**
 * Lo de arriba de la pantalla del plato (6.2): «Contiene…» (los alérgenos que
 * quedan con los cambios, H28), la mayoría de edad de las bebidas con
 * alcohol, el tamaño (variantes) y el combo. `variantSoldOut` (28-oct; el
 * panel y, desde F-244, la web cuando el plato entero está agotado) apaga la
 * variante agotada y dice «Agotada».
 */
export default function DishOptions({
  item,
  contains,
  variant,
  onVariant,
  combo,
  onCombo,
  adultConfirmed,
  onAdult,
  variantSoldOut,
}: {
  item: MenuItem;
  contains: Allergen[];
  variant: MenuVariant | null;
  onVariant: (v: MenuVariant) => void;
  combo: boolean;
  onCombo: (v: boolean) => void;
  adultConfirmed: boolean;
  onAdult: (v: boolean) => void;
  variantSoldOut?: (key: string) => boolean;
}) {
  const t = useTranslations("guided.dish");
  const tp = useTranslations("picker");
  const ta = useTranslations("allergens");
  const money = useMoney();
  const variants = item.variants ?? [];
  const heading = "text-xs font-semibold uppercase tracking-[0.18em] text-ojo-muted";
  return (
    <>
      {contains.length > 0 && (
        <div className="mt-4">
          <p className={heading}>{t("contains")}</p>
          <ul className="mt-2 flex flex-wrap gap-1.5" aria-label={t("contains")}>
            {contains.map((a) => (
              <li
                key={a}
                className="rounded-full border border-ojo-ember/50 bg-ojo-ember/10 px-2.5 py-1 text-xs text-ojo-ember"
              >
                {ta(a)}
              </li>
            ))}
          </ul>
        </div>
      )}

      {item.is_alcohol && (
        <label className="mt-5 flex cursor-pointer items-start gap-3 rounded-2xl border border-ojo-gold/40 bg-ojo-gold/5 p-4">
          <input
            type="checkbox"
            checked={adultConfirmed}
            onChange={(e) => onAdult(e.target.checked)}
            className="mt-0.5 h-5 w-5 flex-none accent-ojo-gold"
          />
          <span className="text-sm text-ojo-cream/85">
            <span className="inline-flex items-center gap-1.5 text-ojo-gold">
              <AlertTriangle className="h-4 w-4" aria-hidden /> {tp("alcohol")}
            </span>
            <span className="mt-1 block">
              {tp("adult_confirm", { age: LEGAL_DRINKING_AGE })}
            </span>
          </span>
        </label>
      )}

      {variants.length > 0 && (
        <section className="mt-6">
          <h3 className={heading}>{item.variant_title?.trim() || t("size")}</h3>
          <div className="mt-3 grid grid-cols-2 gap-2 min-[380px]:grid-cols-3">
            {variants.map((v) => {
              const soldOut = variantSoldOut?.(v.key) ?? false;
              return (
                <button
                  key={v.key}
                  type="button"
                  onClick={() => onVariant(v)}
                  disabled={soldOut || undefined}
                  aria-pressed={variant?.key === v.key}
                  data-testid="guided-variant"
                  className={cn(
                    "min-h-16 rounded-2xl border p-2 transition active:scale-95",
                    variant?.key === v.key
                      ? "border-ojo-gold bg-ojo-gold/10"
                      : "border-ojo-line hover:border-ojo-gold/60",
                    soldOut && "cursor-not-allowed opacity-50"
                  )}
                >
                  <span className="block text-base font-semibold text-ojo-cream [overflow-wrap:anywhere]">
                    {v.label}
                  </span>
                  <span className="mt-0.5 block text-sm tabular-nums text-ojo-gold-soft">
                    {soldOut ? t("variant_sold_out") : money(v.price)}
                  </span>
                </button>
              );
            })}
          </div>
        </section>
      )}

      {item.combo_extra_price ? (
        <button
          type="button"
          onClick={() => onCombo(!combo)}
          aria-pressed={combo}
          className={cn(
            "mt-5 flex w-full items-center justify-between gap-3 rounded-2xl border p-4 text-left transition",
            combo
              ? "border-ojo-gold bg-ojo-gold/10"
              : "border-ojo-line hover:border-ojo-gold/60"
          )}
        >
          <span className="min-w-0">
            <span className="block text-base text-ojo-cream [overflow-wrap:anywhere]">
              {tp("combo", { description: item.combo_description ?? "" })}
            </span>
            <span className="mt-0.5 block text-sm text-ojo-cream/70">
              +{money(item.combo_extra_price)}
            </span>
          </span>
          <span
            className={cn(
              "grid h-7 w-7 flex-none place-items-center rounded-full border-2",
              combo ? "border-ojo-gold bg-ojo-gold text-ojo-black" : "border-ojo-line"
            )}
          >
            {combo && <Check className="h-4 w-4" aria-hidden />}
          </span>
        </button>
      ) : null}
    </>
  );
}
