import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

/**
 * Regla T9 (docs/00, H06e): `AGENTS.md` (lo que leen otras herramientas de
 * IA) es una copia idéntica de `CLAUDE.md`. Si divergen, un asistente
 * recibiría reglas viejas (hallazgo docs-vs-codigo-1 de docs/26).
 */
describe("AGENTS.md es idéntico a CLAUDE.md", () => {
  it("mismo contenido, byte a byte", () => {
    const claude = readFileSync("CLAUDE.md", "utf8").replace(/\r\n/g, "\n");
    const agents = readFileSync("AGENTS.md", "utf8").replace(/\r\n/g, "\n");
    expect(agents).toBe(claude);
  });
});
