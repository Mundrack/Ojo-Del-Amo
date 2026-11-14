import { getTranslations } from "next-intl/server";
import AssetsNav from "@/components/admin/assets/AssetsNav";
import SectionGate from "@/components/admin/SectionGate";

/** Activos fijos (G15a, docs/37): cabecera y pestañas; cada pestaña es una página. */
export default async function ActivosLayout({ children }: { children: React.ReactNode }) {
  const t = await getTranslations("admin.assets");
  return (
    <SectionGate href="/admin/activos">
      <div>
        <header className="print:hidden">
          <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">
            {t("kicker")}
          </p>
          <h1 className="mt-2 font-display text-4xl md:text-5xl text-ojo-cream">
            {t("title")}
          </h1>
          <p className="mt-2 text-ojo-cream/70">{t("subtitle")}</p>
        </header>
        <div className="print:hidden">
          <AssetsNav />
        </div>
        <div className="mt-8 print:mt-0">{children}</div>
      </div>
    </SectionGate>
  );
}
