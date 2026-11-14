"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Plus, Save, Trash2 } from "lucide-react";
import { toast } from "sonner";
import { failureMessage, saveAppSettings } from "@/lib/services/settings";
import {
  MAX_FEE,
  MAX_FEE_TIERS,
  MAX_TIER_METERS,
  tiersError,
  tiersToSetting,
  type BeyondMode,
  type FeeTier,
} from "@/lib/delivery-fee-pure";

const INPUT =
  "w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
/** Distancia que se propone al agregar un tramo después del último. */
const NEXT_TIER_STEP_M = 100;

/**
 * Configuración → Envíos → Tarifa por distancia (DR22): los tramos que define
 * el dueño («hasta 100 m: gratis; hasta 300 m: $1…») y qué pasa más allá del
 * último. La base los valida otra vez (`delivery_fee_tiers_error`) y es la
 * que cobra: aquí solo se editan. Se aplica con el mapa encendido y el pin
 * del local cargado; si falta algo, el formulario lo dice.
 */
export default function FeeTiersForm({
  initialTiers,
  initialBeyond,
  storePinSet,
  mapEnabled,
}: {
  initialTiers: FeeTier[];
  initialBeyond: BeyondMode;
  storePinSet: boolean;
  mapEnabled: boolean;
}) {
  const t = useTranslations("admin.config.shipping");
  const router = useRouter();
  const [tiers, setTiers] = useState<FeeTier[]>(initialTiers);
  const [beyond, setBeyond] = useState<BeyondMode>(initialBeyond);
  const [saving, setSaving] = useState(false);
  const error = tiersError(tiers);

  const update = (i: number, patch: Partial<FeeTier>) =>
    setTiers((list) => list.map((tier, j) => (j === i ? { ...tier, ...patch } : tier)));
  const addTier = () =>
    setTiers((list) => [
      ...list,
      { upToM: (list.at(-1)?.upToM ?? 0) + NEXT_TIER_STEP_M, fee: list.at(-1)?.fee ?? 0 },
    ]);

  async function save(e: React.FormEvent) {
    e.preventDefault();
    if (error) return toast.error(t(`fee_error_${error}`, { max: MAX_FEE_TIERS }));
    setSaving(true);
    const failure = failureMessage(
      await saveAppSettings([
        ["delivery_fee_tiers", tiersToSetting(tiers)],
        ["delivery_fee_beyond", beyond],
      ])
    );
    setSaving(false);
    if (failure) return toast.error(failure);
    toast.success(t("saved"));
    router.refresh();
  }

  return (
    <form
      onSubmit={save}
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="fee-tiers"
    >
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("fee_title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("fee_hint")}</p>
      </div>
      {(!storePinSet || !mapEnabled) && (
        <ul className="rounded-2xl border border-ojo-warn/40 bg-ojo-warn/5 p-3 text-xs text-ojo-cream/80 space-y-1">
          {!storePinSet && <li>{t("fee_needs_pin")}</li>}
          {!mapEnabled && <li>{t("fee_needs_map")}</li>}
        </ul>
      )}
      {tiers.length === 0 && (
        <p className="text-xs text-ojo-cream/70">{t("fee_empty")}</p>
      )}
      <ol className="space-y-2">
        {tiers.map((tier, i) => (
          <li key={i} className="grid grid-cols-[1fr_1fr_auto] gap-2 items-end">
            <label className="block">
              <span className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1 block">
                {t("fee_up_to")}
              </span>
              <input
                type="number"
                min={1}
                max={MAX_TIER_METERS}
                step={1}
                required
                value={Number.isFinite(tier.upToM) ? tier.upToM : ""}
                onChange={(e) => update(i, { upToM: e.target.valueAsNumber })}
                className={INPUT}
                aria-label={t("fee_up_to_row", { n: i + 1 })}
              />
            </label>
            <label className="block">
              <span className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1 block">
                {t("fee_price")}
              </span>
              <input
                type="number"
                min={0}
                max={MAX_FEE}
                step={0.01}
                required
                value={Number.isFinite(tier.fee) ? tier.fee : ""}
                onChange={(e) => update(i, { fee: e.target.valueAsNumber })}
                className={INPUT}
                aria-label={t("fee_price_row", { n: i + 1 })}
              />
            </label>
            <button
              type="button"
              onClick={() => setTiers((list) => list.filter((_, j) => j !== i))}
              className="h-10 w-10 grid place-items-center rounded-xl border border-ojo-line text-ojo-cream/70 hover:text-ojo-ember"
              aria-label={t("fee_remove_row", { n: i + 1 })}
            >
              <Trash2 className="w-4 h-4" />
            </button>
          </li>
        ))}
      </ol>
      {tiers.length < MAX_FEE_TIERS && (
        <button
          type="button"
          onClick={addTier}
          className="inline-flex items-center gap-2 rounded-full border border-ojo-gold/50 px-4 py-2 text-xs text-ojo-gold hover:bg-ojo-gold/10"
        >
          <Plus className="w-3.5 h-3.5" /> {t("fee_add")}
        </button>
      )}
      <label className="block">
        <span className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block">
          {t("fee_beyond")}
        </span>
        <select
          value={beyond}
          onChange={(e) => setBeyond(e.target.value === "reject" ? "reject" : "whatsapp")}
          className={INPUT}
        >
          <option value="whatsapp">{t("fee_beyond_whatsapp")}</option>
          <option value="reject">{t("fee_beyond_reject")}</option>
        </select>
      </label>
      {error && (
        <p role="alert" className="text-xs text-ojo-ember">
          {t(`fee_error_${error}`, { max: MAX_FEE_TIERS })}
        </p>
      )}
      <button
        type="submit"
        disabled={saving || !!error}
        className="inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-6 py-3 text-sm font-medium disabled:opacity-50"
      >
        {saving ? (
          <Loader2 className="w-4 h-4 animate-spin" />
        ) : (
          <Save className="w-4 h-4" />
        )}
        {t("fee_save")}
      </button>
    </form>
  );
}
