"use client";

import { useId, useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import { MODULE_KEYS, type ModuleKey, type ModuleSwitches } from "@/lib/modules-pure";
import { setModuleSwitch, setModuleSwitchStrong } from "@/lib/services/modules";
import { needsStrongAuth } from "@/lib/strong-auth-pure";
import StrongAuthDialog from "@/components/admin/StrongAuthDialog";

/**
 * Configuración → Módulos (H14): un interruptor por módulo. Cambiarlo llama
 * a `set_module_switch` (solo admin por dentro); la base y la interfaz lo
 * respetan. Cada fila dice qué hace el módulo, sin la fase de la hoja de
 * ruta que lo trajo (revisión visual del 3-nov: eran códigos internos que el
 * dueño no maneja; quedan en lib/modules-pure.ts como referencia). Apagar
 * Facturación con un emisor en producción pide reautenticarse y un motivo
 * (F-161): si la base responde `reauth_required`, se abre el cuadro.
 */
export default function ModuleSwitchesPanel({ initial }: { initial: ModuleSwitches }) {
  const t = useTranslations("admin.config.modules");
  const router = useRouter();
  // Nombre y ayuda de cada interruptor para el lector de pantalla (como en
  // «Formas de pago en la web»): sin ellos solo anunciaba «Encendido».
  const baseId = useId();
  const [values, setValues] = useState(initial);
  const [busy, setBusy] = useState<ModuleKey | null>(null);
  const [strong, setStrong] = useState<{ key: ModuleKey; next: boolean } | null>(null);

  function applied(key: ModuleKey, next: boolean) {
    setValues((v) => ({ ...v, [key]: next }));
    toast.success(
      next
        ? t("enabled", { module: t(`keys.${key}`) })
        : t("disabled", { module: t(`keys.${key}`) })
    );
    router.refresh();
  }

  async function toggle(key: ModuleKey) {
    const next = !values[key];
    setBusy(key);
    const { result, error } = await setModuleSwitch(key, next);
    setBusy(null);
    if (needsStrongAuth(result)) return setStrong({ key, next });
    if (error || !result?.ok) {
      return toast.error(result && !result.ok ? result.message : friendlyError(error));
    }
    applied(key, next);
  }

  return (
    <section className="card-elevated rounded-3xl p-5 md:p-6 space-y-4">
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("hint")}</p>
      </div>
      <ul className="divide-y divide-ojo-line/60">
        {MODULE_KEYS.map((key) => (
          <li key={key} className="flex items-center justify-between gap-4 py-3">
            <div className="min-w-0">
              <p id={`${baseId}-${key}-name`} className="text-sm text-ojo-cream">
                {t(`keys.${key}`)}
              </p>
              <p id={`${baseId}-${key}-about`} className="text-xs text-ojo-muted">
                {t(`about.${key}`)}
              </p>
            </div>
            <label className="inline-flex items-center gap-2 text-xs text-ojo-cream/70 cursor-pointer">
              {busy === key && <Loader2 className="w-4 h-4 animate-spin" aria-hidden />}
              <input
                type="checkbox"
                role="switch"
                aria-labelledby={`${baseId}-${key}-name`}
                aria-describedby={`${baseId}-${key}-about`}
                checked={values[key]}
                disabled={busy !== null}
                onChange={() => toggle(key)}
                data-testid={`switch-${key}`}
                className="accent-ojo-gold w-4 h-4"
              />
              <span aria-hidden>{values[key] ? t("on") : t("off")}</span>
            </label>
          </li>
        ))}
      </ul>
      {strong && (
        <StrongAuthDialog
          open
          onClose={() => setStrong(null)}
          title={t("strong_title", { module: t(`keys.${strong.key}`) })}
          summary={t("strong_summary")}
          confirmLabel={t("strong_confirm")}
          danger
          run={({ reason, credentials }) =>
            setModuleSwitchStrong(strong.key, strong.next, reason, credentials)
          }
          onDone={() => {
            applied(strong.key, strong.next);
            setStrong(null);
          }}
        />
      )}
    </section>
  );
}
