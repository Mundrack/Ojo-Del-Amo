"use client";

import { useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { formatMoney, formatPercent } from "@/lib/utils";
import type { AssetRecord, AssetsOverview } from "@/lib/assets-pure";
import { depreciationPreview, formatMonth } from "@/lib/assets-calc-pure";
import { saveAsset } from "@/lib/services/assets";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import AssetFormExtras, {
  type AssetDraft,
} from "@/components/admin/assets/AssetFormExtras";
import { BUTTON, CARD, FIELD, LABEL, PRIMARY } from "@/components/admin/accounting/ui";

const MAX_LIFE = 600;

function fromAsset(a: AssetRecord | undefined, overview: AssetsOverview): AssetDraft {
  const firstBranch = overview.branches[0]?.id ?? "";
  const firstCategory = overview.categories.find((c) => c.active)?.id ?? "";
  return {
    name: a?.name ?? "",
    category_id: a?.category_id ?? firstCategory,
    branch_id: a?.branch_id ?? firstBranch,
    available_for_use_on: a?.available_for_use_on ?? overview.today,
    purchased_on: a?.purchased_on ?? "",
    cost: a ? String(a.cost) : "",
    residual_value: a ? String(a.residual_value) : "0",
    revaluation_amount: a ? String(a.revaluation_amount) : "0",
    useful_life_months: a?.useful_life_months ? String(a.useful_life_months) : "",
    vehicle_appraisal: a?.vehicle_appraisal ? String(a.vehicle_appraisal) : "",
    responsible_employee_id: a?.responsible_employee_id ?? "",
    parent_asset_id: a?.parent_asset_id ?? "",
    serial_number: a?.serial_number ?? "",
    location: a?.location ?? "",
    supplier_name: a?.supplier_name ?? "",
    invoice_number: a?.invoice_number ?? "",
    invoice_access_key: a?.invoice_access_key ?? "",
    description: a?.description ?? "",
    notes: a?.notes ?? "",
  };
}

/**
 * El formulario de un bien (G15a): lo que manda su depreciación (categoría
 * con su clase fiscal, costo, residual, revalúo, vida útil, disponible
 * para uso) y su ficha. Muestra en vivo cómo se depreciará; la base vuelve
 * a calcular y congela lo que ya tiene un mes cerrado.
 */
export default function AssetForm({
  overview,
  parents,
  asset,
  frozen = false,
}: {
  overview: AssetsOverview;
  parents: { id: string; code: string; name: string }[];
  asset?: AssetRecord;
  frozen?: boolean;
}) {
  const t = useTranslations("admin.assets.form");
  const tc = useTranslations("admin.assets.classes");
  const locale = useLocale();
  const router = useRouter();
  const { busy, run } = useRpcRunner();
  const [d, setD] = useState<AssetDraft>(() => fromAsset(asset, overview));
  const set = (k: string) => (e: { target: { value: string } }) =>
    setD((prev) => ({ ...prev, [k]: e.target.value }));
  const category = overview.categories.find((c) => c.id === d.category_id);
  const isLand = category?.fiscal_class === "land";
  const life = d.useful_life_months || String(category?.default_life_months ?? "");
  const preview = useMemo(
    () =>
      isLand || !category
        ? null
        : depreciationPreview({
            cost: Number(d.cost),
            residual: Number(d.residual_value || 0),
            revaluation: Number(d.revaluation_amount || 0),
            lifeMonths: Number(life) || null,
            capPct: category.cap_pct,
            availableOn: d.available_for_use_on,
          }),
    [d, category, isLand, life]
  );

  async function submit() {
    const payload: Record<string, string | number | null> = {
      ...d,
      id: asset?.id ?? null,
      cost: Number(d.cost),
      residual_value: Number(d.residual_value || 0),
      revaluation_amount: Number(d.revaluation_amount || 0),
      useful_life_months: isLand ? null : Number(life) || null,
      vehicle_appraisal: d.vehicle_appraisal ? Number(d.vehicle_appraisal) : null,
      purchased_on: d.purchased_on || null,
      responsible_employee_id: d.responsible_employee_id || null,
      parent_asset_id: d.parent_asset_id || null,
    };
    const r = (await run(saveAsset(payload), t("saved"))) as {
      id?: string;
      warning?: string | null;
    } | null;
    if (!r) return;
    if (r.warning) toast.warning(r.warning);
    router.push(`/admin/activos/bienes/${r.id}`);
  }

  const money = (n: number) => formatMoney(n, locale);
  const numeric = (k: string, min: string) => (
    <input
      type="number"
      inputMode="decimal"
      step="0.01"
      min={min}
      value={d[k]}
      onChange={set(k)}
      className={FIELD}
      disabled={frozen}
      required={k === "cost"}
    />
  );
  return (
    <form
      className={`${CARD} space-y-4`}
      onSubmit={(e) => {
        e.preventDefault();
        void submit();
      }}
      data-testid="asset-form"
    >
      <h2 className="font-display text-xl text-ojo-cream">
        {asset ? t("title_edit", { code: asset.code }) : t("title_new")}
      </h2>
      {frozen && <p className="text-xs text-ojo-gold">{t("frozen")}</p>}
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
        <label className={`${LABEL} sm:col-span-2`}>
          {t("name")}
          <input
            value={d.name}
            onChange={set("name")}
            className={FIELD}
            maxLength={120}
            required
          />
        </label>
        <label className={LABEL}>
          {t("category")}
          <select
            value={d.category_id}
            onChange={set("category_id")}
            className={FIELD}
            disabled={frozen}
          >
            {overview.categories
              .filter((c) => c.active || c.id === d.category_id)
              .map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name} · {tc(c.fiscal_class)} (
                  {formatPercent(c.cap_pct, locale, 2, 0)})
                </option>
              ))}
          </select>
        </label>
        <label className={LABEL}>
          {t("branch")}
          <select
            value={d.branch_id}
            onChange={set("branch_id")}
            className={FIELD}
            disabled={frozen}
          >
            {overview.branches.map((b) => (
              <option key={b.id} value={b.id}>
                {b.name}
              </option>
            ))}
          </select>
        </label>
        <label className={LABEL}>
          {t("available_for_use_on")}
          <input
            type="date"
            value={d.available_for_use_on}
            max={overview.today}
            onChange={set("available_for_use_on")}
            className={FIELD}
            disabled={frozen}
            required
          />
        </label>
        <label className={LABEL}>
          {t("purchased_on")}
          <input
            type="date"
            value={d.purchased_on}
            onChange={set("purchased_on")}
            className={FIELD}
          />
        </label>
        <label className={LABEL}>
          {t("cost")}
          {numeric("cost", "0.01")}
        </label>
        {!isLand && (
          <>
            <label className={LABEL}>
              {t("residual_value")}
              {numeric("residual_value", "0")}
            </label>
            <label className={LABEL}>
              {t("useful_life_months")}
              <input
                type="number"
                min="1"
                max={MAX_LIFE}
                value={life}
                onChange={set("useful_life_months")}
                className={FIELD}
                disabled={frozen}
                required
              />
            </label>
            <label className={LABEL}>
              {t("revaluation_amount")}
              {numeric("revaluation_amount", "0")}
            </label>
          </>
        )}
        {category?.fiscal_class === "vehicles" && (
          <label className={LABEL}>
            {t("vehicle_appraisal")}
            {numeric("vehicle_appraisal", "0")}
          </label>
        )}
        <AssetFormExtras
          d={d}
          set={set}
          overview={overview}
          parents={parents}
          assetId={asset?.id}
        />
      </div>
      {preview && (
        <p className="text-xs text-ojo-cream/80" data-testid="asset-preview">
          {t("preview", {
            book: money(preview.book_monthly),
            deductible: money(preview.deductible_monthly),
            from: formatMonth(preview.first_period, locale),
            months: preview.life_months,
          })}
          {preview.recovery_months > 0 &&
            " " +
              t("preview_recovery", {
                months: preview.recovery_months,
                temporary: money(preview.temporary_monthly),
              })}
        </p>
      )}
      {isLand && <p className="text-xs text-ojo-cream/70">{t("land")}</p>}
      <div className="flex gap-2">
        <button type="submit" disabled={busy} className={PRIMARY}>
          {t("save")}
        </button>
        <button type="button" onClick={() => router.back()} className={BUTTON}>
          {t("cancel")}
        </button>
      </div>
    </form>
  );
}
