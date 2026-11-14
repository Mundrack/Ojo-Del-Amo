"use client";

import { usePathname } from "next/navigation";
import { useTranslations } from "next-intl";
import SectionTabs from "@/components/admin/SectionTabs";
import { buildSectionTabs } from "@/lib/section-tabs-pure";
import { GERENCIA_SECTIONS, gerenciaTabOpens } from "@/lib/gerencia-sections";
import { usePanelAccess } from "@/components/admin/PanelAccessProvider";

/**
 * Pestañas de Gerencia (bloque 3b). Desde G03, solo las que abren los
 * permisos de la persona; desde la fila 2.2, sin esconderse.
 */
export default function GerenciaNav() {
  const path = usePathname();
  const t = useTranslations("admin.management.nav");
  const tTabs = useTranslations("admin.tabs");
  const tSection = useTranslations("admin.sidebar");
  const { access } = usePanelAccess();
  const tabs = buildSectionTabs(GERENCIA_SECTIONS, {
    base: "/admin/gerencia",
    path,
    label: (key) => t(key),
    opens: (s) => gerenciaTabOpens(access, s),
  });
  return (
    <SectionTabs
      label={tTabs("section_label", { section: tSection("management") })}
      groups={[{ key: "management", tabs }]}
      className="mt-8"
      testId="management-tabs"
    />
  );
}
