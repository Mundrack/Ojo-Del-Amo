import { notFound } from "next/navigation";
import { getTranslations } from "next-intl/server";
import { Clock } from "lucide-react";
import { pendingAssetsSection } from "@/lib/activos-sections";
import AssetsTabGate from "@/components/admin/assets/AssetsTabGate";

/**
 * Pestañas de Activos fijos que llegarían con otra fase (hoy ninguna). Un
 * segmento desconocido va a la 404 del panel (DR38).
 */
export default async function ActivosPendiente({
  params,
}: {
  params: Promise<{ seccion: string }>;
}) {
  const { seccion } = await params;
  const section = pendingAssetsSection(seccion);
  if (!section) notFound();
  const t = await getTranslations("admin.assets");
  return (
    <AssetsTabGate slug={section.slug}>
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
    </AssetsTabGate>
  );
}
