"use client";

import { useTranslations } from "next-intl";
import type { AssetsOverview } from "@/lib/assets-pure";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";

export type AssetDraft = Record<string, string>;
export type SetField = (k: string) => (e: { target: { value: string } }) => void;

const TEXT_FIELDS = [
  "serial_number",
  "location",
  "supplier_name",
  "invoice_number",
  "invoice_access_key",
] as const;
const ACCESS_KEY_DIGITS = 49;
const TEXT_MAX = 120;
const LONG_MAX = 500;

/**
 * La ficha del bien que no cambia su cálculo (G15a): responsable,
 * componente de, serie, ubicación, proveedor, factura, descripción y notas.
 */
export default function AssetFormExtras({
  d,
  set,
  overview,
  parents,
  assetId,
}: {
  d: AssetDraft;
  set: SetField;
  overview: AssetsOverview;
  parents: { id: string; code: string; name: string }[];
  assetId?: string;
}) {
  const t = useTranslations("admin.assets.form");
  return (
    <>
      <label className={LABEL}>
        {t("responsible")}
        <select
          value={d.responsible_employee_id}
          onChange={set("responsible_employee_id")}
          className={FIELD}
        >
          <option value="">{t("nobody")}</option>
          {overview.employees.map((e) => (
            <option key={e.id} value={e.id}>
              {e.name}
            </option>
          ))}
        </select>
      </label>
      <label className={LABEL}>
        {t("parent")}
        <select
          value={d.parent_asset_id}
          onChange={set("parent_asset_id")}
          className={FIELD}
        >
          <option value="">{t("no_parent")}</option>
          {parents
            .filter((p) => p.id !== assetId)
            .map((p) => (
              <option key={p.id} value={p.id}>
                {p.code} · {p.name}
              </option>
            ))}
        </select>
      </label>
      {TEXT_FIELDS.map((k) => (
        <label key={k} className={LABEL}>
          {t(k)}
          <input
            value={d[k]}
            onChange={set(k)}
            className={FIELD}
            maxLength={k === "invoice_access_key" ? ACCESS_KEY_DIGITS : TEXT_MAX}
          />
        </label>
      ))}
      <label className={`${LABEL} sm:col-span-2 lg:col-span-3`}>
        {t("description")}
        <textarea
          value={d.description}
          onChange={set("description")}
          className={`${FIELD} h-20 py-2`}
          maxLength={LONG_MAX}
        />
      </label>
      <label className={`${LABEL} sm:col-span-2 lg:col-span-3`}>
        {t("notes")}
        <textarea
          value={d.notes}
          onChange={set("notes")}
          className={`${FIELD} h-20 py-2`}
          maxLength={LONG_MAX}
        />
      </label>
    </>
  );
}
