"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { Loader2, Save } from "lucide-react";
import { toast } from "sonner";
import {
  AI_CHOICE_KEYS,
  AI_CHOICE_SETTINGS,
  AI_NOTIFY_KEY,
  AI_SETTING_KEYS,
  AI_SETTINGS_LIMITS,
  type AiSettingsInitial,
} from "@/lib/ai-settings-pure";
import { formatBounds } from "@/lib/utils";
import ConfigField from "./ConfigField";
import { useStrongSettings } from "./use-strong-settings";

/**
 * Configuración → IA (desde B8.5; antes en Marketing), los topes de la IA
 * (H21): los de Claude por semana y por mes (fila 1.8; un solo lugar,
 * docs/16), los de las imágenes y el video aparte, con centavos, cómo se hace
 * el video y el tamaño de las imágenes, y el correo de avisos. El plazo de
 * reposición y el margen de la compra sugerida pasaron a Configuración →
 * Operación (D98, F-340). Muestra y
 * guarda solo los campos que la base devolvió (`aiSettingsFrom`): con una
 * base sin una migración, sus campos no aparecen y lo demás se guarda igual.
 * Valida la base y el error muestra su mensaje. Desde B9.1 (S15, Q-B8.4)
 * subir un tope pide la contraseña, el código de la app y el motivo
 * (`useStrongSettings`); bajarlo, no.
 */
export default function AiSettingsForm({ initial }: { initial: AiSettingsInitial }) {
  const locale = useLocale();
  const t = useTranslations("admin.config.marketing.ai");
  const router = useRouter();
  const keys = AI_SETTING_KEYS.filter((key) => initial.values[key] !== undefined);
  const choiceKeys = AI_CHOICE_KEYS.filter((key) => initial.choices[key] !== undefined);
  const hasEmail = initial.notifyEmail !== null;
  const [v, setV] = useState(initial.values);
  const [choices, setChoices] = useState(initial.choices);
  const [email, setEmail] = useState(initial.notifyEmail ?? "");
  const [saving, setSaving] = useState(false);
  const strong = useStrongSettings(() => {
    toast.success(t("saved"));
    router.refresh();
  });

  async function save(e: React.FormEvent) {
    e.preventDefault();
    setSaving(true);
    const outcome = await strong.save([
      ...keys.map((key) => [key, Number(v[key])] as const),
      ...choiceKeys.map((key) => [key, choices[key] ?? ""] as const),
      ...(hasEmail ? [[AI_NOTIFY_KEY, email.trim()] as const] : []),
    ]);
    setSaving(false);
    if (outcome.kind === "failed") return toast.error(outcome.message);
    if (outcome.kind === "saved") {
      toast.success(t("saved"));
      router.refresh();
    }
  }

  // Sin nada leído (la lectura falló: la página ya lo avisa), no hay qué guardar.
  if (!keys.length && !choiceKeys.length && !hasEmail) return null;
  return (
    <>
      <form onSubmit={save} className="card-elevated rounded-3xl p-5 md:p-6 space-y-4">
        <div>
          <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
          <p className="mt-1 text-xs text-ojo-cream/70">{t("hint")}</p>
        </div>
        <div className="grid gap-4 sm:grid-cols-3">
          {keys.map((key) => (
            <ConfigField
              key={key}
              id={key}
              label={t(`fields.${key}`)}
              type="number"
              required
              step={AI_SETTINGS_LIMITS[key].step}
              value={v[key] ?? ""}
              onChange={(value) => setV((d) => ({ ...d, [key]: value }))}
              hint={t("range", formatBounds(AI_SETTINGS_LIMITS[key], locale))}
            />
          ))}
          {choiceKeys.map((key) => (
            <label key={key} htmlFor={key} className="block">
              <span className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block">
                {t(`fields.${key}`)}
              </span>
              <select
                id={key}
                value={choices[key] ?? ""}
                onChange={(e) => setChoices((d) => ({ ...d, [key]: e.target.value }))}
                className="w-full h-11 rounded-xl border border-ojo-line bg-transparent px-3 text-sm text-ojo-cream focus:border-ojo-gold focus:outline-none"
              >
                {AI_CHOICE_SETTINGS[key].map((option) => (
                  <option key={option} value={option}>
                    {t(`options.${key}.${option}`)}
                  </option>
                ))}
              </select>
              {/* Qué hace cada opción hoy (B8.6: el video por la API, después del piloto). */}
              <span className="mt-1 block text-xs text-ojo-cream/70">
                {t(`choice_hint.${key}`)}
              </span>
            </label>
          ))}
          {hasEmail && (
            <ConfigField
              id={AI_NOTIFY_KEY}
              label={t(`fields.${AI_NOTIFY_KEY}`)}
              type="email"
              value={email}
              onChange={setEmail}
              hint={t("notify_hint")}
            />
          )}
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
