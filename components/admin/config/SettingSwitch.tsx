"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import { toast } from "sonner";
import { failureMessage, saveAppSettings } from "@/lib/services/settings";

/**
 * Un interruptor de Configuración guardado en `app_settings` al tocarlo. La
 * base valida la clave y el valor (`validate_app_setting`). Los textos están
 * en `namespace`: `title`, `hint`, `label`, `on` y `off` (el aviso al
 * guardar encendido o apagado). Lo usan «Recordar las alergias en la cuenta»
 * (6.5) y «Cerrar en los feriados» (D123).
 */
export default function SettingSwitch({
  settingKey,
  namespace,
  initial,
  testId,
}: {
  settingKey: string;
  namespace: string;
  initial: boolean;
  testId: string;
}) {
  const t = useTranslations(namespace);
  const router = useRouter();
  const [on, setOn] = useState(initial);
  const [saving, setSaving] = useState(false);

  async function toggle(next: boolean) {
    setSaving(true);
    const failure = failureMessage(await saveAppSettings([[settingKey, next] as const]));
    setSaving(false);
    if (failure) return void toast.error(failure);
    setOn(next);
    toast.success(next ? t("on") : t("off"));
    router.refresh();
  }

  return (
    <section className="card-elevated rounded-3xl p-5 md:p-6 space-y-3">
      <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
      <p className="text-sm text-ojo-cream/70">{t("hint")}</p>
      <label className="flex items-center gap-3 text-sm text-ojo-cream">
        <input
          type="checkbox"
          checked={on}
          disabled={saving}
          onChange={(e) => void toggle(e.target.checked)}
          className="h-5 w-5 accent-ojo-gold"
          data-testid={testId}
        />
        <span>{t("label")}</span>
        {saving && <Loader2 className="h-4 w-4 animate-spin" aria-hidden />}
      </label>
    </section>
  );
}
