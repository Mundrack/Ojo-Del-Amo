"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { Loader2, Save } from "lucide-react";
import { toast } from "sonner";
import {
  RETENTION_KEYS,
  RETENTION_LIMITS as LIMITS,
  type RetentionKey,
  type RetentionValues,
} from "@/lib/retention-pure";
import { formatBounds } from "@/lib/utils";
import ConfigField from "./ConfigField";
import { useStrongSettings } from "./use-strong-settings";

/** F-368: el campo cuyo mínimo es legal dice por qué no baja de ahí. */
const HINT_KEY: Partial<Record<RetentionKey, string>> = {
  billing_retention_years: "billing_hint",
};

/**
 * Configuración → Datos y retención (H07): cada plazo se guarda con
 * `set_app_setting`, que valida la clave y el valor en la base. Desde B9.1
 * (S15) cambiar un plazo de conservación pide la contraseña, el código de la
 * app y el motivo (`useStrongSettings` abre el cuadro). Los topes vienen de
 * `RETENTION_LIMITS` (los de la base); desde F-368 los años de facturación
 * no bajan de 7.
 */
export default function RetentionSettingsForm({ initial }: { initial: RetentionValues }) {
  const t = useTranslations("admin.config.data");
  const locale = useLocale();
  const router = useRouter();
  const [v, setV] = useState(initial);
  const [saving, setSaving] = useState(false);
  const strong = useStrongSettings(() => {
    toast.success(t("saved"));
    router.refresh();
  });

  async function save(e: React.FormEvent) {
    e.preventDefault();
    for (const key of RETENTION_KEYS) {
      const n = Number(v[key]);
      if (!Number.isInteger(n) || n < LIMITS[key].min || n > LIMITS[key].max) {
        return toast.error(
          t("out_of_range", {
            field: t(`fields.${key}`),
            ...formatBounds(LIMITS[key], locale),
          })
        );
      }
    }
    setSaving(true);
    const outcome = await strong.save(
      RETENTION_KEYS.map((key) => [key, Number(v[key])] as const)
    );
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
          <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
          <p className="mt-1 text-xs text-ojo-cream/70">{t("hint")}</p>
        </div>
        <div className="grid gap-4 sm:grid-cols-2">
          {RETENTION_KEYS.map((key) => (
            <ConfigField
              key={key}
              id={key}
              label={t(`fields.${key}`)}
              type="number"
              required
              value={v[key]}
              onChange={(value) => setV((d) => ({ ...d, [key]: value }))}
              hint={t(HINT_KEY[key] ?? "range", formatBounds(LIMITS[key], locale))}
            />
          ))}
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
