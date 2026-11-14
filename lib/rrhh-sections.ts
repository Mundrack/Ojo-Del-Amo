import { can, type PanelAccess } from "@/lib/panel-sections-pure";

/**
 * Pestañas de RRHH (bloque 11b, docs/21 y docs/25 §2): una por fase, con el
 * permiso que la abre al personal. Las que todavía no llegan muestran «Se
 * activa en Gxx». La base vuelve a decidir cada lectura.
 */
export interface RrhhSection {
  /** Clave de `admin.hr.nav.*`. */
  key: string;
  /** Segmento de la URL; vacío = `/admin/rrhh`. */
  slug: string;
  /** Fase que la activa; sin fase = ya existe. */
  phase?: string;
  /** Permisos que abren la pestaña (basta uno); el dueño, siempre. */
  permissions: readonly string[];
}

const PAYROLL = ["payroll.review", "payroll.approve"] as const;

export const RRHH_SECTIONS: RrhhSection[] = [
  { key: "staff", slug: "", permissions: ["hr.view", "hr.manage", ...PAYROLL] },
  { key: "documents", slug: "documentos", permissions: ["hr.manage", "hr.sensitive"] },
  { key: "schedules", slug: "horarios", permissions: ["hr.view", "hr.manage"] },
  { key: "payroll", slug: "nomina", permissions: [...PAYROLL] },
  // Vacaciones también para hr.view (días, sin su valor); salidas y utilidades piden nómina.
  { key: "annual", slug: "anual", permissions: [...PAYROLL, "hr.view", "hr.manage"] },
  { key: "filings", slug: "declaraciones", permissions: [...PAYROLL] },
];

/** true si la pestaña se abre para esta persona. */
export function rrhhTabOpens(access: PanelAccess, section: RrhhSection): boolean {
  return access.admin || section.permissions.some((p) => can(access, p));
}

/** Pestaña por su segmento, o `null`. */
export function rrhhSection(slug: string): RrhhSection | null {
  return RRHH_SECTIONS.find((s) => s.slug === slug) ?? null;
}

/** Pestaña futura por su segmento, o `null` (→ 404 del panel). */
export function pendingRrhhSection(slug: string): RrhhSection | null {
  return RRHH_SECTIONS.find((s) => s.slug === slug && s.phase) ?? null;
}
