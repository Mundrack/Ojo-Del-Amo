"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import type { AssetSettings } from "@/lib/assets-pure";
import { saveAssetSettings } from "@/lib/services/assets";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { CARD, FIELD, LABEL, PRIMARY } from "@/components/admin/accounting/ui";

/**
 * Los ajustes de Activos fijos (G15a): el primer mes que deprecia el sistema
 * (lo anterior es saldo de apertura; no cambia con un mes cerrado), la
 * tarifa con que se mide el impuesto diferido y el umbral de capitalización
 * (lo fija el contador; el sistema solo avisa).
 */
export default function AssetSettingsForm({
  settings,
  canManage,
  today,
}: {
  settings: AssetSettings;
  canManage: boolean;
  today: string;
}) {
  const t = useTranslations("admin.assets.settings");
  const { busy, run } = useRpcRunner();
  const [start, setStart] = useState(settings.start_period?.slice(0, 7) ?? "");
  const [rate, setRate] = useState(String(settings.deferred_tax_rate));
  const [threshold, setThreshold] = useState(
    settings.capitalization_threshold === null
      ? ""
      : String(settings.capitalization_threshold)
  );

  async function save() {
    await run(
      saveAssetSettings({
        start_period: start ? `${start}-01` : null,
        deferred_tax_rate: Number(rate),
        capitalization_threshold: threshold === "" ? null : Number(threshold),
      }),
      t("saved")
    );
  }

  return (
    <section className={`${CARD} space-y-4`} data-testid="assets-settings">
      <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
      <p className="text-xs text-ojo-cream/70">{t("hint")}</p>
      <div className="grid gap-4 sm:grid-cols-3">
        <label className={LABEL}>
          {t("start_period")}
          <input
            type="month"
            value={start}
            max={today.slice(0, 7)}
            disabled={!canManage || settings.locked}
            onChange={(e) => setStart(e.target.value)}
            className={FIELD}
          />
          {settings.locked && (
            <span className="mt-1 block text-ojo-cream/70">{t("locked")}</span>
          )}
        </label>
        <label className={LABEL}>
          {t("deferred_tax_rate")}
          <input
            type="number"
            inputMode="decimal"
            min={0}
            max={100}
            step="0.01"
            value={rate}
            disabled={!canManage}
            onChange={(e) => setRate(e.target.value)}
            className={FIELD}
          />
        </label>
        <label className={LABEL}>
          {t("capitalization_threshold")}
          <input
            type="number"
            inputMode="decimal"
            min={0}
            step="0.01"
            value={threshold}
            disabled={!canManage}
            onChange={(e) => setThreshold(e.target.value)}
            className={FIELD}
            placeholder={t("threshold_placeholder")}
          />
        </label>
      </div>
      {canManage && (
        <button
          type="button"
          disabled={busy}
          onClick={() => void save()}
          className={PRIMARY}
        >
          {t("save")}
        </button>
      )}
    </section>
  );
}
