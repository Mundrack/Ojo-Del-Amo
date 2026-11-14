/**
 * Pestañas de Marketing (H11, docs/21): las de esta fase y las que llegan
 * con otra, que muestran «Se activa en Hxx». Módulo puro: lo usan la
 * navegación y la ruta dinámica `[seccion]`, igual que Configuración.
 */
export interface MarketingSection {
  /** Clave de `admin.marketing.nav.*`. */
  key: string;
  /** Segmento de la URL; vacío = `/admin/marketing`. */
  slug: string;
  /** Fase que lo activa; sin fase = ya existe. */
  phase?: string;
}

export const MARKETING_SECTIONS: MarketingSection[] = [
  { key: "summary", slug: "" },
  { key: "items", slug: "platos" },
  { key: "heatmap", slug: "dias-horas" },
  { key: "explorer", slug: "explorador" },
  // H16 abre la pestaña con el registro en el local; H19 le suma el análisis.
  { key: "customers", slug: "clientes" },
  // H21: captura asistida y tablero; cobertura y compra sugerida.
  { key: "competition", slug: "competencia" },
  { key: "purchases", slug: "compras" },
  { key: "sectors", slug: "sectores" },
  // H23a: el panel del lote semanal; el cron y el correo llegan con H23b.
  { key: "content", slug: "contenido" },
];

/** Sección futura por su segmento, o `null` si no existe (→ 404 del panel). */
export function pendingMarketingSection(slug: string): MarketingSection | null {
  return MARKETING_SECTIONS.find((s) => s.slug === slug && s.phase) ?? null;
}
