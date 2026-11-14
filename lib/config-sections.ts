/**
 * Subpaneles de Configuración (H07, docs/21 R6): los de cada fase y los que
 * llegan con otra, que muestran «Se activa en Hxx». Módulo puro: lo usan la
 * navegación y la ruta dinámica `[seccion]`.
 */

/**
 * Los cuatro grupos de Configuración (fila 2.2 del plan de la fase 2), en el
 * orden en que se ven. Claves de `admin.config.groups.*`.
 */
export const CONFIG_GROUPS = ["business", "billing", "customers", "system"] as const;
export type ConfigGroup = (typeof CONFIG_GROUPS)[number];

export interface ConfigSection {
  /** Clave de `admin.config.nav.*`. */
  key: string;
  /** Segmento de la URL; vacío = `/admin/configuracion`. */
  slug: string;
  /** Grupo en el que se ve (fila 2.2). */
  group: ConfigGroup;
  /** Fase que lo activa; sin fase = ya existe. */
  phase?: string;
}

/**
 * En el orden en que se ven, grupo por grupo (reparto en `docs/07`,
 * «Pestañas del panel»):
 * - El negocio: lo que es el local y cómo trabaja (datos, sugerencia de
 *   preparación, motorizados y tarifa de envío).
 * - Cobros y facturas: cómo cobra (transferencias) y factura (SRI).
 * - Clientes: el programa de clientes frecuentes y los plazos de sus datos.
 * - Sistema: lo técnico (módulos, acceso, idiomas, claves y tareas solas).
 */
export const CONFIG_SECTIONS: ConfigSection[] = [
  { key: "business", slug: "", group: "business" },
  { key: "operations", slug: "operacion", group: "business" },
  { key: "shipping", slug: "envios", group: "business" },
  { key: "payments", slug: "pagos", group: "billing" },
  { key: "invoicing", slug: "facturacion", group: "billing" },
  { key: "marketing", slug: "marketing", group: "customers" },
  { key: "data", slug: "datos", group: "customers" },
  // 6.8 (2026-10-21): el tono de cada estado del seguimiento y la voz.
  { key: "notices", slug: "avisos", group: "customers" },
  { key: "modules", slug: "modulos", group: "system" },
  { key: "security", slug: "seguridad", group: "system" },
  { key: "languages", slug: "idiomas", group: "system" },
  { key: "integrations", slug: "integraciones", group: "system" },
  // B8.5 (2026-10-24): las claves de la IA, sus topes y su gasto.
  { key: "ai", slug: "ia", group: "system" },
  // Fila 2.5 (2026-10-15): las tareas automáticas de la base. Configuración
  // es solo del dueño (`settings.manage` sin personal, panel-sections-pure).
  { key: "automations", slug: "automatizaciones", group: "system" },
];

/** Grupo de una pestaña por su clave, o `undefined` si no existe. */
export function configGroupOf(key: string): ConfigGroup | undefined {
  return CONFIG_SECTIONS.find((s) => s.key === key)?.group;
}

/** Sección futura por su segmento, o `null` si no existe (→ 404 del panel). */
export function pendingSection(slug: string): ConfigSection | null {
  return CONFIG_SECTIONS.find((s) => s.slug === slug && s.phase) ?? null;
}
