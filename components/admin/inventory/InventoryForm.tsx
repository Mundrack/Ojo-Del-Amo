"use client";

import { useId, useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { Loader2, Plus, Sparkles, X } from "lucide-react";
import Dialog from "@/components/ui/Dialog";
import ImageUploadField from "@/components/admin/ImageUploadField";
import {
  DEFAULT_INVENTORY_CATEGORIES,
  inventoryCategoryLabel,
} from "@/lib/inventory-categories-pure";
import { LabeledField } from "@/components/admin/FieldMessage";
import { friendlyError } from "@/lib/errors";
import { parseQuantityInput } from "@/lib/admin-forms-pure";
import { UNITS } from "@/lib/purchase-catalog";
import { purchaseUnitPayload } from "@/lib/purchase-rules-pure";
import PurchaseUnitFields from "./PurchaseUnitFields";
import { createInventoryItem } from "@/lib/services/inventory";
import { useFieldErrors } from "@/lib/use-field-errors";
import { cn } from "@/lib/utils";

const DEFAULT_UNIT = "kg";
const DEFAULT_CATEGORY = "otros";

/**
 * «Nuevo item» del inventario (H31b): nombre, foto, cantidad, unidad, mínimo
 * y categoría. Desde B9.4, un dato que falta o no sirve marca su campo, deja
 * el aviso debajo y le da el foco (regla F2). D128: y, si se compra en otra
 * unidad (el paquete), cuánto trae.
 */
export default function InventoryForm({
  existingCategories = [],
}: {
  existingCategories?: string[];
}) {
  const t = useTranslations("admin.inventory.form");
  const tc = useTranslations("admin.inventory.categories");
  const router = useRouter();
  const titleId = useId();
  const [open, setOpen] = useState(false);
  const [saving, setSaving] = useState(false);
  const [name, setName] = useState("");
  const [unit, setUnit] = useState(DEFAULT_UNIT);
  const [quantity, setQuantity] = useState("0");
  const [minQuantity, setMinQuantity] = useState("");
  const [category, setCategory] = useState(DEFAULT_CATEGORY);
  const [newCategory, setNewCategory] = useState("");
  const [creatingCat, setCreatingCat] = useState(false);
  const [imageUrl, setImageUrl] = useState("");
  const [purchaseUnit, setPurchaseUnit] = useState("");
  const [factor, setFactor] = useState("");
  const errors = useFieldErrors();

  // Categorías por defecto y las que ya existen en la base, sin duplicados.
  const allCategories = Array.from(
    new Set([...DEFAULT_INVENTORY_CATEGORIES, ...existingCategories.filter(Boolean)])
  );

  function reset() {
    setName("");
    setUnit(DEFAULT_UNIT);
    setQuantity("0");
    setMinQuantity("");
    setCategory(DEFAULT_CATEGORY);
    setNewCategory("");
    setCreatingCat(false);
    setImageUrl("");
    setPurchaseUnit("");
    setFactor("");
  }

  function close() {
    setOpen(false);
    errors.clear();
  }

  async function save() {
    errors.clear();
    if (!name.trim()) return errors.show("name", t("name_required"));
    // Antes `Number("abc")` guardaba NaN o un negativo sin avisar.
    const qty = parseQuantityInput(quantity);
    const min = minQuantity.trim() === "" ? null : parseQuantityInput(minQuantity);
    if (qty === null) return errors.show("quantity", t("invalid_quantity"));
    if (minQuantity.trim() !== "" && min === null)
      return errors.show("minimum", t("invalid_quantity"));
    const pack = purchaseUnitPayload(unit, purchaseUnit, factor);
    if (!pack.ok) return errors.show(pack.field, t("invalid_purchase_unit"));
    const cat =
      creatingCat && newCategory.trim() ? newCategory.trim().toLowerCase() : category;
    setSaving(true);
    const { error } = await createInventoryItem({
      name: name.trim(),
      unit,
      quantity: qty,
      min_quantity: min,
      category: cat || null,
      image_url: imageUrl.trim() || null,
      purchase_unit: pack.purchase_unit,
      purchase_factor: pack.purchase_factor,
    });
    setSaving(false);
    if (error) {
      toast.error(friendlyError(error));
      return;
    }
    toast.success(t("added"));
    reset();
    close();
    router.refresh();
  }

  return (
    <>
      <button
        onClick={() => setOpen(true)}
        className="inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-5 py-2.5 text-sm font-medium transition-all"
      >
        <Plus className="w-4 h-4" /> {t("open")}
      </button>

      <Dialog
        open={open}
        onClose={close}
        labelledBy={titleId}
        panelClassName="w-full md:max-w-lg bg-ojo-charcoal border-t md:border border-ojo-line rounded-t-3xl md:rounded-3xl flex flex-col overflow-hidden"
      >
        <div className="flex-none flex items-center justify-between px-5 pt-5 pb-4 md:px-6 md:pt-6">
          <p id={titleId} className="font-display text-xl md:text-2xl text-ojo-cream">
            {t("title")}
          </p>
          <button
            onClick={close}
            aria-label={t("close")}
            className="w-9 h-9 rounded-full border border-ojo-line grid place-items-center text-ojo-cream/70"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* 2.1: el formulario se desplaza y «Agregar» queda en un pie fijo. */}
        <div className="flex-1 min-h-0 overflow-y-auto overscroll-contain px-5 md:px-6 pb-4 space-y-3.5">
          <LabeledField label={t("name")} message={errors.message("name")}>
            <input
              {...errors.field("name")}
              value={name}
              onChange={(e) => setName(e.target.value)}
              className="input"
              placeholder={t("name_placeholder")}
            />
          </LabeledField>
          <ImageUploadField
            value={imageUrl}
            onChange={setImageUrl}
            folder="ingredientes"
            alt={name}
          />
          <div className="grid grid-cols-3 gap-3">
            <LabeledField label={t("quantity")} message={errors.message("quantity")}>
              <input
                {...errors.field("quantity")}
                type="number"
                step="0.01"
                min={0}
                value={quantity}
                onChange={(e) => setQuantity(e.target.value)}
                className="input"
              />
            </LabeledField>
            <LabeledField label={t("unit")}>
              <select
                value={unit}
                onChange={(e) => setUnit(e.target.value)}
                className="input"
              >
                {UNITS.map((u) => (
                  <option key={u} value={u}>
                    {u}
                  </option>
                ))}
              </select>
            </LabeledField>
            <LabeledField label={t("minimum")} message={errors.message("minimum")}>
              <input
                {...errors.field("minimum")}
                type="number"
                step="0.01"
                min={0}
                value={minQuantity}
                onChange={(e) => setMinQuantity(e.target.value)}
                className="input"
                placeholder={t("optional")}
              />
            </LabeledField>
          </div>
          <PurchaseUnitFields
            unit={unit}
            purchaseUnit={purchaseUnit}
            factor={factor}
            onPurchaseUnit={setPurchaseUnit}
            onFactor={setFactor}
            errors={errors}
          />

          <div>
            <div className="flex items-center justify-between mb-2">
              <span className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted">
                {t("category")}
              </span>
              <button
                type="button"
                onClick={() => setCreatingCat((v) => !v)}
                className="inline-flex items-center gap-1 text-[11px] text-ojo-gold hover:text-ojo-gold-soft"
              >
                <Sparkles className="w-3 h-3" />
                {creatingCat ? t("choose_existing") : t("create_new")}
              </button>
            </div>
            {creatingCat ? (
              <input
                value={newCategory}
                onChange={(e) => setNewCategory(e.target.value)}
                className="input"
                placeholder={t("category_placeholder")}
                aria-label={t("category")}
                autoFocus
              />
            ) : (
              <div className="flex flex-wrap gap-1.5 max-h-40 overflow-y-auto p-2 rounded-xl border border-ojo-line/60">
                {allCategories.map((c) => (
                  <button
                    key={c}
                    type="button"
                    onClick={() => setCategory(c)}
                    aria-pressed={category === c}
                    className={cn(
                      "px-3 py-1.5 rounded-full text-xs border transition-all capitalize",
                      category === c
                        ? "border-ojo-gold bg-ojo-gold/10 text-ojo-gold"
                        : "border-ojo-line text-ojo-cream/70 hover:border-ojo-cream/40"
                    )}
                  >
                    {inventoryCategoryLabel(c, tc)}
                  </button>
                ))}
              </div>
            )}
          </div>
        </div>

        <div className="flex-none px-5 md:px-6 pt-4 pb-5 md:pb-6 border-t border-ojo-line">
          <button
            onClick={save}
            disabled={saving}
            className="w-full h-12 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black font-medium transition-all disabled:opacity-50 flex items-center justify-center gap-2"
          >
            {saving && <Loader2 className="w-4 h-4 animate-spin" />}
            {t("add")}
          </button>
        </div>
      </Dialog>
    </>
  );
}
