"use client";

import { usePathname } from "next/navigation";
import { useTranslations } from "next-intl";
import SectionTabs from "@/components/admin/SectionTabs";
import { buildSectionTabs } from "@/lib/section-tabs-pure";
import { ACCOUNTING_SECTIONS, accountingTabOpens } from "@/lib/contabilidad-sections";
import { usePanelAccess } from "@/components/admin/PanelAccessProvider";

/** Pestañas de Contabilidad (G16a): las ve quien puede ver los libros (fila 2.2). */
export default function AccountingNav() {
  const path = usePathname();
  const t = useTranslations("admin.accounting.nav");
  const tTabs = useTranslations("admin.tabs");
  const tSection = useTranslations("admin.sidebar");
  const { access } = usePanelAccess();
  if (!accountingTabOpens(access)) return null;
  const tabs = buildSectionTabs(ACCOUNTING_SECTIONS, {
    base: "/admin/contabilidad",
    path,
    label: (key) => t(key),
  });
  return (
    <SectionTabs
      label={tTabs("section_label", { section: tSection("accounting") })}
      groups={[{ key: "accounting", tabs }]}
      className="mt-8"
      testId="accounting-tabs"
    />
  );
}
