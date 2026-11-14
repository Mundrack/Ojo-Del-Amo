import { getTranslations } from "next-intl/server";
import FinanzasNav from "@/components/admin/FinanzasNav";
import SectionGate from "@/components/admin/SectionGate";

export default async function FinanzasLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const [t, tm] = await Promise.all([
    getTranslations("admin.finance.page"),
    getTranslations("admin"),
  ]);
  return (
    <SectionGate href="/admin/finanzas">
      <div>
        <header>
          <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">
            {tm("kicker_module")}
          </p>
          <h1 className="mt-2 font-display text-4xl md:text-5xl text-ojo-cream">
            {t("title")}
          </h1>
          <p className="mt-2 text-ojo-cream/70">{t("subtitle")}</p>
        </header>

        <FinanzasNav />

        <div className="mt-8">{children}</div>
      </div>
    </SectionGate>
  );
}
