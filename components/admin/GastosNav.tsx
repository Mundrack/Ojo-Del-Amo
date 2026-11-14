"use client";

import { usePathname } from "next/navigation";
import { useTranslations } from "next-intl";
import { Home, ShoppingCart, Utensils } from "lucide-react";
import SectionTabs from "@/components/admin/SectionTabs";
import { usePanelAccess } from "@/components/admin/PanelAccessProvider";
import { expenseTabsFor } from "@/lib/expenses-pure";
import { buildSectionTabs } from "@/lib/section-tabs-pure";

const ICONS = { stock: ShoppingCart, restaurant: Utensils, household: Home };

/**
 * Barra de Gastos: sin esconderse desde la fila 2.2 (selector en el
 * celular). El hogar solo lo ve el dueño (DR34).
 */
export default function GastosNav() {
  const path = usePathname();
  const { admin } = usePanelAccess();
  const t = useTranslations("admin.expenses.nav");
  const tTabs = useTranslations("admin.tabs");
  const tSection = useTranslations("admin.sidebar");
  const tabs = buildSectionTabs(expenseTabsFor(admin), {
    base: "/admin/gastos",
    path,
    label: (key) => t(key),
  });
  return (
    <SectionTabs
      label={tTabs("section_label", { section: tSection("expenses") })}
      groups={[{ key: "expenses", tabs }]}
      variant="chips"
      icons={ICONS}
      testId="expenses-tabs"
    />
  );
}
