"use client";

import { useEffect, useState } from "react";
import { useTranslations } from "next-intl";
import { Plus, Trash2 } from "lucide-react";
import { ALLERGEN_LABELS } from "@/lib/allergens";
import {
  COMPONENT_PARTS,
  emptyComponentDraft,
  type ComponentDraft,
} from "@/lib/customization-drafts-pure";
import { listInventoryOptions } from "@/lib/services/menu";
import type { Allergen } from "@/lib/types";
import type { FieldErrors } from "@/lib/use-field-errors";
import FieldMessage from "./FieldMessage";

const ALL_ALLERGENS = Object.keys(ALLERGEN_LABELS) as Allergen[];
const SMALL = "input text-sm";

/**
 * Los ingredientes personalizables de un plato (H28, docs/14): qué viene
 * incluido, qué se puede quitar o agregar, el precio extra, los extras
 * permitidos, el insumo que consume y sus alérgenos. Se guardan junto con
 * el plato (`save_menu_item_components`). Desde B9.4, el dato que no sirve
 * queda marcado y el aviso va al pie de su ingrediente (regla F2). D127: el
 * grupo de cambio sin costo (quitar uno deja agregar otro del grupo gratis).
 */
export default function MenuItemComponentsEditor({
  value,
  onChange,
  errors,
}: {
  value: ComponentDraft[];
  onChange: (next: ComponentDraft[]) => void;
  errors: FieldErrors;
}) {
  const t = useTranslations("admin.menu.components");
  const [inventory, setInventory] = useState<
    { id: string; name: string; unit: string }[]
  >([]);
  useEffect(() => {
    let active = true;
    listInventoryOptions().then((rows) => {
      if (active) setInventory(rows);
    });
    return () => {
      active = false;
    };
  }, []);

  /** La marca de un dato del ingrediente `i` (la misma que arma el editor). */
  const part = (i: number, name: (typeof COMPONENT_PARTS)[number]) =>
    errors.field(`component_${i}_${name}`);
  const rowMessage = (i: number) =>
    COMPONENT_PARTS.map((name) => errors.message(`component_${i}_${name}`)).find(
      (m) => m !== null
    ) ?? null;

  function patch(idx: number, p: Partial<ComponentDraft>) {
    onChange(value.map((c, i) => (i === idx ? { ...c, ...p } : c)));
  }
  function toggleAllergen(idx: number, a: Allergen) {
    const c = value[idx];
    patch(idx, {
      allergens: c.allergens.includes(a)
        ? c.allergens.filter((x) => x !== a)
        : [...c.allergens, a],
    });
  }

  return (
    <div
      className="rounded-2xl border border-ojo-line/60 p-4 space-y-3"
      data-testid="components-editor"
    >
      <div>
        <p className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted">
          {t("title")}
        </p>
        <p className="text-xs text-ojo-cream/70 mt-1">{t("hint")}</p>
      </div>
      {value.length === 0 && <p className="text-xs text-ojo-cream/65">{t("none")}</p>}
      {value.map((c, i) => (
        <div
          key={c.id ?? `new-${i}`}
          className="rounded-xl border border-ojo-line/60 p-3 space-y-2"
          data-testid="component-row"
        >
          <div className="grid grid-cols-[minmax(0,2fr)_minmax(0,1fr)_auto] gap-2 items-center">
            <input
              {...part(i, "name")}
              value={c.name}
              onChange={(e) => patch(i, { name: e.target.value })}
              placeholder={t("name")}
              aria-label={t("name")}
              maxLength={60}
              className={SMALL}
            />
            <input
              {...part(i, "layer_key")}
              value={c.layer_key}
              onChange={(e) => patch(i, { layer_key: e.target.value })}
              placeholder={t("layer_key")}
              aria-label={t("layer_key")}
              maxLength={40}
              className={SMALL}
            />
            <button
              type="button"
              onClick={() => onChange(value.filter((_, j) => j !== i))}
              className="w-10 h-10 rounded-lg border border-ojo-line grid place-items-center text-ojo-muted hover:text-ojo-ember"
              aria-label={t("remove")}
            >
              <Trash2 className="w-4 h-4" />
            </button>
          </div>
          <div className="flex flex-wrap gap-3 text-xs text-ojo-cream/80">
            <label className="flex items-center gap-1.5">
              <input
                type="checkbox"
                checked={c.default_included}
                onChange={(e) => patch(i, { default_included: e.target.checked })}
                className="accent-ojo-gold"
              />
              {t("included")}
            </label>
            <label className="flex items-center gap-1.5">
              <input
                type="checkbox"
                checked={c.removable}
                onChange={(e) => patch(i, { removable: e.target.checked })}
                className="accent-ojo-gold"
              />
              {t("removable")}
            </label>
            <label className="flex items-center gap-1.5">
              <input
                type="checkbox"
                checked={c.addable}
                onChange={(e) => patch(i, { addable: e.target.checked })}
                className="accent-ojo-gold"
              />
              {t("addable")}
            </label>
          </div>
          <label className="block text-[10px] uppercase tracking-wider text-ojo-muted">
            {t("swap_group")}
            <input
              {...part(i, "swap_group")}
              value={c.swap_group}
              onChange={(e) => patch(i, { swap_group: e.target.value })}
              placeholder={t("swap_group_placeholder")}
              maxLength={30}
              className={SMALL}
              data-testid="component-swap-group"
            />
            <span className="mt-1 block text-[11px] normal-case tracking-normal text-ojo-cream/65">
              {t("swap_group_hint")}
            </span>
          </label>
          <div className="grid grid-cols-2 sm:grid-cols-4 gap-2">
            <label className="text-[10px] uppercase tracking-wider text-ojo-muted">
              {t("extra_price")}
              <input
                {...part(i, "extra_price")}
                type="number"
                step="0.01"
                min={0}
                value={c.extra_price}
                onChange={(e) => patch(i, { extra_price: e.target.value })}
                className={SMALL}
              />
            </label>
            <label className="text-[10px] uppercase tracking-wider text-ojo-muted">
              {t("max_extra")}
              <input
                {...part(i, "max_extra")}
                type="number"
                min={0}
                max={3}
                value={c.max_extra}
                onChange={(e) => patch(i, { max_extra: e.target.value })}
                className={SMALL}
              />
            </label>
            <label className="text-[10px] uppercase tracking-wider text-ojo-muted">
              {t("inventory")}
              <select
                value={c.inventory_item_id}
                onChange={(e) => patch(i, { inventory_item_id: e.target.value })}
                className={SMALL}
              >
                <option value="">—</option>
                {inventory.map((it) => (
                  <option key={it.id} value={it.id}>
                    {it.name} ({it.unit})
                  </option>
                ))}
              </select>
            </label>
            <label className="text-[10px] uppercase tracking-wider text-ojo-muted">
              {t("quantity")}
              <input
                {...part(i, "quantity_needed")}
                type="number"
                step="0.001"
                min={0}
                value={c.quantity_needed}
                onChange={(e) => patch(i, { quantity_needed: e.target.value })}
                className={SMALL}
              />
            </label>
          </div>
          <details className="text-xs">
            <summary className="cursor-pointer text-ojo-cream/70">
              {t("allergens")}
              {c.allergens.length > 0 &&
                ` · ${c.allergens.map((a) => ALLERGEN_LABELS[a]).join(", ")}`}
            </summary>
            <div className="mt-2 grid grid-cols-2 sm:grid-cols-3 gap-1.5">
              {ALL_ALLERGENS.map((a) => (
                <label key={a} className="flex items-center gap-1.5 text-ojo-cream/80">
                  <input
                    type="checkbox"
                    checked={c.allergens.includes(a)}
                    onChange={() => toggleAllergen(i, a)}
                    className="accent-ojo-gold"
                  />
                  {ALLERGEN_LABELS[a]}
                </label>
              ))}
            </div>
          </details>
          <FieldMessage message={rowMessage(i)} />
        </div>
      ))}
      <button
        type="button"
        onClick={() => onChange([...value, emptyComponentDraft()])}
        className="inline-flex items-center gap-1.5 rounded-full border border-ojo-line hover:border-ojo-gold text-ojo-cream/80 hover:text-ojo-gold px-3 py-1.5 text-xs transition-all"
      >
        <Plus className="w-3 h-3" /> {t("add")}
      </button>
      <p className="text-[11px] text-ojo-cream/65">{t("module_hint")}</p>
    </div>
  );
}
