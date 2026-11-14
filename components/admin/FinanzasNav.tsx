"use client";

import { usePathname } from "next/navigation";
import { useTranslations } from "next-intl";
import SectionTabs from "@/components/admin/SectionTabs";
import { usePanelAccess } from "@/components/admin/PanelAccessProvider";
import { financeTabsFor } from "@/lib/finance-advanced-pure";
import { buildSectionTabs } from "@/lib/section-tabs-pure";

/**
 * Barra de Finanzas: sin esconderse desde la fila 2.2. El hogar solo lo ve
 * el dueño (DR34, F-149).
 */
export default function FinanzasNav() {
  const path = usePathname();
  const { admin } = usePanelAccess();
  const t = useTranslations("admin.finance.nav");
  const tTabs = useTranslations("admin.tabs");
  const tSection = useTranslations("admin.sidebar");
  const tabs = buildSectionTabs(financeTabsFor(admin), {
    base: "/admin/finanzas",
    path,
    label: (key) => t(key),
  });
  return (
    <SectionTabs
      label={tTabs("section_label", { section: tSection("finance") })}
      groups={[{ key: "finance", tabs }]}
      className="mt-8"
      testId="finance-tabs"
    />
  );
}
