"use client";

import { useLocale, useTranslations } from "next-intl";
import { LabeledField } from "@/components/admin/FieldMessage";
import { UNITS } from "@/lib/purchase-catalog";
import {
  purchaseUnitFor,
  purchaseUnitOptions,
  stockQuantityFor,
  type PurchaseItemUnits,
} from "@/lib/purchase-rules-pure";
import { formatQuantity } from "@/lib/utils";
import type { FieldErrors } from "@/lib/use-field-errors";

/**
 * Cantidad, unidad y precio de «Nueva compra» (H05). D89 (F-318): ligada a un
 * insumo, la unidad es la suya; desde D128 también su unidad de compra (el
 * paquete), que entra al stock por su factor, y se dice cuánto entra. La base
 * lo vuelve a mirar (`register_purchase`) y, si no coincide, su mensaje queda
 * debajo del campo.
 */
export default function PurchaseAmountFields({
  quantity,
  onQuantity,
  unit,
  onUnit,
  item,
  unitPrice,
  onUnitPrice,
  errors,
}: {
  quantity: string;
  onQuantity: (value: string) => void;
  unit: string;
  onUnit: (value: string) => void;
  /** El insumo elegido (su unidad y la de compra), o null si la compra no va ligada a uno. */
  item: PurchaseItemUnits | null;
  unitPrice: string;
  onUnitPrice: (value: string) => void;
  errors: FieldErrors;
}) {
  const t = useTranslations("admin.purchases");
  const locale = useLocale();
  // Ligada a un insumo, solo sus unidades (la suya y la de compra); si no, la lista.
  const options = purchaseUnitOptions(item);
  const units = options ?? UNITS;
  const value = purchaseUnitFor(item, unit);
  const qty = Number(quantity) || 0;
  const packed = item !== null && value !== item.unit;
  return (
    <div className="space-y-1.5">
      <div className="grid grid-cols-3 gap-3">
        <LabeledField label={t("quantity")} message={errors.message("quantity")}>
          <input
            {...errors.field("quantity")}
            type="number"
            step="0.01"
            min="0"
            value={quantity}
            onChange={(e) => onQuantity(e.target.value)}
            className="input"
          />
        </LabeledField>
        <LabeledField label={t("unit")} message={errors.message("unit")}>
          <select
            {...errors.field("unit")}
            value={value}
            onChange={(e) => onUnit(e.target.value)}
            disabled={options !== null && options.length === 1}
            className="input disabled:opacity-70"
            data-testid="purchase-unit"
          >
            {units.map((u) => (
              <option key={u} value={u}>
                {u}
              </option>
            ))}
          </select>
        </LabeledField>
        <LabeledField label={t("unit_price")} message={errors.message("unit_price")}>
          <input
            {...errors.field("unit_price")}
            type="number"
            step="0.01"
            min="0"
            value={unitPrice}
            onChange={(e) => onUnitPrice(e.target.value)}
            className="input"
            placeholder="0.00"
          />
        </LabeledField>
      </div>
      {item !== null && options?.length === 1 && (
        <p className="text-xs text-ojo-cream/65" data-testid="purchase-unit-locked">
          {t("unit_locked_hint", { unit: item.unit })}
        </p>
      )}
      {packed && (
        <p className="text-xs text-ojo-cream/65" data-testid="purchase-stock-quantity">
          {t("stock_quantity_hint", {
            quantity: formatQuantity(stockQuantityFor(item, value, qty), locale),
            unit: item.unit,
            factor: formatQuantity(item.purchase_factor ?? 1, locale),
            pack: value,
          })}
        </p>
      )}
    </div>
  );
}
