"use client";

import { useTranslations } from "next-intl";
import { ChevronDown, Loader2, Save, UtensilsCrossed } from "lucide-react";
import type {
  ProductionDish,
  ProductionDraft,
  RecipeLine,
  StockItem,
} from "@/lib/inventory-pure";
import { cn } from "@/lib/utils";
import DishRecipes from "./DishRecipes";

/**
 * Un plato en «Objetivos y recetas»: cuántas unidades se quieren y sus
 * recetas (la del plato, la de cada variante y la del combo; F-133).
 */
export default function ProductionDishRow({
  dish,
  draft,
  categoryLabel,
  inventory,
  open,
  saving,
  onToggle,
  onTarget,
  onRecipe,
  onSave,
}: {
  dish: ProductionDish;
  draft: ProductionDraft;
  categoryLabel: string;
  inventory: StockItem[];
  open: boolean;
  saving: boolean;
  onToggle: () => void;
  onTarget: (target: number) => void;
  onRecipe: (rows: RecipeLine[]) => void;
  onSave: () => void;
}) {
  const t = useTranslations("admin.inventory.production");
  const ingredients = draft.recipe.filter((r) => r.inventory_item_id).length;
  return (
    <div
      className={cn(
        "rounded-2xl border transition-colors",
        draft.target > 0 ? "border-ojo-gold/40 bg-ojo-gold/5" : "border-ojo-line"
      )}
    >
      <div className="p-3 md:p-4 flex items-center gap-3">
        <div className="min-w-0 flex-1">
          <p className="text-sm text-ojo-cream truncate">{dish.name}</p>
          <p className="text-[11px] text-ojo-muted mt-0.5">
            {t("dish_meta", { category: categoryLabel, count: ingredients })}
          </p>
        </div>
        <div className="flex items-center gap-2 flex-none">
          <label className="flex items-center gap-1.5">
            <span className="text-[10px] tracking-widest uppercase text-ojo-muted hidden md:inline">
              {t("want")}
            </span>
            <input
              type="number"
              min={0}
              value={draft.target}
              onChange={(e) => onTarget(Number(e.target.value))}
              className="w-16 h-9 px-2 bg-transparent border border-ojo-line rounded-lg text-ojo-cream text-sm text-right focus:outline-none focus:border-ojo-gold"
            />
            <span className="text-[10px] text-ojo-muted">{t("units_short")}</span>
          </label>
          <button
            onClick={onToggle}
            className="w-9 h-9 rounded-lg border border-ojo-line grid place-items-center text-ojo-cream/80 hover:text-ojo-gold"
            aria-label={t("recipe")}
          >
            <UtensilsCrossed className="w-4 h-4" />
          </button>
          <button
            onClick={onSave}
            disabled={saving}
            className="w-9 h-9 rounded-lg bg-ojo-gold text-ojo-black grid place-items-center disabled:opacity-50"
            aria-label={t("save")}
          >
            {saving ? (
              <Loader2 className="w-4 h-4 animate-spin" />
            ) : (
              <Save className="w-4 h-4" />
            )}
          </button>
          <button
            onClick={onToggle}
            className="w-9 h-9 grid place-items-center text-ojo-muted"
            aria-label={open ? t("collapse") : t("expand")}
            aria-expanded={open}
          >
            <ChevronDown
              className={cn("w-4 h-4 transition-transform", open && "rotate-180")}
            />
          </button>
        </div>
      </div>
      {open && (
        <div className="px-3 md:px-4 pb-3 md:pb-4 border-t border-ojo-line/60">
          <DishRecipes
            dish={dish}
            rows={draft.recipe}
            inventory={inventory}
            onChange={onRecipe}
          />
        </div>
      )}
    </div>
  );
}
