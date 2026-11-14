"use client";

import { usePathname } from "next/navigation";
import { useTranslations } from "next-intl";
import { BookOpen, ChefHat, Package } from "lucide-react";
import SectionTabs from "@/components/admin/SectionTabs";
import { INVENTORY_TABS } from "@/lib/production-possible-pure";
import { buildSectionTabs } from "@/lib/section-tabs-pure";

const ICONS = { stock: Package, movements: BookOpen, possible: ChefHat };

/**
 * Barra de Inventario (D48): el stock, los movimientos y la producción
 * posible. Las tres se abren con el permiso de la sección (`SectionGate`).
 */
export default function InventoryNav() {
  const path = usePathname();
  const t = useTranslations("admin.inventory.nav");
  const tTabs = useTranslations("admin.tabs");
  const tSection = useTranslations("admin.sidebar");
  const tabs = buildSectionTabs(INVENTORY_TABS, {
    base: "/admin/inventario",
    path,
    label: (key) => t(key),
  });
  return (
    <SectionTabs
      label={tTabs("section_label", { section: tSection("inventory") })}
      groups={[{ key: "inventory", tabs }]}
      variant="chips"
      icons={ICONS}
      className="mb-6"
      testId="inventory-tabs"
    />
  );
}
