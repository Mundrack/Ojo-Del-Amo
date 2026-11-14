import { describe, expect, it } from "vitest";
import es from "@/messages/es.json";
import en from "@/messages/en.json";
import { migrationFiles, migrationText } from "./migraciones";

/**
 * F-90 (B6.5): cada cuenta del sistema (`ledger_roles`, Contabilidad → Plan
 * de cuentas) tiene su nombre en español y en inglés. Nueve roles de G13, G15
 * y R4 nacieron sin él: el panel mostraba la clave cruda
 * («admin.accounting.roles.keys…») y, en el celular, esa tira sin espacios
 * hacía deslizar la página de lado.
 */
function rolesFromMigrations(): Set<string> {
  const keys = new Set<string>();
  for (const file of migrationFiles) {
    const sql = migrationText(file);
    const inserts = sql.matchAll(
      /insert into public\.ledger_roles\s*\([^)]*\)\s*values([\s\S]*?)on conflict/gi
    );
    for (const block of inserts) {
      for (const m of block[1].matchAll(
        /\(\s*'([a-z0-9_]+)'\s*,\s*'(asset|liability|equity|income|expense)'/g
      ))
        keys.add(m[1]);
    }
  }
  return keys;
}

describe("los nombres de las cuentas del sistema (F-90)", () => {
  it("las migraciones traen los roles (la prueba no está vacía)", () => {
    expect(rolesFromMigrations().size).toBeGreaterThan(50);
  });

  it("cada rol tiene su nombre en español y en inglés", () => {
    const roles = [...rolesFromMigrations()];
    const esKeys = Object.keys(es.admin.accounting.roles.keys);
    const enKeys = Object.keys(en.admin.accounting.roles.keys);
    expect(
      roles.filter((r) => !esKeys.includes(r)),
      "es"
    ).toEqual([]);
    expect(
      roles.filter((r) => !enKeys.includes(r)),
      "en"
    ).toEqual([]);
  });
});
