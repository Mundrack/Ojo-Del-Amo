"use client";

import { useTranslations } from "next-intl";
import type { ProductionDish, RecipeLine, StockItem } from "@/lib/inventory-pure";
import RecipeEditor from "./RecipeEditor";

/** Qué parte de las recetas de un plato es una fila (F-133). */
function samePart(r: RecipeLine, variant: string | null, combo: boolean): boolean {
  return (r.variant_key ?? null) === variant && !!r.combo === combo;
}

/**
 * Las recetas de un plato (F-133): la del plato, la propia de cada variante
 * (vacía, la variante usa la del plato) y lo que agrega el combo. Todas se
 * guardan juntas en `set_recipe`, que reemplaza las del plato.
 */
export default function DishRecipes({
  dish,
  rows,
  inventory,
  onChange,
}: {
  dish: ProductionDish;
  rows: RecipeLine[];
  inventory: StockItem[];
  onChange: (rows: RecipeLine[]) => void;
}) {
  const t = useTranslations("admin.inventory.production");
  const variants = dish.variants ?? [];
  const split = variants.length > 0 || !!dish.has_combo;
  const part = (variant: string | null, combo: boolean) =>
    rows.filter((r) => samePart(r, variant, combo));
  const replace = (variant: string | null, combo: boolean) => (next: RecipeLine[]) =>
    onChange([
      ...rows.filter((r) => !samePart(r, variant, combo)),
      ...next.map((r) => ({ ...r, variant_key: variant, combo })),
    ]);
  return (
    <div className="space-y-2" data-testid="dish-recipes">
      <RecipeEditor
        rows={part(null, false)}
        inventory={inventory}
        onChange={replace(null, false)}
        title={split ? t("recipe_base_title") : undefined}
        testId="recipe-base"
      />
      {variants.map((v) => (
        <RecipeEditor
          key={v.key}
          rows={part(v.key, false)}
          inventory={inventory}
          onChange={replace(v.key, false)}
          title={t("recipe_variant_title", { variant: v.label })}
          emptyHint={t("recipe_variant_hint", { variant: v.label })}
          testId={`recipe-variant-${v.key}`}
        />
      ))}
      {dish.has_combo && (
        <RecipeEditor
          rows={part(null, true)}
          inventory={inventory}
          onChange={replace(null, true)}
          title={t("recipe_combo_title")}
          emptyHint={t("recipe_combo_hint")}
          testId="recipe-combo"
        />
      )}
    </div>
  );
}
