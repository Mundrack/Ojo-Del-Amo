"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { BellRing, Check, Loader2, Pencil } from "lucide-react";
import FieldMessage from "@/components/admin/FieldMessage";
import { friendlyError } from "@/lib/errors";
import { parseQuantityInput } from "@/lib/admin-forms-pure";
import { updateInventoryMinimum } from "@/lib/services/inventory";
import type { StockItem } from "@/lib/inventory-pure";
import { useFieldErrors } from "@/lib/use-field-errors";
import { formatNumber, formatQuantity } from "@/lib/utils";

/** Decimales del mínimo automático que se muestra como referencia. */
const AUTO_DECIMALS = 1;

/**
 * Alerta manual de un insumo: desde qué cantidad avisar. Vacío la quita y
 * queda el mínimo automático de las recetas, si lo hay. Una cantidad que no
 * sirve marca el campo y deja el aviso debajo (B9.4, regla F2).
 */
export default function MinimumEditor({
  item,
  computedMin,
}: {
  item: StockItem;
  computedMin: number;
}) {
  const t = useTranslations("admin.inventory.row");
  const locale = useLocale();
  const router = useRouter();
  const manualMin = item.min_quantity != null ? Number(item.min_quantity) : null;
  const [editing, setEditing] = useState(false);
  const [value, setValue] = useState(manualMin != null ? String(manualMin) : "");
  const [saving, setSaving] = useState(false);
  const errors = useFieldErrors();

  async function save() {
    errors.clear();
    const raw = value.trim();
    const minimum = raw === "" ? null : parseQuantityInput(raw);
    if (raw !== "" && minimum === null)
      return errors.show("minimum", t("invalid_quantity"));
    setSaving(true);
    const { error } = await updateInventoryMinimum(item.id, minimum);
    setSaving(false);
    if (error) {
      toast.error(friendlyError(error));
      return;
    }
    toast.success(minimum == null ? t("min_removed") : t("min_saved"));
    setEditing(false);
    router.refresh();
  }

  return (
    <div className="mt-3 pt-3 border-t border-ojo-line/40 text-xs">
      <div className="flex items-center justify-between gap-2">
        <div className="flex items-center gap-1.5 text-ojo-cream/70">
          <BellRing className="w-3 h-3 text-ojo-gold" />
          <span>{t("min_label")}</span>
        </div>
        {editing ? (
          <div className="flex items-center gap-1">
            <input
              {...errors.field("minimum")}
              type="number"
              step="0.01"
              min={0}
              value={value}
              onChange={(e) => setValue(e.target.value)}
              aria-label={t("min_label")}
              className="w-16 h-7 px-2 bg-transparent border border-ojo-gold rounded-md text-ojo-cream text-xs focus:outline-none"
              placeholder="0"
              autoFocus
            />
            <span className="text-[10px] text-ojo-muted">{item.unit}</span>
            <button
              onClick={save}
              disabled={saving}
              className="w-7 h-7 rounded-md bg-ojo-gold text-ojo-black grid place-items-center"
              aria-label={t("save_min")}
            >
              {saving ? (
                <Loader2 className="w-3 h-3 animate-spin" />
              ) : (
                <Check className="w-3 h-3" />
              )}
            </button>
          </div>
        ) : (
          <button
            onClick={() => setEditing(true)}
            className="inline-flex items-center gap-1 text-ojo-cream/80 hover:text-ojo-gold"
          >
            {manualMin != null ? (
              <span>
                {t("amount", {
                  amount: formatQuantity(manualMin, locale),
                  unit: item.unit,
                })}
              </span>
            ) : (
              <span className="italic text-ojo-muted">
                {computedMin > 0
                  ? t("min_auto", {
                      amount: formatNumber(
                        computedMin,
                        locale,
                        AUTO_DECIMALS,
                        AUTO_DECIMALS
                      ),
                      unit: item.unit,
                    })
                  : t("min_none")}
              </span>
            )}
            <Pencil className="w-3 h-3" />
          </button>
        )}
      </div>
      <FieldMessage message={errors.message("minimum")} className="text-right" />
    </div>
  );
}
