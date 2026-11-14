import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

/**
 * B9.5: la tabla «Pendientes, por prioridad» de docs/41 tiene exactamente las
 * fallas que el registro no da por cerradas ni descartadas, cada una con su
 * prioridad. Así no se desincronizan cuando una cambia de estado.
 */
const DOC = readFileSync("docs/41-registro-de-fallas.md", "utf8");
const PRIORITIES = new Set(["P1", "P2", "P3"]);

function cells(line: string): string[] {
  return line.split("|").map((c) => c.trim());
}

/** Las filas del registro: id → estado (última columna). */
function registry(): Map<string, string> {
  const section = DOC.split("\n## Registro\n")[1].split("\n## ")[0];
  const rows = section.split("\n").filter((l) => l.startsWith("| F-"));
  return new Map(rows.map((l) => [cells(l)[1], cells(l).at(-2) ?? ""]));
}

/** Las filas de la tabla de pendientes: id → prioridad. */
function pending(): Map<string, string> {
  const section = DOC.split("\n## Pendientes, por prioridad (B9.5)\n")[1].split(
    "\n## "
  )[0];
  const rows = section.split("\n").filter((l) => l.startsWith("| F-"));
  return new Map(rows.map((l) => [cells(l)[1], cells(l)[2]]));
}

describe("docs/41: el registro y sus pendientes (B9.5)", () => {
  it("la tabla de pendientes tiene justo las fallas sin cerrar ni descartar", () => {
    const open = [...registry()]
      .filter(([, state]) => !/^(cerrada|descartada)/.test(state))
      .map(([id]) => id)
      .sort();
    expect([...pending().keys()].sort()).toEqual(open);
  });

  it("cada pendiente tiene prioridad P1, P2 o P3", () => {
    for (const [id, priority] of pending()) {
      expect(PRIORITIES.has(priority), `${id}: «${priority}»`).toBe(true);
    }
  });

  it("los ids del registro no se repiten", () => {
    const section = DOC.split("\n## Registro\n")[1].split("\n## ")[0];
    const ids = section
      .split("\n")
      .filter((l) => l.startsWith("| F-"))
      .map((l) => cells(l)[1]);
    expect(new Set(ids).size).toBe(ids.length);
  });
});
