"use client";

import { Plus, Trash2 } from "lucide-react";
import { useTranslations } from "next-intl";
import { VARIANT_TITLE_MAX } from "@/lib/menu-item-draft-pure";
import type { MenuVariant } from "@/lib/types";
import { cn } from "@/lib/utils";
import type { FieldErrors } from "@/lib/use-field-errors";
import FieldMessage, { LabeledField as Field } from "./FieldMessage";

/**
 * Precio único o variantes (Normal, Doble, Triple) con su precio cada una y,
 * desde 6.1, el título que la web pone sobre ellas («Papas»; vacío = «Tamaño»).
 * Desde B9.4, el precio o la variante que no sirve queda marcado (regla F2).
 */
export default function MenuItemPriceFields({
  hasVariants,
  price,
  variants,
  variantTitle,
  onHasVariants,
  onPrice,
  onVariants,
  onVariantTitle,
  errors,
}: {
  hasVariants: boolean;
  price: string;
  variants: MenuVariant[];
  variantTitle: string;
  onHasVariants: (v: boolean) => void;
  onPrice: (v: string) => void;
  onVariants: (v: MenuVariant[]) => void;
  onVariantTitle: (v: string) => void;
  errors: FieldErrors;
}) {
  const t = useTranslations("admin.menu");
  function updateVariant(idx: number, patch: Partial<MenuVariant>) {
    onVariants(variants.map((v, i) => (i === idx ? { ...v, ...patch } : v)));
  }
  return (
    <div>
      <div className="flex gap-2 mb-2">
        <TogBtn active={!hasVariants} onClick={() => onHasVariants(false)}>
          {t("price.single")}
        </TogBtn>
        <TogBtn active={hasVariants} onClick={() => onHasVariants(true)}>
          {t("price.variants")}
        </TogBtn>
      </div>
      {hasVariants ? (
        <div className="space-y-2">
          <Field label={t("variant_title")}>
            <input
              value={variantTitle}
              onChange={(e) => onVariantTitle(e.target.value)}
              maxLength={VARIANT_TITLE_MAX}
              className="input"
              placeholder={t("variant_title_placeholder")}
              data-testid="menu-variant-title"
            />
          </Field>
          {/* Grid con proporciones fijas: nombre 2fr / precio 1fr / eliminar auto.
              Usar grid en vez de flex evita que .input (width:100%) coma todo el espacio. */}
          {variants.map((v, i) => (
            <div key={i}>
              <div className="grid grid-cols-[minmax(0,2fr)_minmax(0,1fr)_auto] gap-2 items-center">
                <input
                  {...errors.field(`variant_${i}_label`)}
                  value={v.label}
                  onChange={(e) => updateVariant(i, { label: e.target.value })}
                  placeholder={t("price.variant_placeholder")}
                  className="input"
                />
                <input
                  {...errors.field(`variant_${i}_price`)}
                  type="number"
                  step="0.01"
                  value={v.price}
                  onChange={(e) => updateVariant(i, { price: Number(e.target.value) })}
                  className="input text-right"
                  placeholder={t("price.variant_price")}
                />
                <button
                  onClick={() => onVariants(variants.filter((_, j) => j !== i))}
                  className="w-10 h-10 rounded-lg border border-ojo-line grid place-items-center text-ojo-muted hover:text-ojo-ember flex-none"
                  aria-label={t("price.remove_variant")}
                >
                  <Trash2 className="w-4 h-4" />
                </button>
              </div>
              <FieldMessage
                message={
                  errors.message(`variant_${i}_label`) ??
                  errors.message(`variant_${i}_price`)
                }
              />
            </div>
          ))}
          <button
            onClick={() =>
              onVariants([
                ...variants,
                { key: `v${variants.length + 1}`, label: "", price: 0 },
              ])
            }
            className="inline-flex items-center gap-1.5 rounded-full border border-ojo-line hover:border-ojo-gold text-ojo-cream/80 hover:text-ojo-gold px-3 py-1.5 text-xs transition-all"
          >
            <Plus className="w-3 h-3" /> {t("price.add_variant")}
          </button>
        </div>
      ) : (
        <Field label={t("price.price")} message={errors.message("price")}>
          <input
            {...errors.field("price")}
            type="number"
            step="0.01"
            value={price}
            onChange={(e) => onPrice(e.target.value)}
            className="input"
            placeholder="0.00"
          />
        </Field>
      )}
    </div>
  );
}

function TogBtn({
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
      type="button"
      onClick={onClick}
      aria-pressed={active}
      className={cn(
        "flex-1 px-3 py-2 rounded-xl text-xs md:text-sm border transition-all",
        active
          ? "border-ojo-gold bg-ojo-gold/10 text-ojo-gold"
          : "border-ojo-line text-ojo-cream/70"
      )}
    >
      {children}
    </button>
  );
}
