import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { hrRecordsAnonymized, type HrAnonymized } from "@/lib/retention-pure";
import es from "@/messages/es.json";
import en from "@/messages/en.json";

/**
 * 8.2 (R6): la conservación anonimiza lo vencido de RRHH en vez de borrarlo.
 * Lo de la base lo prueba scripts/sql/verificar-rrhh-conservacion.sql; aquí,
 * que Configuración → Datos lea las mismas claves que devuelve la base y
 * sume bien.
 */
const MIGRATION = readFileSync(
  "supabase/migrations/20261016180000_rrhh_conservacion.sql",
  "utf8"
);

describe("la conservación de RRHH en Configuración → Datos (8.2)", () => {
  it("las claves de la pantalla son las que devuelve hr_anonymize_expired", () => {
    const keys: (keyof HrAnonymized)[] = [
      "health",
      "employees",
      "slips",
      "terminations",
      "profit_lines",
    ];
    const result = MIGRATION.slice(
      MIGRATION.indexOf("return jsonb_build_object('health'")
    );
    for (const k of keys) expect(result).toContain(`'${k}'`);
  });

  it("suma roles, salidas y utilidades; lo que falta cuenta cero", () => {
    expect(hrRecordsAnonymized({ slips: 3, terminations: 1, profit_lines: 2 })).toBe(6);
    expect(hrRecordsAnonymized({ employees: 4, health: 2 })).toBe(0);
    expect(hrRecordsAnonymized({ error: "Falta el parámetro legal" })).toBe(0);
  });

  it("los textos existen en español e inglés con sus variables", () => {
    for (const m of [es, en]) {
      const s = m.admin.config.data.status;
      expect(s.hr_counts).toMatch(/\{employees\}.*\{health\}.*\{records\}/);
      expect(s.hr_failed).toContain("{error}");
    }
  });
});
