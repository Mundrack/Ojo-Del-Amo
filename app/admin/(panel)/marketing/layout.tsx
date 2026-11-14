import { Suspense } from "react";
import { getTranslations } from "next-intl/server";
import MarketingNav from "@/components/admin/MarketingNav";
import SectionGate from "@/components/admin/SectionGate";

/**
 * Marketing (H11): cabecera y pestañas; cada pestaña es una página. Al
 * imprimir (el informe de Contenido, D85, y el de la competencia, D87) solo
 * sale la página: se esconden la cabecera y las pestañas, como en RRHH (las
 * pestañas ya lo hacen en `SectionTabs`; el envoltorio lo asegura).
 */
export default async function MarketingLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const t = await getTranslations("admin.marketing");
  return (
    <SectionGate href="/admin/marketing">
      <div>
        <header className="print:hidden" data-testid="marketing-header">
          <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">
            {t("kicker")}
          </p>
          <h1 className="mt-2 font-display text-4xl md:text-5xl text-ojo-cream">
            {t("title")}
          </h1>
          <p className="mt-2 text-ojo-cream/70">{t("subtitle")}</p>
        </header>
        <div className="print:hidden">
          <Suspense fallback={<div className="mt-8 h-12" aria-hidden />}>
            <MarketingNav />
          </Suspense>
        </div>
        <div className="mt-8 print:mt-0">{children}</div>
      </div>
    </SectionGate>
  );
}
