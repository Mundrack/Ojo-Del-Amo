"use client";

import { usePathname, useSearchParams } from "next/navigation";
import { useTranslations } from "next-intl";
import SectionTabs from "@/components/admin/SectionTabs";
import { buildSectionTabs } from "@/lib/section-tabs-pure";
import { MARKETING_SECTIONS } from "@/lib/marketing-sections";

/**
 * Pestañas de Marketing (H11): conservan los filtros de la dirección al
 * cambiar de pestaña; desde la fila 2.2, sin esconderse.
 */
export default function MarketingNav() {
  const path = usePathname();
  const params = useSearchParams();
  const t = useTranslations("admin.marketing.nav");
  const tTabs = useTranslations("admin.tabs");
  const tSection = useTranslations("admin.sidebar");
  const tabs = buildSectionTabs(MARKETING_SECTIONS, {
    base: "/admin/marketing",
    path,
    label: (key) => t(key),
    query: params.toString(),
  });
  return (
    <SectionTabs
      label={tTabs("section_label", { section: tSection("marketing") })}
      groups={[{ key: "marketing", tabs }]}
      className="mt-8"
      testId="marketing-tabs"
    />
  );
}
