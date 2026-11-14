import { notFound } from "next/navigation";
import { getTranslations } from "next-intl/server";
import { Clock } from "lucide-react";
import { pendingSection } from "@/lib/config-sections";

/**
 * Subpaneles que llegan con otra fase (H07): dicen «Se activa en Hxx». Un
 * segmento que no es una sección conocida va a la 404 del panel (DR38).
 */
export default async function ConfiguracionPendiente({
  params,
}: {
  params: Promise<{ seccion: string }>;
}) {
  const { seccion } = await params;
  const section = pendingSection(seccion);
  if (!section) notFound();
  const t = await getTranslations("admin.config");
  return (
    <div className="card-elevated rounded-3xl p-10 text-center max-w-lg mx-auto">
      <div className="w-14 h-14 mx-auto rounded-2xl bg-ojo-gold/10 border border-ojo-gold/30 grid place-items-center text-ojo-gold">
        <Clock className="w-6 h-6" aria-hidden />
      </div>
      <h2 className="mt-5 font-display text-2xl text-ojo-cream">
        {t(`nav.${section.key}`)}
      </h2>
      <p className="mt-3 text-sm text-ojo-cream/70">
        {t("coming_soon", { phase: section.phase ?? "" })}
      </p>
    </div>
  );
}
