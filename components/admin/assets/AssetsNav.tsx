"use client";

import { usePathname } from "next/navigation";
import { useTranslations } from "next-intl";
import SectionTabs from "@/components/admin/SectionTabs";
import { buildSectionTabs } from "@/lib/section-tabs-pure";
import { ASSETS_SECTIONS, assetsTabOpens } from "@/lib/activos-sections";
import { usePanelAccess } from "@/components/admin/PanelAccessProvider";

/** Pestañas de Activos fijos (G15a): las ve quien puede ver los bienes (fila 2.2). */
export default function AssetsNav() {
  const path = usePathname();
  const t = useTranslations("admin.assets.nav");
  const tTabs = useTranslations("admin.tabs");
  const tSection = useTranslations("admin.sidebar");
  const { access } = usePanelAccess();
  if (!assetsTabOpens(access)) return null;
  const tabs = buildSectionTabs(ASSETS_SECTIONS, {
    base: "/admin/activos",
    path,
    label: (key) => t(key),
  });
  return (
    <SectionTabs
      label={tTabs("section_label", { section: tSection("assets") })}
      groups={[{ key: "assets", tabs }]}
      className="mt-8"
      testId="assets-tabs"
    />
  );
}
