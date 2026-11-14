import { getTranslations } from "next-intl/server";
import { loadAutomations } from "@/lib/automations";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AutomationsPanel from "@/components/admin/config/automations/AutomationsPanel";
import ExternalAutomations from "@/components/admin/config/automations/ExternalAutomations";

export const dynamic = "force-dynamic";

/**
 * Configuración → Automatizaciones (fila 2.5 del plan de la fase 2): todas
 * las tareas automáticas, qué hacen, cuándo corren en hora de Quito y cómo
 * les fue la última vez. Solo el dueño las ve (`list_automations`) y solo él
 * las pausa o les cambia la hora, con su contraseña, el código de su app y
 * un motivo (`set_automation`): lo exige la base, no esta pantalla.
 */
export default async function ConfiguracionAutomatizacionesPage() {
  const [t, { rows, degraded, readAtMs }] = await Promise.all([
    getTranslations("admin.config.automations"),
    loadAutomations(),
  ]);
  return (
    <div className="space-y-6" data-testid="automations-page">
      <p className="text-sm text-ojo-cream/70">{t("hint")}</p>
      {degraded && <LoadErrorAlert />}
      <AutomationsPanel rows={rows} nowMs={readAtMs} />
      <ExternalAutomations nowMs={readAtMs} />
    </div>
  );
}
