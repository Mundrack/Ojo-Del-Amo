import { describe, expect, it } from "vitest";
import es from "@/messages/es.json";
import en from "@/messages/en.json";
import { BILLING_RETENTION_YEARS } from "@/lib/legal";
import { RETENTION_KEYS, RETENTION_LIMITS } from "@/lib/retention-pure";
import { latestFunctionBody } from "./migraciones";

/**
 * F-368 (migración 20261030130000): el plazo de facturación de Configuración
 * → Datos no baja de 7 años, porque la factura se conserva al menos 7 años
 * por obligación tributaria (docs/22 §2.8). Los topes del formulario son los
 * de `validate_app_setting` (regla B12), leídos de su última versión; lo que
 * la base rechaza lo prueba `scripts/sql/verificar-cola-y-ajustes-con-bitacora.sql` §1.
 */
const VALIDATE = latestFunctionBody("validate_app_setting");

/** El rango `between N and M` de la rama de una clave en la base. */
function dbRange(key: string): { min: number; max: number } | null {
  const branch = new RegExp(
    `p_key (?:= '${key}'|in \\([^)]*'${key}'[^)]*\\)) then\\s+(?:--[^\\n]*\\n\\s*)*if [^\\n]*between (\\d+) and (\\d+)`
  ).exec(VALIDATE);
  return branch ? { min: Number(branch[1]), max: Number(branch[2]) } : null;
}

describe("los plazos de Configuración → Datos son los de la base (B12, F-368)", () => {
  it("los años de facturación van de 7 a 20: el mínimo es el plazo legal de la factura", () => {
    expect(RETENTION_LIMITS.billing_retention_years).toEqual({ min: 7, max: 20 });
    // El mínimo es el plazo legal que ya usa la web (lib/legal.ts), no otra cifra.
    expect(BILLING_RETENTION_YEARS).toBe(7);
  });

  it.each(RETENTION_KEYS.map((key) => [key]))(
    "%s: el mismo rango que validate_app_setting",
    (key) => {
      expect(dbRange(key), key).toEqual(RETENTION_LIMITS[key]);
    }
  );

  it("la base dice por qué no baja de 7, y el formulario también", () => {
    expect(VALIDATE).toContain(
      "'El plazo de facturación va de 7 a 20 años: la factura se conserva al menos 7 años por obligación tributaria.'"
    );
    for (const messages of [es, en]) {
      const hint = (messages.admin.config.data as Record<string, unknown>).billing_hint;
      expect(hint).toMatch(/\{min\}/);
      expect(hint).toMatch(/\{max\}/);
    }
  });
});
