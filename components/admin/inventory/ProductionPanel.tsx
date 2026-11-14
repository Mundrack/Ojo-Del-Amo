"use client";

import { useId, useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { Search, Target, X } from "lucide-react";
import Dialog from "@/components/ui/Dialog";
import { friendlyError } from "@/lib/errors";
import { firstIncompleteRecipeRow } from "@/lib/admin-forms-pure";
import { CATEGORY_ORDER } from "@/lib/menu-catalog";
import {
  productionRequirements,
  type ProductionDish,
  type ProductionDraft,
  type RecipeLine,
  type StockItem,
} from "@/lib/inventory-pure";
import { saveRecipe } from "@/lib/services/inventory";
import { cn } from "@/lib/utils";
import ProductionDishRow from "./ProductionDishRow";
import RequirementsTable from "./RequirementsTable";

const ALL = "todos";
const EMPTY: ProductionDraft = { target: 0, recipe: [] };

/**
 * «Objetivos y recetas» (H31b): cuántas unidades se quieren poder preparar de
 * cada plato y con qué receta. Con eso se calcula el mínimo de stock de cada
 * insumo. Objetivo y receta se guardan juntos en `set_recipe` (docs/04).
 */
export default function ProductionPanel({
  dishes,
  inventory,
  recipesByDish,
}: {
  dishes: ProductionDish[];
  inventory: StockItem[];
  recipesByDish: Record<string, RecipeLine[]>;
}) {
  const t = useTranslations("admin.inventory.production");
  const tc = useTranslations("categories");
  const router = useRouter();
  const titleId = useId();
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState("");
  const [activeCat, setActiveCat] = useState(ALL);
  const [drafts, setDrafts] = useState<Record<string, ProductionDraft>>(() =>
    Object.fromEntries(
      dishes.map((d) => [
        d.id,
        { target: Number(d.target_batch ?? 0), recipe: recipesByDish[d.id] ?? [] },
      ])
    )
  );
  const [expanded, setExpanded] = useState<string | null>(null);
  const [saving, setSaving] = useState<string | null>(null);

  const categories = CATEGORY_ORDER.filter((c) => dishes.some((d) => d.category === c));
  const categoryLabel = (c: string) => (tc.has(c) ? tc(c) : c);
  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    return dishes.filter(
      (d) =>
        (activeCat === ALL || d.category === activeCat) &&
        (!q || d.name.toLowerCase().includes(q))
    );
  }, [dishes, activeCat, query]);
  const requirements = useMemo(
    () => productionRequirements(drafts, inventory),
    [drafts, inventory]
  );
  const targetsSet = Object.values(drafts).filter((d) => d.target > 0).length;

  function patch(id: string, change: Partial<ProductionDraft>) {
    setDrafts((d) => ({ ...d, [id]: { ...(d[id] ?? EMPTY), ...change } }));
  }

  async function save(id: string) {
    const draft = drafts[id] ?? EMPTY;
    // Una fila a medias ya no se omite en silencio (hallazgo validacion-entradas-7).
    if (firstIncompleteRecipeRow(draft.recipe) >= 0) {
      toast.error(t("incomplete_row"));
      return;
    }
    setSaving(id);
    const { result, error } = await saveRecipe(id, draft.target, draft.recipe);
    setSaving(null);
    if (error || !result?.ok) {
      toast.error(result && !result.ok ? result.message : friendlyError(error));
      return;
    }
    toast.success(t("saved"));
    router.refresh();
  }

  return (
    <>
      <button
        onClick={() => setOpen(true)}
        className="inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-5 py-2.5 text-sm font-medium transition-all"
      >
        <Target className="w-4 h-4" /> {t("open")}
        {targetsSet > 0 && (
          <span className="text-xs bg-ojo-black/20 rounded-full px-2 py-0.5">
            {targetsSet}
          </span>
        )}
      </button>

      <Dialog
        open={open}
        onClose={() => setOpen(false)}
        labelledBy={titleId}
        panelClassName="w-full md:max-w-5xl bg-ojo-charcoal border-t md:border border-ojo-line rounded-t-3xl md:rounded-3xl max-h-[92svh] flex flex-col"
      >
        <div className="flex items-center justify-between p-5 md:p-6 border-b border-ojo-line">
          <div>
            <p className="text-[10px] md:text-xs tracking-[0.3em] uppercase text-ojo-gold">
              {t("kicker")}
            </p>
            <p
              id={titleId}
              className="font-display text-xl md:text-2xl text-ojo-cream mt-1"
            >
              {t("title")}
            </p>
            <p className="text-xs text-ojo-cream/70 mt-1">{t("hint")}</p>
          </div>
          <button
            onClick={() => setOpen(false)}
            aria-label={t("close")}
            className="w-9 h-9 rounded-full border border-ojo-line grid place-items-center text-ojo-cream/70 flex-none"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        <div className="flex-1 overflow-y-auto p-5 md:p-6 space-y-4">
          <div className="relative">
            <Search className="absolute left-4 top-1/2 -translate-y-1/2 w-4 h-4 text-ojo-muted" />
            <input
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              placeholder={t("search_placeholder")}
              aria-label={t("search_placeholder")}
              className="w-full h-11 pl-11 pr-4 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold"
            />
          </div>
          <div className="flex gap-2 overflow-x-auto no-scrollbar snap-x snap-mandatory">
            {[ALL, ...categories].map((c) => (
              <button
                key={c}
                onClick={() => setActiveCat(c)}
                aria-pressed={activeCat === c}
                className={cn(
                  "flex-none snap-start px-3 py-1.5 rounded-full text-xs border transition-all whitespace-nowrap",
                  activeCat === c
                    ? "bg-ojo-gold text-ojo-black border-ojo-gold"
                    : "border-ojo-line text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold"
                )}
              >
                {c === ALL ? t("all") : categoryLabel(c)}
              </button>
            ))}
          </div>

          <div className="space-y-2">
            {filtered.map((dish) => (
              <ProductionDishRow
                key={dish.id}
                dish={dish}
                draft={drafts[dish.id] ?? EMPTY}
                categoryLabel={categoryLabel(dish.category)}
                inventory={inventory}
                open={expanded === dish.id}
                saving={saving === dish.id}
                onToggle={() => setExpanded(expanded === dish.id ? null : dish.id)}
                onTarget={(target) => patch(dish.id, { target })}
                onRecipe={(recipe) => patch(dish.id, { recipe })}
                onSave={() => save(dish.id)}
              />
            ))}
            {filtered.length === 0 && (
              <p className="text-sm text-ojo-cream/70 text-center py-8">
                {t("no_dishes")}
              </p>
            )}
          </div>

          <RequirementsTable rows={requirements} />
        </div>
      </Dialog>
    </>
  );
}
