import { getTranslations } from "next-intl/server";
import ConfigNav from "@/components/admin/config/ConfigNav";
import SectionGate from "@/components/admin/SectionGate";

/** Configuración (H07): un subpanel por módulo; los textos viven en `admin.config`. */
export default async function ConfiguracionLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const t = await getTranslations("admin.config");
  return (
    <SectionGate href="/admin/configuracion">
      <div>
        <header>
          <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">
            {t("kicker")}
          </p>
          <h1 className="mt-2 font-display text-4xl md:text-5xl text-ojo-cream">
            {t("title")}
          </h1>
          <p className="mt-2 text-ojo-cream/70">{t("subtitle")}</p>
        </header>
        <ConfigNav />
        <div className="mt-8">{children}</div>
      </div>
    </SectionGate>
  );
}
