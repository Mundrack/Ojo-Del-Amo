import { can, type PanelAccess } from "@/lib/panel-sections-pure";

/**
 * Pestañas de Gerencia (bloque 3b, docs/21 y docs/25 §2): las de cada fase G y
 * las que todavía no llegan, que muestran «Se activa en Gxx». Mismo patrón que
 * Marketing y Configuración. Desde G03 cada pestaña dice qué permiso la abre
 * al personal; sin permiso, es solo del dueño.
 */
export interface GerenciaSection {
  /** Clave de `admin.management.nav.*`. */
  key: string;
  /** Segmento de la URL; vacío = `/admin/gerencia`. */
  slug: string;
  /** Fase que lo activa; sin fase = ya existe. */
  phase?: string;
  /** Permisos que abren la pestaña al personal (basta uno); sin ellos, solo el dueño. */
  permissions?: readonly string[];
}

export const GERENCIA_SECTIONS: GerenciaSection[] = [
  { key: "audit", slug: "", permissions: ["audit.view"] },
  { key: "branches", slug: "sucursales" },
  { key: "roles", slug: "roles", permissions: ["staff.manage"] },
  // G04: también contabilidad, que restablece contraseñas de los cajeros.
  {
    key: "staff",
    slug: "personal",
    permissions: ["staff.manage", "staff.reset_password"],
  },
  // G05: quien atiende la caja, quien la supervisa y quien revisa las finanzas.
  {
    key: "cash",
    slug: "caja",
    permissions: [
      "cash.operate",
      "cash.supervise",
      "cash.grant_temporary",
      "finance.view",
    ],
  },
  // G06: quien ve a los clientes. Entregar datos a una autoridad
  // (customers.export) se hace sobre lo que se ve: solo, la base no le lista
  // los requerimientos y la pestaña quedaba en error (revisión de 2.3).
  { key: "customers", slug: "clientes", permissions: ["customers.view"] },
  // 2.3: el historial completo de órdenes (el dueño y Contabilidad).
  { key: "orders", slug: "ordenes", permissions: ["orders.history"] },
  // 3.2: la facturación electrónica (quien ve facturas o envía al SRI).
  {
    key: "invoicing",
    slug: "facturacion",
    permissions: ["invoices.view", "invoices.send"],
  },
];

/** Sección futura por su segmento, o `null` si no existe (→ 404 del panel). */
export function pendingGerenciaSection(slug: string): GerenciaSection | null {
  return GERENCIA_SECTIONS.find((s) => s.slug === slug && s.phase) ?? null;
}

/** Pestaña por su segmento, o `null`. */
export function gerenciaSection(slug: string): GerenciaSection | null {
  return GERENCIA_SECTIONS.find((s) => s.slug === slug) ?? null;
}

/** true si la pestaña se abre para esta persona (G03). */
export function gerenciaTabOpens(access: PanelAccess, section: GerenciaSection): boolean {
  return access.admin || (section.permissions ?? []).some((p) => can(access, p));
}

/** La primera pestaña que la persona puede abrir (su entrada a Gerencia). */
export function gerenciaHome(access: PanelAccess): string | null {
  const first = GERENCIA_SECTIONS.find((s) => !s.phase && gerenciaTabOpens(access, s));
  if (!first) return null;
  return first.slug ? `/admin/gerencia/${first.slug}` : "/admin/gerencia";
}
