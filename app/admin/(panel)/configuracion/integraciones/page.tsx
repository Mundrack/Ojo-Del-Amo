import Link from "next/link";
import { getTranslations } from "next-intl/server";
import { loadIntegrations } from "@/lib/integrations";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import EmailCard from "@/components/admin/config/integrations/EmailCard";
import SourceKeyCard from "@/components/admin/config/integrations/SourceKeyCard";

export const dynamic = "force-dynamic";

/**
 * Configuración → Integraciones (pedido del dueño, 2026-10-12): el correo de
 * salida, las fuentes oficiales y la tarjeta los pone el dueño aquí, no un
 * archivo del servidor. La Edge Function `integrations` prueba la conexión y
 * los guarda en Vault; solo las Edge Functions los leen. Las claves de la IA
 * se mudaron a Configuración → IA (B8.5).
 */
export default async function ConfiguracionIntegracionesPage() {
  const [t, data] = await Promise.all([
    getTranslations("admin.config.integrations"),
    loadIntegrations(),
  ]);
  const statusOf = (provider: string) =>
    data.statuses.find((s) => s.provider === provider) ?? null;
  return (
    <div className="space-y-6" data-testid="integrations-page">
      {data.degraded && <LoadErrorAlert />}
      <p className="text-sm text-ojo-cream/70">{t("intro")}</p>
      <p className="text-xs text-ojo-muted" data-testid="ai-keys-moved">
        {t("ai_moved")}{" "}
        <Link href="/admin/configuracion/ia" className="text-ojo-gold hover:underline">
          {t("ai_moved_link")}
        </Link>
      </p>
      <EmailCard status={statusOf("email")} />
      <SourceKeyCard provider="youtube" status={statusOf("youtube")} />
      <SourceKeyCard provider="meta" status={statusOf("meta")} />
      {/* 3b: la tarjeta en línea; con las claves se puede prender en Configuración → Pagos. */}
      <SourceKeyCard provider="payphone" status={statusOf("payphone")} />
    </div>
  );
}
