import Link from "next/link";
import { getTranslations } from "next-intl/server";
import { loadAppSettings } from "@/lib/settings";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import RetentionSettingsForm from "@/components/admin/config/RetentionSettingsForm";
import { RETENTION_KEYS, type RetentionValues } from "@/lib/retention-pure";
import { PRIVACY_VERSION } from "@/lib/legal";
import RetentionStatusCard from "@/components/admin/config/RetentionStatusCard";
import AllergensInAccountSwitch from "@/components/admin/config/AllergensInAccountSwitch";

export const dynamic = "force-dynamic";

/**
 * Configuración → Datos y retención (H07): los plazos de conservación y de
 * cancelación de pedidos abandonados viven en `app_settings`; el navegador
 * ya no los manda. La versión de la política se muestra, no se edita: cambia
 * con el texto (`lib/legal.ts`) y con una migración que la siembra.
 */
export default async function ConfiguracionDatosPage() {
  const t = await getTranslations("admin.config.data");
  const { values, degraded } = await loadAppSettings("configuracion.datos", [
    ...RETENTION_KEYS,
    "privacy_version",
    // 6.5 (B6.3): recordar las alergias en la cuenta (apagado hasta 9.2).
    "allergens_in_account_enabled",
  ]);
  const valueOf = (key: string) => values[key];
  const initial: RetentionValues = {
    contact_retention_days: String(valueOf("contact_retention_days") ?? 90),
    billing_retention_years: String(valueOf("billing_retention_years") ?? 7),
    abandoned_new_days: String(valueOf("abandoned_new_days") ?? 3),
    abandoned_other_days: String(valueOf("abandoned_other_days") ?? 7),
    receipt_deadline_hours_order: String(valueOf("receipt_deadline_hours_order") ?? 2),
    receipt_deadline_hours_reservation: String(
      valueOf("receipt_deadline_hours_reservation") ?? 24
    ),
  };
  const dbVersion = valueOf("privacy_version");
  return (
    <div className="space-y-6">
      {degraded && <LoadErrorAlert />}
      <RetentionStatusCard />
      <RetentionSettingsForm initial={initial} />
      <AllergensInAccountSwitch
        initial={valueOf("allergens_in_account_enabled") === true}
      />
      <section className="card-elevated rounded-3xl p-5 md:p-6">
        <h2 className="font-display text-xl text-ojo-cream">{t("policy_title")}</h2>
        <p className="mt-2 text-sm text-ojo-cream/70">
          {t("policy_text", {
            version: PRIVACY_VERSION,
            db: typeof dbVersion === "string" ? dbVersion : "—",
          })}
        </p>
        <Link
          href="/admin/datos"
          className="mt-3 inline-block text-sm text-ojo-gold hover:underline"
        >
          {t("policy_link")}
        </Link>
      </section>
    </div>
  );
}
