"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { Check, Loader2, Package, Pencil } from "lucide-react";
import { friendlyError } from "@/lib/errors";
import type { StockItem } from "@/lib/inventory-pure";
import { purchaseUnitPayload, type PurchaseItemUnits } from "@/lib/purchase-rules-pure";
import { updateInventoryPurchaseUnit } from "@/lib/services/inventory";
import { useFieldErrors } from "@/lib/use-field-errors";
import { formatQuantity } from "@/lib/utils";
import PurchaseUnitFields from "./PurchaseUnitFields";

/**
 * D128 (5-nov): en qué se compra un insumo que se usa en otra unidad (el
 * queso, en lonjas; se compra en paquetes de 12). Así «Nueva compra» acepta
 * el paquete y suma al stock la cantidad por lo que trae. Cambiarlo no toca
 * las compras ya hechas: cada una guarda su factor.
 */
export default function PurchaseUnitEditor({
  item,
}: {
  item: StockItem & PurchaseItemUnits;
}) {
  const t = useTranslations("admin.inventory.purchase_unit");
  const locale = useLocale();
  const router = useRouter();
  const [editing, setEditing] = useState(false);
  const [pack, setPack] = useState(item.purchase_unit ?? "");
  const [factor, setFactor] = useState(
    item.purchase_factor != null ? String(Number(item.purchase_factor)) : ""
  );
  const [saving, setSaving] = useState(false);
  const errors = useFieldErrors();

  async function save() {
    errors.clear();
    const payload = purchaseUnitPayload(item.unit, pack, factor);
    if (!payload.ok) return errors.show(payload.field, t("invalid"));
    setSaving(true);
    const { error } = await updateInventoryPurchaseUnit(
      item.id,
      payload.purchase_unit,
      payload.purchase_factor
    );
    setSaving(false);
    if (error) return void toast.error(friendlyError(error));
    toast.success(payload.purchase_unit ? t("saved") : t("removed"));
    setEditing(false);
    router.refresh();
  }

  return (
    <div
      className="mt-3 border-t border-ojo-line/40 pt-3 text-xs"
      data-testid="purchase-unit-editor"
    >
      <div className="flex items-center justify-between gap-2">
        <p className="flex min-w-0 items-center gap-1.5 text-ojo-cream/70">
          <Package className="h-3.5 w-3.5 flex-none" aria-hidden />
          <span className="break-words">
            {item.purchase_unit && item.purchase_factor
              ? t("summary", {
                  pack: item.purchase_unit,
                  factor: formatQuantity(Number(item.purchase_factor), locale),
                  unit: item.unit,
                })
              : t("summary_none", { unit: item.unit })}
          </span>
        </p>
        {!editing && (
          <button
            type="button"
            onClick={() => setEditing(true)}
            className="flex flex-none items-center gap-1 text-ojo-gold hover:underline"
          >
            <Pencil className="h-3 w-3" aria-hidden /> {t("edit")}
          </button>
        )}
      </div>
      {editing && (
        <div className="mt-2 space-y-2">
          <PurchaseUnitFields
            unit={item.unit}
            purchaseUnit={pack}
            factor={factor}
            onPurchaseUnit={setPack}
            onFactor={setFactor}
            errors={errors}
          />
          <button
            type="button"
            onClick={() => void save()}
            disabled={saving}
            className="inline-flex items-center gap-1.5 rounded-full bg-ojo-gold px-3 py-1.5 text-ojo-black disabled:opacity-50"
          >
            {saving ? (
              <Loader2 className="h-3.5 w-3.5 animate-spin" aria-hidden />
            ) : (
              <Check className="h-3.5 w-3.5" aria-hidden />
            )}
            {t("save")}
          </button>
        </div>
      )}
    </div>
  );
}
