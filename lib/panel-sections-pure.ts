/**
 * Secciones del panel y el permiso que abre cada una (G03). El menú y las
 * pantallas usan esto; la seguridad de verdad está en la base (policies y
 * funciones). `staff` dice si la sección ya funciona para el personal: las
 * que no, siguen solo del dueño porque sus funciones validan is_admin() y
 * pasan a permisos módulo por módulo (DR34: Finanzas, Inventario, la Carta y
 * los Gastos ya; el inicio, los datos personales y la configuración son del
 * dueño por la tabla de docs/25 §6.2, y Marketing también: gasta la IA y
 * analiza a los clientes).
 */
export interface PanelSection {
  href: string;
  /** Clave de `admin.sidebar.*`. */
  key: string;
  /** Permisos que abren la sección (basta uno). */
  permissions: readonly string[];
  /** true si el personal ya puede usarla con esos permisos. */
  staff: boolean;
  exact?: boolean;
}

export const PANEL_SECTIONS: readonly PanelSection[] = [
  {
    href: "/admin",
    key: "dashboard",
    permissions: ["finance.view"],
    staff: false,
    exact: true,
  },
  { href: "/admin/ordenes", key: "orders", permissions: ["orders.view"], staff: true },
  // DR34 (segunda parte): la carta, para quien la lleva (rol propio).
  { href: "/admin/menu", key: "menu", permissions: ["menu.manage"], staff: true },
  {
    href: "/admin/inventario",
    key: "inventory",
    // DR34: la abre quien ve el inventario (Contabilidad) o quien lo lleva;
    // los botones que cambian algo, solo con inventory.manage.
    permissions: ["inventory.view", "inventory.manage"],
    staff: true,
  },
  {
    href: "/admin/gastos",
    key: "expenses",
    // DR34 (segunda parte): los gastos del local, para quien los administra;
    // el hogar sigue siendo solo del dueño.
    permissions: ["expenses.manage"],
    staff: true,
  },
  {
    href: "/admin/finanzas",
    key: "finance",
    // DR34: la abre quien ve las finanzas (Contabilidad); el presupuesto lo
    // guarda además quien administra los gastos.
    permissions: ["finance.view"],
    staff: true,
  },
  {
    href: "/admin/marketing",
    key: "marketing",
    permissions: ["marketing.view"],
    staff: false,
  },
  {
    href: "/admin/datos",
    key: "personal_data",
    permissions: ["customers.view"],
    staff: false,
  },
  {
    href: "/admin/gerencia",
    key: "management",
    // Las pestañas de Gerencia que ya funcionan para el personal: G03–G05,
    // Clientes (G06) y el historial de órdenes (2.3). Tiene que estar el
    // permiso de cada pestaña de GERENCIA_SECTIONS; si falta, quien solo tiene
    // ese no entra a Gerencia (le pasaba a Clientes hasta 2.3). Clientes se
    // abre con customers.view: customers.export suma acciones sobre lo que
    // se ve y, solo, no lista nada (authority_requests_list pide ver).
    permissions: [
      "audit.view",
      "staff.manage",
      "staff.reset_password",
      "cash.operate",
      "cash.supervise",
      "cash.grant_temporary",
      "finance.view",
      "customers.view",
      "orders.history",
      // 3.2: Gerencia → Facturación.
      "invoices.view",
      "invoices.send",
    ],
    staff: true,
  },
  {
    href: "/admin/rrhh",
    key: "hr",
    // G09: RRHH es un módulo propio; lo abre el permiso de ver o llevar
    // fichas o de nómina. La base pide además el acuerdo de confidencialidad.
    permissions: ["hr.view", "hr.manage", "payroll.review", "payroll.approve"],
    staff: true,
  },
  {
    href: "/admin/contabilidad",
    key: "accounting",
    // G16a: los libros contables (DR35). La base pide además el acuerdo de
    // confidencialidad (la nómina por sucursal deja ver un sueldo).
    permissions: ["accounting.view"],
    staff: true,
  },
  {
    href: "/admin/activos",
    key: "assets",
    // G15a: los bienes y su depreciación; los abre assets.view.
    permissions: ["assets.view"],
    staff: true,
  },
  {
    href: "/admin/configuracion",
    key: "settings",
    permissions: ["settings.manage"],
    staff: false,
  },
];

/** Lo que la persona puede hacer en el panel (de `my_permissions`). */
export interface PanelAccess {
  admin: boolean;
  permissions: readonly string[];
}

/** true si la persona tiene el permiso (el dueño, siempre). */
export function can(access: PanelAccess, key: string): boolean {
  return access.admin || access.permissions.includes(key);
}

/** true si la sección se abre para esta persona. */
export function canOpen(access: PanelAccess, section: PanelSection): boolean {
  return (
    access.admin || (section.staff && section.permissions.some((p) => can(access, p)))
  );
}

/** La sección por la `href` (o null). */
export function sectionOf(href: string): PanelSection | null {
  return PANEL_SECTIONS.find((s) => s.href === href) ?? null;
}

/** A dónde entra la persona: el inicio si puede, si no la primera sección permitida. */
export function panelHome(access: PanelAccess): string | null {
  return PANEL_SECTIONS.find((s) => canOpen(access, s))?.href ?? null;
}
