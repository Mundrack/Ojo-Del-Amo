"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { Loader2, Save } from "lucide-react";
import { toast } from "sonner";
import { failureMessage, saveAppSettings } from "@/lib/services/settings";
import {
  LOYALTY_LIMITS,
  LOYALTY_NUMBER_KEYS,
  LOYALTY_VERSION_KEY,
  type LoyaltySettings,
} from "@/lib/loyalty-pure";
import { formatBounds } from "@/lib/utils";
import ConfigField from "./ConfigField";

/**
 * Configuración → Marketing (H16): versión del texto del consentimiento,
 * ventana del programa en meses (DR23) y umbral k de los números agregados.
 * Se guardan con `set_app_setting`, que valida en la base.
 */
export default function LoyaltySettingsForm({ initial }: { initial: LoyaltySettings }) {
  const t = useTranslations("admin.config.marketing");
  const locale = useLocale();
  const router = useRouter();
  const [v, setV] = useState(initial);
  const [saving, setSaving] = useState(false);

  async function save(e: React.FormEvent) {
    e.preventDefault();
    setSaving(true);
    const entries: [string, string | number][] = [
      [LOYALTY_VERSION_KEY, v[LOYALTY_VERSION_KEY]],
      ...LOYALTY_NUMBER_KEYS.map((key): [string, number] => [key, Number(v[key])]),
    ];
    const failure = failureMessage(await saveAppSettings(entries));
    setSaving(false);
    if (failure) return toast.error(failure);
    toast.success(t("saved"));
    router.refresh();
  }

  return (
    <form onSubmit={save} className="card-elevated rounded-3xl p-5 md:p-6 space-y-4">
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("hint")}</p>
      </div>
      <div className="grid gap-4 sm:grid-cols-3">
        <ConfigField
          id={LOYALTY_VERSION_KEY}
          label={t(`fields.${LOYALTY_VERSION_KEY}`)}
          type="date"
          required
          value={v[LOYALTY_VERSION_KEY]}
          onChange={(value) => setV((d) => ({ ...d, [LOYALTY_VERSION_KEY]: value }))}
          hint={t("version_hint")}
        />
        {LOYALTY_NUMBER_KEYS.map((key) => (
          <ConfigField
            key={key}
            id={key}
            label={t(`fields.${key}`)}
            type="number"
            required
            value={v[key]}
            onChange={(value) => setV((d) => ({ ...d, [key]: value }))}
            hint={t(`hints.${key}`, formatBounds(LOYALTY_LIMITS[key], locale))}
          />
        ))}
      </div>
      <button
        type="submit"
        disabled={saving}
        className="inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-6 py-3 text-sm font-medium disabled:opacity-50"
      >
        {saving ? (
          <Loader2 className="w-4 h-4 animate-spin" />
        ) : (
          <Save className="w-4 h-4" />
        )}
        {t("save")}
      </button>
    </form>
  );
}
