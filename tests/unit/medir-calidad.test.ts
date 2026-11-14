import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  countAdrs,
  failureStats,
  parsePlaywrightList,
  qualityTable,
  whitelistStats,
} from "../../scripts/medir-calidad-pure.mjs";

/**
 * B4.4 del plan de cierre: las cifras del modelo de calidad se miden con un
 * comando y su fecha. Se prueba la lectura de los registros del repositorio
 * con ejemplos chicos y con los archivos reales.
 */
describe("medir-calidad", () => {
  it("cuenta las fallas por gravedad y por estado, sin los matices", () => {
    const md = [
      "| ID | Fecha | Gravedad | Qué pasaba | Cómo | Arreglo | Estado |",
      "| --- | --- | --- | --- | --- | --- | --- |",
      "| F-01 | 12-oct | Media | algo | revisión | arreglo | cerrada |",
      "| F-02 | 13-oct | Alta (proceso) | algo | e2e | arreglo | cerrada (sin publicar) |",
      "| F-03 | 14-oct | Baja | algo | dueño | — | abierta hasta publicarla (pide permiso) |",
      "| F-04 | 15-oct | Baja | algo | dueño | — | mitigada |",
      "texto que no es fila",
    ].join("\n");
    expect(failureStats(md)).toEqual({
      total: 4,
      bySeverity: { media: 1, alta: 1, baja: 2 },
      byState: { cerrada: 2, abierta: 1, mitigada: 1 },
    });
  });

  it("con los archivos reales: hay fallas, decisiones y la lista blanca entera", () => {
    const fails = failureStats(readFileSync("docs/41-registro-de-fallas.md", "utf8"));
    expect(fails.total).toBeGreaterThan(70);
    expect(Object.keys(fails.bySeverity).sort()).toEqual(["alta", "baja", "media"]);
    expect(countAdrs(readFileSync("docs/09-decisiones.md", "utf8"))).toBeGreaterThan(40);
    const wl = whitelistStats(
      JSON.parse(readFileSync("scripts/funciones-publicas.json", "utf8"))
    );
    expect(wl.total).toBeGreaterThan(600);
    expect(wl.internal).toBeGreaterThan(0);
    // Lo que abre la API al público es poco: casi todo pide sesión o es interno.
    expect(wl.anon).toBeLessThan(wl.authenticated);
  });

  it("la lista blanca distingue anon, authenticated e internas", () => {
    expect(
      whitelistStats({
        funciones: {
          "a()": { roles: ["anon", "authenticated"] },
          "b()": { roles: ["authenticated"] },
          "c()": { roles: [] },
        },
      })
    ).toEqual({ total: 3, anon: 1, authenticated: 2, internal: 1 });
  });

  it("lee el total de Playwright y la cuenta de decisiones", () => {
    expect(parsePlaywrightList("…\nTotal: 236 tests in 66 files\n")).toEqual({
      tests: 236,
      files: 66,
    });
    expect(parsePlaywrightList("sin pruebas")).toBeNull();
    expect(countAdrs("## D1 · Una\ntexto\n## D45 · Otra\n## Otra cosa\n")).toBe(2);
  });

  it("la tabla lleva la fecha y cómo se midió cada cifra", () => {
    const md = qualityTable(
      [{ label: "Migraciones", value: 110, how: "archivos" }],
      "2026-10-23 14:05"
    );
    expect(md).toContain("# Medición de calidad · 2026-10-23 14:05 (Quito)");
    expect(md).toContain("| Migraciones | 110 | archivos |");
  });
});
