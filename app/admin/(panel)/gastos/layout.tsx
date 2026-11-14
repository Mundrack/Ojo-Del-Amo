import { getTranslations } from "next-intl/server";
import GastosNav from "@/components/admin/GastosNav";
import SectionGate from "@/components/admin/SectionGate";

export default async function GastosLayout({ children }: { children: React.ReactNode }) {
  const [t, tm] = await Promise.all([
    getTranslations("admin.expenses.page"),
    getTranslations("admin"),
  ]);
  return (
    <SectionGate href="/admin/gastos">
      <div>
        <div className="flex items-start justify-between gap-4 flex-wrap">
          <div>
            <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">
              {tm("kicker_module")}
            </p>
            <h1 className="mt-2 font-display text-4xl md:text-5xl text-ojo-cream">
              {t("title")}
            </h1>
            <p className="mt-2 text-ojo-cream/70">{t("subtitle")}</p>
          </div>
        </div>
        <div className="mt-6">
          <GastosNav />
        </div>
        <div className="mt-8">{children}</div>
      </div>
    </SectionGate>
  );
}
