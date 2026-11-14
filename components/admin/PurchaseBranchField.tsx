"use client";

import { useTranslations } from "next-intl";
import { LabeledField } from "@/components/admin/FieldMessage";
import type { PurchaseBranch } from "@/lib/purchases-pure";

/**
 * D117: a qué sucursal entra la compra (su stock y su empresa). Solo aparece
 * con dos o más donde la sesión compra; con una, la compra va a esa sin
 * preguntar (la de quien lleva una sola sucursal, o la principal). La base lo
 * vuelve a validar (`register_purchase`).
 */
export default function PurchaseBranchField({
  branches,
  value,
  onChange,
}: {
  branches: PurchaseBranch[];
  value: string | null;
  onChange: (id: string) => void;
}) {
  const t = useTranslations("admin.purchases");
  if (branches.length < 2) return null;
  return (
    <LabeledField label={t("branch")}>
      <select
        value={value ?? ""}
        onChange={(e) => onChange(e.target.value)}
        className="input"
        data-testid="purchase-branch"
      >
        {branches.map((b) => (
          <option key={b.id} value={b.id}>
            {b.name}
          </option>
        ))}
      </select>
      <span className="mt-1 block text-xs text-ojo-cream/65">{t("branch_hint")}</span>
    </LabeledField>
  );
}
