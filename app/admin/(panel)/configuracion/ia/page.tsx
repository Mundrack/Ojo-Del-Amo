import { getTranslations } from "next-intl/server";
import { loadAiConfig } from "@/lib/ai-config";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AiSettingsForm from "@/components/admin/config/AiSettingsForm";
import AiSpendCard from "@/components/admin/config/AiSpendCard";
import AiKeyCard from "@/components/admin/config/integrations/AiKeyCard";
import SourceKeyCard from "@/components/admin/config/integrations/SourceKeyCard";

export const dynamic = "force-dynamic";

/**
 * Configuración → IA (B8.5 del plan de cierre, docs/16 §8 y §11): las claves
 * de la IA (Anthropic para el texto, Google para las imágenes y el video),
 * guardadas en Vault por la Edge Function `integrations` con su prueba de
 * conexión; los topes de cada una (Claude por semana y por mes, las imágenes
 * y el video aparte) con el modo del video y el tamaño de las imágenes; y el
 * gasto con los últimos frenos. Antes las claves estaban en Integraciones y
 * los topes en Marketing.
 */
export default async function ConfiguracionIaPage() {
  const [t, data] = await Promise.all([
    getTranslations("admin.config.ai"),
    loadAiConfig(),
  ]);
  return (
    <div className="space-y-6" data-testid="ai-config-page">
      {data.degraded && <LoadErrorAlert />}
      <p className="text-sm text-ojo-cream/70">{t("intro")}</p>
      <AiKeyCard status={data.keys.anthropic} />
      <SourceKeyCard provider="google" status={data.keys.google} />
      <AiSettingsForm initial={data.settings} />
      <AiSpendCard spend={data.spend} stops={data.stops} />
    </div>
  );
}
