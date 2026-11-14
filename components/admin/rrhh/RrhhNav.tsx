"use client";

import { usePathname } from "next/navigation";
import { useTranslations } from "next-intl";
import SectionTabs from "@/components/admin/SectionTabs";
import { buildSectionTabs } from "@/lib/section-tabs-pure";
import { RRHH_SECTIONS, rrhhTabOpens } from "@/lib/rrhh-sections";
import { usePanelAccess } from "@/components/admin/PanelAccessProvider";

/** Pestañas de RRHH (bloque 11b): solo las que abren los permisos de la persona (fila 2.2). */
export default function RrhhNav() {
  const path = usePathname();
  const t = useTranslations("admin.hr.nav");
  const tTabs = useTranslations("admin.tabs");
  const tSection = useTranslations("admin.sidebar");
  const { access } = usePanelAccess();
  const tabs = buildSectionTabs(RRHH_SECTIONS, {
    base: "/admin/rrhh",
    path,
    label: (key) => t(key),
    opens: (s) => rrhhTabOpens(access, s),
  });
  return (
    <SectionTabs
      label={tTabs("section_label", { section: tSection("hr") })}
      groups={[{ key: "hr", tabs }]}
      className="mt-8"
      testId="hr-tabs"
    />
  );
}
