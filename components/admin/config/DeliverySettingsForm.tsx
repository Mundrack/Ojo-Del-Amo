"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Save } from "lucide-react";
import { toast } from "sonner";
import { DRIVER_RETENTION_LIMITS, TEMPLATE_PLACEHOLDERS } from "@/lib/dispatch-pure";
import ConfigField from "./ConfigField";
import { useStrongSettings } from "./use-strong-settings";

export interface DeliverySettings {
  template: string;
  retentionDays: string;
}

/**
 * Configuración → Envíos (H17): la plantilla del WhatsApp al motorizado y el
 * plazo en que se borra un motorizado desactivado (DR20, provisional). Se
 * guardan con `set_app_setting`, que valida en la base: la plantilla solo
 * acepta los marcadores conocidos. Desde B9.1 (S15) cambiar el plazo pide la
 * contraseña, el código de la app y el motivo (`useStrongSettings`).
 */
export default function DeliverySettingsForm({ initial }: { initial: DeliverySettings }) {
  const t = useTranslations("admin.config.shipping");
  const router = useRouter();
  const [v, setV] = useState(initial);
  const [saving, setSaving] = useState(false);
  const strong = useStrongSettings(() => {
    toast.success(t("saved"));
    router.refresh();
  });

  async function save(e: React.FormEvent) {
    e.preventDefault();
    setSaving(true);
    const entries: [string, string | number][] = [
      ["delivery_message_template", v.template],
      ["driver_retention_days", Number(v.retentionDays)],
    ];
    const outcome = await strong.save(entries);
    setSaving(false);
    if (outcome.kind === "failed") return toast.error(outcome.message);
    if (outcome.kind === "saved") {
      toast.success(t("saved"));
      router.refresh();
    }
  }

  return (
    <>
      <form onSubmit={save} className="card-elevated rounded-3xl p-5 md:p-6 space-y-4">
        <div>
          <h2 className="font-display text-xl text-ojo-cream">{t("settings_title")}</h2>
          <p className="mt-1 text-xs text-ojo-cream/70">{t("settings_hint")}</p>
        </div>
        <label htmlFor="delivery-template" className="block">
          <span className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block">
            {t("template")}
          </span>
          <textarea
            id="delivery-template"
            required
            maxLength={500}
            rows={3}
            value={v.template}
            onChange={(e) => setV((d) => ({ ...d, template: e.target.value }))}
            className="w-full px-3 py-2 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold"
          />
          <span className="mt-1 block text-[11px] text-ojo-cream/65">
            {t("template_hint", {
              placeholders: TEMPLATE_PLACEHOLDERS.map((p) => `{${p}}`).join(", "),
            })}
          </span>
        </label>
        <div className="grid gap-4 sm:grid-cols-2">
          <ConfigField
            id="driver_retention_days"
            label={t("retention")}
            type="number"
            required
            value={v.retentionDays}
            onChange={(retentionDays) => setV((d) => ({ ...d, retentionDays }))}
            hint={t("retention_hint", DRIVER_RETENTION_LIMITS)}
          />
        </div>
        <button
          type="submit"
          disabled={saving || strong.waiting}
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
      {/* Fuera del formulario: su envío no debe llegar al onSubmit de arriba. */}
      {strong.dialog}
    </>
  );
}
