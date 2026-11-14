import { getTranslations } from "next-intl/server";
import GerenciaNav from "@/components/admin/GerenciaNav";
import SectionGate from "@/components/admin/SectionGate";

/** Gerencia (bloque 3b): cabecera y pestañas; cada pestaña es una página. */
export default async function GerenciaLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const t = await getTranslations("admin.management");
  return (
    <SectionGate href="/admin/gerencia">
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
        <GerenciaNav />
        <div className="mt-8">{children}</div>
      </div>
    </SectionGate>
  );
}
