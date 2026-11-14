import { getTranslations } from "next-intl/server";
import AccountingNav from "@/components/admin/accounting/AccountingNav";
import SectionGate from "@/components/admin/SectionGate";

/** Contabilidad (G16a, docs/36): cabecera y pestañas; cada pestaña es una página. */
export default async function ContabilidadLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const t = await getTranslations("admin.accounting");
  return (
    <SectionGate href="/admin/contabilidad">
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
          <AccountingNav />
        </div>
        <div className="mt-8 print:mt-0">{children}</div>
      </div>
    </SectionGate>
  );
}
