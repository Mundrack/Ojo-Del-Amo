import { readFileSync, readdirSync } from "node:fs";
import { describe, expect, it } from "vitest";

/**
 * B9.5: la trazabilidad de la tesis, que se vigila sola. En docs/45, cada fila
 * de docs/23 (N y R) tiene su RF o RNF del anteproyecto, o está en la nota de
 * lo que no es un RF numerado (marketing y analítica), y ninguna fila citada
 * deja de existir. En docs/43, los casos de prueba son correlativos, nombran
 * un requisito y citan archivos que existen. En docs/44, la tabla tiene las
 * 40 subcaracterísticas de ISO/IEC 25010:2023, cada una con su estado.
 */
const DOC23 = readFileSync(
  `docs/${readdirSync("docs").find((f) => f.startsWith("23-"))}`,
  "utf8"
);
const DOC45 = readFileSync("docs/45-requisitos.md", "utf8");
const ROW = /\b([NR]\d+)\b/g;

const rows23 = new Set([...DOC23.matchAll(/^\| ([NR]\d+) \|/gm)].map((m) => m[1]));

function cited(): Set<string> {
  const ids = new Set<string>();
  for (const line of DOC45.split("\n")) {
    if (/^\| RN?F-0\d \|/.test(line)) {
      for (const m of line.split("|")[3].matchAll(ROW)) ids.add(m[1]);
    }
  }
  const outside = DOC45.split("## Lo que no es un RF numerado")[1].split("\n## ")[0];
  for (const m of outside.matchAll(ROW)) ids.add(m[1]);
  return ids;
}

describe("docs/45: cada fila de docs/23 tiene su requisito (B9.5)", () => {
  it("ninguna fila de docs/23 queda sin RF, RNF ni la nota", () => {
    const ids = cited();
    expect([...rows23].filter((id) => !ids.has(id))).toEqual([]);
  });

  it("toda fila citada existe en docs/23", () => {
    expect([...cited()].filter((id) => !rows23.has(id))).toEqual([]);
  });

  it("son los seis RF y los ocho RNF del anteproyecto", () => {
    const ids = [...DOC45.matchAll(/^\| (RN?F-0\d) \|/gm)].map((m) => m[1]);
    expect(ids).toEqual([
      "RF-01",
      "RF-02",
      "RF-03",
      "RF-04",
      "RF-05",
      "RF-06",
      "RNF-01",
      "RNF-02",
      "RNF-03",
      "RNF-04",
      "RNF-05",
      "RNF-06",
      "RNF-07",
      "RNF-08",
    ]);
  });
});

describe("docs/43: los casos de prueba numerados (B9.5)", () => {
  const DOC43 = readFileSync("docs/43-estrategia-de-pruebas.md", "utf8");
  const rows = DOC43.split("\n").filter((l) => l.startsWith("| CP-"));
  const requirements = new Set(
    [...DOC45.matchAll(/^\| (RN?F-0\d) \|/gm)].map((m) => m[1])
  );
  const files = new Set([
    ...readdirSync("tests/unit"),
    ...readdirSync("tests/e2e"),
    ...readdirSync("scripts/sql"),
    ...readdirSync("scripts"),
    ...readdirSync("scripts/carga"),
    ...readdirSync("lib"),
  ]);

  it("son correlativos y cada uno nombra un requisito de docs/45", () => {
    rows.forEach((row, i) => {
      const id = row.split("|")[1].trim();
      expect(id).toBe(`CP-${String(i + 1).padStart(2, "0")}`);
      const reqs = row.split("|")[2].match(/RN?F-0\d/g) ?? [];
      expect(reqs.length, id).toBeGreaterThan(0);
      for (const r of reqs) expect(requirements.has(r), `${id}: ${r}`).toBe(true);
    });
  });

  it("los archivos que citan existen", () => {
    const missing = rows.flatMap((row) =>
      [...row.matchAll(/`(?:[\w./-]*\/)?([\w.-]+\.(?:sql|ts|mjs))`/g)]
        .map((m) => m[1])
        .filter((f) => !files.has(f))
        .map((f) => `${row.split("|")[1].trim()}: ${f}`)
    );
    expect(missing).toEqual([]);
  });
});

describe("docs/44: las 40 subcaracterísticas de ISO/IEC 25010:2023 (B9.5)", () => {
  const DOC44 = readFileSync("docs/44-modelo-de-calidad.md", "utf8");
  const section = DOC44.split("## Las 40 subcaracterísticas")[1].split("\n## ")[0];
  const rows = section
    .split("\n")
    .filter(
      (l) =>
        l.startsWith("| ") && !l.startsWith("| Característica") && !l.startsWith("| ---")
    )
    .map((l) => l.split("|").map((c) => c.trim()));

  it("son 40 filas en las nueve características del modelo", () => {
    expect(rows).toHaveLength(40);
    expect(new Set(rows.map((r) => r[1])).size).toBe(9);
  });

  it("cada fila dice su estado: medida, en parte, sin medir o no aplica", () => {
    for (const r of rows) expect(["✅", "🟡", "⬜", "—"], r[2]).toContain(r.at(-2));
  });
});
