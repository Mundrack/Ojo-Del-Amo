"use client";

import { usePathname } from "next/navigation";
import { useTranslations } from "next-intl";
import SectionTabs from "@/components/admin/SectionTabs";
import { buildSectionTabs, groupTabs } from "@/lib/section-tabs-pure";
import { CONFIG_GROUPS, CONFIG_SECTIONS, configGroupOf } from "@/lib/config-sections";

/**
 * Pestañas de Configuración (H07) en cuatro grupos (fila 2.2): El negocio ·
 * Cobros y facturas · Clientes · Sistema. Configuración es solo del dueño,
 * así que no se filtran por permisos.
 */
export default function ConfigNav() {
  const path = usePathname();
  const t = useTranslations("admin.config");
  const tTabs = useTranslations("admin.tabs");
  const tabs = buildSectionTabs(CONFIG_SECTIONS, {
    base: "/admin/configuracion",
    path,
    label: (key) => t(`nav.${key}`),
  });
  const groups = groupTabs(
    tabs,
    CONFIG_GROUPS.map((g) => ({ key: g, label: t(`groups.${g}`) })),
    configGroupOf
  );
  return (
    <SectionTabs
      label={tTabs("section_label", { section: t("title") })}
      groups={groups}
      className="mt-8"
      testId="config-tabs"
    />
  );
}
