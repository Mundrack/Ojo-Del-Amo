import { describe, expect, it } from "vitest";
import {
  EMISSION_SEQUENCES,
  registerSequences,
  SRI_DIFFERENTIATED_CODE,
  SRI_PRODUCTION_ENVIRONMENT,
  SRI_TAX_RATE_CODES,
  SRI_TEST_ENVIRONMENT,
  taxRateForCode,
  visibleSequences,
  type EmissionPointStatus,
} from "@/lib/sri-config-pure";
import { latestFunctionBody } from "./migraciones";

/**
 * Configuración → Facturación (D77 y D78; F-311 y F-313): las reglas del
 * panel son gemelas de las de la base, leídas de la ÚLTIMA versión de cada
 * función en las migraciones: las cuatro claves de los secuenciales de
 * `save_sri_emission_point` y los pares de la Tabla 17 de
 * `save_tax_rate_period`. La base es la que manda; esto cuida que el panel
 * mande lo que ella lee y ofrezca lo que ella acepta.
 */
const EMISSION_POINT_SQL = latestFunctionBody("save_sri_emission_point");
const TAX_PERIOD_SQL = latestFunctionBody("save_tax_rate_period");

/** Una constante jsonb de una función SQL (`c_x constant jsonb := '{…}';`). */
function sqlJsonConstant(body: string, name: string): Record<string, unknown> {
  const m = new RegExp(`${name}\\s+constant jsonb := '([^']+)';`).exec(body);
  if (!m) throw new Error(`No está la constante ${name}`);
  return JSON.parse(m[1]) as Record<string, unknown>;
}

describe("los secuenciales de un punto de emisión (D77, F-311)", () => {
  it("las cuatro claves del panel son las que lee save_sri_emission_point, por ambiente y tipo", () => {
    const sql = sqlJsonConstant(EMISSION_POINT_SQL, "c_keys");
    const panel = Object.fromEntries(
      EMISSION_SEQUENCES.map((s) => [`${s.environment}-${s.docType}`, s.field])
    );
    expect(panel).toEqual(sql);
    expect(Object.keys(panel)).toHaveLength(4);
  });

  it("en producción se ven los dos de producción; en pruebas, los cuatro", () => {
    expect(visibleSequences(SRI_PRODUCTION_ENVIRONMENT).map((s) => s.field)).toEqual([
      "production_next_sequential",
      "production_credit_next_sequential",
    ]);
    expect(visibleSequences(SRI_TEST_ENVIRONMENT).map((s) => s.field)).toEqual(
      EMISSION_SEQUENCES.map((s) => s.field)
    );
  });

  it("arma los puntos de una caja: el código, si ya no cambia y los cuatro secuenciales", () => {
    const point = (
      environment: number,
      doc: string,
      next: number,
      emitted: boolean,
      register = "caja-1"
    ): EmissionPointStatus => ({
      cash_register_id: register,
      code: "002",
      environment,
      doc_type: doc,
      next_sequential: next,
      emitted,
    });
    const points = [
      point(1, "01", 1199, true),
      point(1, "04", 14, true),
      point(2, "01", 1, false),
      point(2, "04", 1, false),
      point(1, "01", 150, true, "web"),
    ];
    expect(registerSequences(points, "caja-1")).toEqual({
      code: "002",
      codeLocked: true,
      sequences: [
        { field: "next_sequential", next_sequential: 1199, emitted: true },
        { field: "credit_next_sequential", next_sequential: 14, emitted: true },
        { field: "production_next_sequential", next_sequential: 1, emitted: false },
        {
          field: "production_credit_next_sequential",
          next_sequential: 1,
          emitted: false,
        },
      ],
    });
    // Una caja nueva: sin código, nada fijo y los cuatro vacíos.
    expect(registerSequences(points, "caja-nueva")).toEqual({
      code: null,
      codeLocked: false,
      sequences: EMISSION_SEQUENCES.map((s) => ({
        field: s.field,
        next_sequential: null,
        emitted: false,
      })),
    });
    // Nada emitió: el código todavía cambia.
    expect(registerSequences([point(1, "01", 5, false)], "caja-1").codeLocked).toBe(
      false
    );
  });
});

describe("las tarifas de IVA por fecha (D78, F-313)", () => {
  it("la lista del panel es la Tabla 17 que acepta save_tax_rate_period", () => {
    expect(sqlJsonConstant(TAX_PERIOD_SQL, "c_table17")).toEqual(
      Object.fromEntries(SRI_TAX_RATE_CODES.map((c) => [c.code, c.rate]))
    );
    expect(TAX_PERIOD_SQL).toContain(
      `c_differentiated constant text := '${SRI_DIFFERENTIATED_CODE}';`
    );
  });

  it("el porcentaje de cada código; 6 y 7 son categorías del plato, no tarifas por fecha", () => {
    expect(taxRateForCode("4")).toBe(15);
    expect(taxRateForCode("8")).toBe(8);
    expect(taxRateForCode("0")).toBe(0);
    expect(taxRateForCode("10")).toBe(13);
    expect(taxRateForCode("6")).toBeNull();
    expect(taxRateForCode("7")).toBeNull();
    expect(taxRateForCode("")).toBeNull();
  });
});
