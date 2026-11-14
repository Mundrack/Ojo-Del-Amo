"use client";

import { useTranslations } from "next-intl";
import { LabeledField } from "@/components/admin/FieldMessage";
import { UNITS } from "@/lib/purchase-catalog";
import type { FieldErrors } from "@/lib/use-field-errors";

/**
 * D128: «Se compra en» y «Cada uno trae», la unidad de compra de un insumo
 * (el paquete de 12 lonjas). Los usan «Nuevo insumo» y el editor de la fila
 * del inventario; la regla está en `purchaseUnitPayload` y en la base.
 */
export default function PurchaseUnitFields({
  unit,
  purchaseUnit,
  factor,
  onPurchaseUnit,
  onFactor,
  errors,
}: {
  unit: string;
  purchaseUnit: string;
  factor: string;
  onPurchaseUnit: (value: string) => void;
  onFactor: (value: string) => void;
  errors: FieldErrors;
}) {
  const t = useTranslations("admin.inventory.purchase_unit");
  // La unidad de compra guardada aunque no esté en la lista; nunca la del insumo.
  const units = [
    ...(purchaseUnit && !UNITS.includes(purchaseUnit) ? [purchaseUnit] : []),
    ...UNITS,
  ].filter((u) => u !== unit);
  return (
    <div className="grid grid-cols-2 gap-3" data-testid="purchase-unit-fields">
      <LabeledField label={t("unit")} message={errors.message("purchase_unit")}>
        <select
          {...errors.field("purchase_unit")}
          value={purchaseUnit}
          onChange={(e) => onPurchaseUnit(e.target.value)}
          className="input"
        >
          <option value="">{t("none")}</option>
          {units.map((u) => (
            <option key={u} value={u}>
              {u}
            </option>
          ))}
        </select>
      </LabeledField>
      <LabeledField
        label={t("factor", { unit })}
        message={errors.message("purchase_factor")}
      >
        <input
          {...errors.field("purchase_factor")}
          type="number"
          step="0.01"
          min={0}
          value={factor}
          disabled={!purchaseUnit}
          onChange={(e) => onFactor(e.target.value)}
          className="input disabled:opacity-50"
          placeholder="12"
        />
      </LabeledField>
    </div>
  );
}
