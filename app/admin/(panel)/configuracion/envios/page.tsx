import { getTranslations } from "next-intl/server";
import { loadAppSettings, loadModuleSwitches } from "@/lib/settings";
import { loadDrivers } from "@/lib/dispatch";
import {
  DEFAULT_DELIVERY_TEMPLATE,
  DEFAULT_DRIVER_RETENTION_DAYS,
} from "@/lib/dispatch-pure";
import { getBusiness } from "@/lib/business";
import { beyondFromSetting, tiersFromSetting } from "@/lib/delivery-fee-pure";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import DeliverySettingsForm from "@/components/admin/config/DeliverySettingsForm";
import DriversPanel from "@/components/admin/config/DriversPanel";
import FeeTiersForm from "@/components/admin/config/FeeTiersForm";

export const dynamic = "force-dynamic";

/**
 * Configuración → Envíos (H17): motorizados de confianza, plantilla del
 * mensaje y plazo de los desactivados. Desde DR22, también la tarifa por
 * distancia que `create_order` suma al total.
 */
export default async function ConfiguracionEnviosPage() {
  const [t, modules, drivers, settings, business] = await Promise.all([
    getTranslations("admin.config.shipping"),
    loadModuleSwitches("configuracion.envios.modulos"),
    loadDrivers("configuracion.envios.motorizados"),
    loadAppSettings("configuracion.envios.ajustes", [
      "delivery_message_template",
      "driver_retention_days",
      "delivery_fee_tiers",
      "delivery_fee_beyond",
    ]),
    getBusiness(),
  ]);
  const enabled = modules.switches.module_envios;
  const valueOf = (key: string) => settings.values[key];
  const template = valueOf("delivery_message_template");
  const degraded = modules.degraded || drivers.degraded || settings.degraded;
  return (
    <div className="space-y-6">
      {degraded && <LoadErrorAlert />}
      {!enabled && (
        <p
          className="rounded-2xl border border-ojo-line/70 p-4 text-xs text-ojo-cream/70"
          data-testid="shipping-disabled"
        >
          {t("module_off")}
        </p>
      )}
      <FeeTiersForm
        initialTiers={tiersFromSetting(valueOf("delivery_fee_tiers"))}
        initialBeyond={beyondFromSetting(valueOf("delivery_fee_beyond"))}
        storePinSet={business.location !== null}
        mapEnabled={modules.switches.module_mapa}
      />
      <DriversPanel drivers={drivers.drivers} enabled={enabled} />
      <DeliverySettingsForm
        initial={{
          template: typeof template === "string" ? template : DEFAULT_DELIVERY_TEMPLATE,
          retentionDays: String(
            valueOf("driver_retention_days") ?? DEFAULT_DRIVER_RETENTION_DAYS
          ),
        }}
      />
    </div>
  );
}
