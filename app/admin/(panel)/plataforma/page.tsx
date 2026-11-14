import { notFound } from "next/navigation";
import { getTranslations } from "next-intl/server";
import {
  isPlatformAdmin,
  loadPlatformParams,
  loadPlatformWatch,
} from "@/lib/legal-params";
import { toEcuadorDateKey } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import LegalParamsTable from "@/components/platform/LegalParamsTable";
import PlatformConsole from "@/components/platform/PlatformConsole";

export const dynamic = "force-dynamic";

/**
 * Consola de la plataforma (G07, R28 y R32): solo el desarrollador. No está
 * en el menú de ningún negocio; para cualquier otra persona es un 404. Aquí
 * se teclean los valores legales con su evidencia y se aprueban; rigen para
 * todos los negocios desde su fecha, sin deploy. Arriba, la bandeja del
 * vigilante normativo (G08): lo que encontró en las fuentes oficiales.
 */
export default async function PlataformaPage() {
  if (!(await isPlatformAdmin())) notFound();
  const [t, data, watch] = await Promise.all([
    getTranslations("admin.platform"),
    loadPlatformParams(),
    loadPlatformWatch(),
  ]);
  return (
    <div className="space-y-6" data-testid="platform-page">
      <header>
        <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">{t("kicker")}</p>
        <h1 className="mt-2 font-display text-4xl md:text-5xl text-ojo-cream">
          {t("title")}
        </h1>
        <p className="mt-2 text-ojo-cream/70">{t("subtitle")}</p>
      </header>
      {(data.degraded || watch.degraded) && <LoadErrorAlert />}
      <PlatformConsole
        parameters={data.parameters}
        detections={watch.detections}
        counts={watch.counts}
        sources={watch.sources}
        lastRunAt={watch.lastRunAt}
        today={toEcuadorDateKey(new Date(watch.readAtMs))}
        nowMs={watch.readAtMs}
      />
      <LegalParamsTable parameters={data.parameters} />
    </div>
  );
}
