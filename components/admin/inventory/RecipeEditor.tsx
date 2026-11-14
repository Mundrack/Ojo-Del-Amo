"use client";

import { useTranslations } from "next-intl";
import { Plus, Trash2 } from "lucide-react";
import type { RecipeLine, StockItem } from "@/lib/inventory-pure";

/**
 * Ingredientes de una receta: insumo y cantidad por unidad. Desde F-133 la
 * usa cada parte de un plato (la receta del plato, la de una variante y la
 * del combo), con su título y, vacía, su aviso.
 */
export default function RecipeEditor({
  rows,
  inventory,
  onChange,
  title,
  emptyHint,
  testId,
}: {
  rows: RecipeLine[];
  inventory: StockItem[];
  onChange: (rows: RecipeLine[]) => void;
  title?: string;
  emptyHint?: string;
  testId?: string;
}) {
  const t = useTranslations("admin.inventory.production");
  const updateRow = (idx: number, patch: Partial<RecipeLine>) =>
    onChange(rows.map((r, i) => (i === idx ? { ...r, ...patch } : r)));
  return (
    <div className="pt-3 space-y-2" data-testid={testId}>
      <p className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted">
        {title ?? t("recipe_title")}
      </p>
      {rows.length === 0 && (
        <p className="text-xs text-ojo-cream/70 italic">
          {emptyHint ?? t("recipe_empty")}
        </p>
      )}
      {rows.map((r, i) => (
        <div key={i} className="flex items-center gap-2">
          <select
            value={r.inventory_item_id}
            onChange={(e) => updateRow(i, { inventory_item_id: e.target.value })}
            aria-label={t("ingredient")}
            className="flex-1 h-10 px-3 bg-ojo-charcoal border border-ojo-line rounded-lg text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold"
          >
            <option value="">{t("choose_ingredient")}</option>
            {inventory.map((it) => (
              <option key={it.id} value={it.id}>
                {t("ingredient_option", { name: it.name, unit: it.unit })}
              </option>
            ))}
          </select>
          <input
            type="number"
            step="0.01"
            min={0}
            value={r.quantity_needed}
            onChange={(e) => updateRow(i, { quantity_needed: Number(e.target.value) })}
            aria-label={t("quantity")}
            className="w-24 h-10 px-2 bg-transparent border border-ojo-line rounded-lg text-ojo-cream text-sm text-right focus:outline-none focus:border-ojo-gold"
            placeholder={t("quantity_placeholder")}
          />
          <button
            onClick={() => onChange(rows.filter((_, j) => j !== i))}
            className="w-10 h-10 rounded-lg border border-ojo-line grid place-items-center text-ojo-muted hover:text-ojo-ember"
            aria-label={t("remove")}
          >
            <Trash2 className="w-4 h-4" />
          </button>
        </div>
      ))}
      <button
        onClick={() => onChange([...rows, { inventory_item_id: "", quantity_needed: 1 }])}
        className="inline-flex items-center gap-1.5 rounded-full border border-ojo-line hover:border-ojo-gold text-ojo-cream/80 hover:text-ojo-gold px-3 py-1.5 text-xs transition-all"
      >
        <Plus className="w-3 h-3" /> {t("add_ingredient")}
      </button>
    </div>
  );
}
