"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Play, Save } from "lucide-react";
import { toast } from "sonner";
import { failureMessage, setAppSetting } from "@/lib/services/settings";
import {
  SILENT_TONE,
  SOUND_EVENTS,
  TONE_IDS,
  type OrderSounds,
  type ToneChoice,
} from "@/lib/order-sounds-pure";
import { playTone, unlockSound } from "@/lib/order-sounds";

const SELECT =
  "h-10 min-w-0 flex-1 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
const CHOICES: ToneChoice[] = [...TONE_IDS, SILENT_TONE];

/**
 * Configuración → Avisos (6.8): el tono de cada estado del seguimiento (de la
 * lista de fábrica, o ninguno) y si una voz lo dice. Se guarda con
 * `set_app_setting('order_sounds')`, que valida en la base; «Probar» suena
 * aquí mismo, con el tono elegido.
 */
export default function OrderSoundsForm({ initial }: { initial: OrderSounds }) {
  const t = useTranslations("admin.config.notices");
  const router = useRouter();
  const [v, setV] = useState(initial);
  const [saving, setSaving] = useState(false);

  function tryTone(choice: ToneChoice) {
    if (unlockSound()) playTone(choice);
    else toast.error(t("unsupported"));
  }

  async function save(e: React.FormEvent) {
    e.preventDefault();
    setSaving(true);
    const failure = failureMessage(
      await setAppSetting("order_sounds", { tones: v.tones, voice: v.voice })
    );
    setSaving(false);
    if (failure) return toast.error(failure);
    toast.success(t("saved"));
    router.refresh();
  }

  return (
    <form onSubmit={save} className="card-elevated rounded-3xl p-5 md:p-6 space-y-5">
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("hint")}</p>
      </div>
      <ul className="space-y-3">
        {SOUND_EVENTS.map((event) => (
          <li key={event} className="flex flex-wrap items-center gap-3">
            <label htmlFor={`tone-${event}`} className="w-44 text-sm text-ojo-cream/85">
              {t(`events.${event}`)}
            </label>
            <select
              id={`tone-${event}`}
              value={v.tones[event]}
              onChange={(e) =>
                setV((d) => ({
                  ...d,
                  tones: { ...d.tones, [event]: e.target.value as ToneChoice },
                }))
              }
              className={SELECT}
            >
              {CHOICES.map((id) => (
                <option key={id} value={id}>
                  {t(`tones.${id}`)}
                </option>
              ))}
            </select>
            <button
              type="button"
              onClick={() => tryTone(v.tones[event])}
              disabled={v.tones[event] === SILENT_TONE}
              aria-label={t("try_aria", { event: t(`events.${event}`) })}
              className="h-10 inline-flex items-center gap-1.5 rounded-full border border-ojo-line hover:border-ojo-gold px-4 text-sm text-ojo-cream/85 disabled:opacity-40"
            >
              <Play className="w-3.5 h-3.5" /> {t("try")}
            </button>
          </li>
        ))}
      </ul>
      <label className="flex items-start gap-2 text-sm text-ojo-cream/85">
        <input
          type="checkbox"
          checked={v.voice}
          onChange={(e) => setV((d) => ({ ...d, voice: e.target.checked }))}
          className="mt-1 accent-ojo-gold"
        />
        <span>
          {t("voice")}
          <span className="block text-xs text-ojo-cream/70">{t("voice_hint")}</span>
        </span>
      </label>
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
