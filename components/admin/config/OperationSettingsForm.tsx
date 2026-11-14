"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { Loader2, Save } from "lucide-react";
import { toast } from "sonner";
import { failureMessage, saveAppSettings } from "@/lib/services/settings";
import {
  OPERATION_KEYS,
  OPERATION_LIMITS,
  PURCHASE_KEYS,
  RESERVATION_KEYS,
  type OperationKey,
  type OperationValues,
} from "@/lib/operation-pure";
import { formatBounds } from "@/lib/utils";
import ConfigField from "./ConfigField";

/** Cada tarjeta de la pantalla: sus claves. */
const SECTIONS = {
  operations: OPERATION_KEYS,
  reservations: RESERVATION_KEYS,
  purchases: PURCHASE_KEYS,
} as const satisfies Record<string, readonly OperationKey[]>;
type Section = keyof typeof SECTIONS;

/** El espacio de textos de cada tarjeta. */
const NAMESPACES: Record<Section, string> = {
  operations: "admin.config.operations",
  reservations: "admin.config.reservations",
  purchases: "admin.config.purchases",
};

/**
 * Configuración → Operación (H11): la ventana y el percentil de la
 * sugerencia de preparación, desde 6.1 «Reserva grande desde» (la tarjeta
 * `reservations`) y desde D98 (F-340) los días de la compra sugerida (la
 * tarjeta `purchases`, antes en Configuración → IA) se guardan con
 * `set_app_setting`, que valida la clave y el valor en la base. Mismo patrón
 * que Datos y retención.
 */
export default function OperationSettingsForm({
  initial,
  section = "operations",
}: {
  initial: OperationValues;
  section?: Section;
}) {
  const t = useTranslations(NAMESPACES[section]);
  const locale = useLocale();
  const keys: readonly OperationKey[] = SECTIONS[section];
  const router = useRouter();
  const [v, setV] = useState(initial);
  const [saving, setSaving] = useState(false);

  async function save(e: React.FormEvent) {
    e.preventDefault();
    for (const key of keys) {
      const n = Number(v[key]);
      const { min, max } = OPERATION_LIMITS[key];
      if (!Number.isInteger(n) || n < min || n > max) {
        return toast.error(
          t("out_of_range", {
            field: t(`fields.${key}`),
            ...formatBounds(OPERATION_LIMITS[key], locale),
          })
        );
      }
    }
    setSaving(true);
    const failure = failureMessage(
      await saveAppSettings(keys.map((key) => [key, Number(v[key])] as const))
    );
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
      <div className="grid gap-4 sm:grid-cols-2">
        {keys.map((key) => (
          <ConfigField
            key={key}
            id={key}
            label={t(`fields.${key}`)}
            type="number"
            required
            value={v[key] ?? ""}
            onChange={(value) => setV((d) => ({ ...d, [key]: value }))}
            hint={t("range", formatBounds(OPERATION_LIMITS[key], locale))}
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
