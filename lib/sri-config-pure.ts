/**
 * Configuración → Facturación (D77 y D78): las reglas puras del panel que son
 * gemelas de la base, para probarlas y mostrarlas. La base manda: valida y
 * guarda en `save_sri_emission_point` y `save_tax_rate_period` (migración
 * 20261029320000), y `tests/unit/facturacion-configuracion.test.ts` cuida que
 * estas listas sean las suyas.
 */

/** Ambientes del SRI (docs/22 §3.4): 1 pruebas y 2 producción. */
export const SRI_TEST_ENVIRONMENT = 1;
export const SRI_PRODUCTION_ENVIRONMENT = 2;

/**
 * Los cuatro secuenciales de un punto de emisión (D77, F-311): por ambiente
 * y tipo de comprobante (01 factura, 04 nota de crédito), con la clave que
 * los lleva a `save_sri_emission_point` y el texto del panel. Gemela de
 * `c_keys` de la migración 20261029320000 (prueba unitaria).
 */
export const EMISSION_SEQUENCES = [
  {
    environment: SRI_TEST_ENVIRONMENT,
    docType: "01",
    field: "next_sequential",
    label: "invoice_test",
  },
  {
    environment: SRI_TEST_ENVIRONMENT,
    docType: "04",
    field: "credit_next_sequential",
    label: "credit_test",
  },
  {
    environment: SRI_PRODUCTION_ENVIRONMENT,
    docType: "01",
    field: "production_next_sequential",
    label: "invoice_prod",
  },
  {
    environment: SRI_PRODUCTION_ENVIRONMENT,
    docType: "04",
    field: "production_credit_next_sequential",
    label: "credit_prod",
  },
] as const;
export type EmissionSequence = (typeof EMISSION_SEQUENCES)[number];

/**
 * Los secuenciales que muestra Configuración → Facturación: en producción,
 * los del ambiente 2; en pruebas, los cuatro, para fijar el primer número de
 * producción antes de pasar (F-311).
 */
export function visibleSequences(environment: number): readonly EmissionSequence[] {
  return environment === SRI_PRODUCTION_ENVIRONMENT
    ? EMISSION_SEQUENCES.filter((s) => s.environment === SRI_PRODUCTION_ENVIRONMENT)
    : EMISSION_SEQUENCES;
}

/** Un punto de emisión como lo trae la vista `sri_emission_point_status`. */
export interface EmissionPointStatus {
  cash_register_id: string | null;
  code: string | null;
  environment: number | null;
  doc_type: string | null;
  next_sequential: number | null;
  emitted: boolean | null;
}

/** Un secuencial de una caja: su clave, el número que sigue y si ya emitió. */
export interface RegisterSequence {
  field: EmissionSequence["field"];
  next_sequential: number | null;
  emitted: boolean;
}

/**
 * Los puntos de emisión de una caja para el panel: su código (el mismo en
 * los cuatro), si ya no cambia (alguno emitió) y sus cuatro secuenciales.
 */
export interface RegisterPoints {
  code: string | null;
  codeLocked: boolean;
  sequences: RegisterSequence[];
}

/**
 * Arma los puntos de una caja con lo que trae la vista: el código del de la
 * factura de pruebas (o del que haya) y, de los que no existen todavía, el
 * secuencial vacío.
 */
export function registerSequences(
  points: readonly EmissionPointStatus[],
  registerId: string
): RegisterPoints {
  const mine = points.filter((p) => p.cash_register_id === registerId);
  const slot = (s: EmissionSequence) =>
    mine.find((p) => p.environment === s.environment && p.doc_type === s.docType);
  return {
    code: (slot(EMISSION_SEQUENCES[0]) ?? mine[0])?.code ?? null,
    codeLocked: mine.some((p) => p.emitted === true),
    sequences: EMISSION_SEQUENCES.map((s) => ({
      field: s.field,
      next_sequential: slot(s)?.next_sequential ?? null,
      emitted: slot(s)?.emitted === true,
    })),
  };
}

/**
 * Los pares código–porcentaje de la Tabla 17 del SRI que puede tener una
 * tarifa por fecha (D78, docs/22 §2.2); 6 (no objeto) y 7 (exento) son
 * categorías del plato. Gemela de `c_table17` de la migración
 * 20261029320000 (prueba unitaria).
 */
export const SRI_TAX_RATE_CODES = [
  { code: "0", rate: 0 },
  { code: "2", rate: 12 },
  { code: "3", rate: 14 },
  { code: "4", rate: 15 },
  { code: "5", rate: 5 },
  { code: "8", rate: 8 },
  { code: "10", rate: 13 },
] as const;

/** El IVA diferenciado (8 %): solo en un periodo del catastro turístico (D78). */
export const SRI_DIFFERENTIATED_CODE = "8";

/** El porcentaje de un código de la Tabla 17, o null si no es una tarifa por fecha. */
export function taxRateForCode(code: string): number | null {
  return SRI_TAX_RATE_CODES.find((c) => c.code === code)?.rate ?? null;
}

/**
 * D110 (revisión visual del 3-nov, hallazgo 89): el nombre comercial del
 * emisor (el que sale en la factura) y el de Configuración → Negocio son dos
 * campos. El formulario del emisor propone el de Negocio si el suyo está
 * vacío y avisa cuando no coinciden (`differs`, con el de Negocio).
 */
export function issuerTradeName(
  issuerName: string | null | undefined,
  businessName: string
): { value: string; differs: string | null } {
  const own = issuerName?.trim() ?? "";
  const business = businessName.trim();
  return {
    value: own || business,
    differs: own !== "" && business !== "" && own !== business ? business : null,
  };
}
