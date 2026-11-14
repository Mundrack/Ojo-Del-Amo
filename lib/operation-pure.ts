/**
 * Claves de `app_settings` que edita Configuración → Operación (H11): la
 * ventana y el percentil de la sugerencia de preparación de Marketing; desde
 * 6.1, desde cuántas personas una reserva ve los especiales; y desde D98
 * (F-340) los días de la compra sugerida, que antes estaban en Configuración
 * → IA aunque son de inventario y ya no usan IA (DR24).
 * Módulo puro: lo leen la página (servidor) y el formulario (cliente).
 * Topes iguales a `validate_app_setting` (regla B12).
 */
export const OPERATION_KEYS = ["prep_window_weeks", "prep_percentile"] as const;
/** 6.1: la tarjeta «Reservas» de la misma pantalla. */
export const RESERVATION_KEYS = ["reservation_specials_min_people"] as const;
/** D98 (F-340): la tarjeta «Compra sugerida» (Marketing → Compras los usa). */
export const PURCHASE_KEYS = ["purchase_lead_days", "purchase_safety_days"] as const;

export type OperationKey =
  | (typeof OPERATION_KEYS)[number]
  | (typeof RESERVATION_KEYS)[number]
  | (typeof PURCHASE_KEYS)[number];
export type OperationValues = Partial<Record<OperationKey, string>>;

export const OPERATION_LIMITS: Record<OperationKey, { min: number; max: number }> = {
  prep_window_weeks: { min: 2, max: 26 },
  prep_percentile: { min: 50, max: 95 },
  reservation_specials_min_people: { min: 2, max: 50 },
  purchase_lead_days: { min: 1, max: 30 },
  purchase_safety_days: { min: 0, max: 30 },
};

/** Los valores de fábrica, los que siembran sus migraciones. */
export const OPERATION_DEFAULTS: Record<OperationKey, number> = {
  prep_window_weeks: 8,
  prep_percentile: 75,
  reservation_specials_min_people: 20,
  purchase_lead_days: 2,
  purchase_safety_days: 3,
};
