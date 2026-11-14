import { existsSync, readFileSync, readdirSync } from "node:fs";
import { describe, expect, it } from "vitest";

/**
 * F-363 (lo que pedía la revisión E5 del 29-oct): lo que la matriz de
 * trazabilidad (docs/23) nombra en sus columnas «Código» y «Prueba» existe en
 * el repositorio, para que la tesis no cite un archivo que ya se borró (T2 de
 * docs/00: solo se documenta lo verificado). Va aparte de trazabilidad.test.ts,
 * que cuida los requisitos de docs/45 y no cambia.
 *
 * De cada celda se toma lo que va entre comillas invertidas:
 * - una marca de tiempo de 14 dígitos es una migración que empieza así;
 * - una ruta con «/» y extensión de código (o un patrón con `*` o `{…}`) existe
 *   tal cual o como el final de la ruta de un archivo («gerencia/ordenes/page.tsx»);
 * - una ruta sin extensión que empieza por una carpeta del código es una carpeta;
 * - un nombre suelto con extensión de código está en alguna de esas carpetas
 *   o en la raíz («next.config.ts»).
 * Lo demás (funciones, tablas, rutas de la web como «/admin/login», otros
 * documentos) no es un archivo de código y no se mira. Lo que empieza con «-»
 * es la terminación de un nombre ya dicho («-sri.sql»).
 */
const DOC23 = readFileSync(
  `docs/${readdirSync("docs").find((f) => f.startsWith("23-"))}`,
  "utf8"
);
const CODE_ROOTS = [
  "app",
  "components",
  "lib",
  "scripts",
  "supabase",
  "tests",
  "messages",
  "ai",
];
const CODE_EXT = /\.(?:ts|tsx|mjs|js|sql|json|css)$/;
const MIGRATION_STAMP = /^(\d{14})(?:_|$)/;
/** «archivo.ts:24», «archivo.ts:24-31» o «archivo.ts:24 y :94»: la línea no cuenta. */
const LINE_SUFFIX = /:\d[\d\s,:y-]*$/;

function walk(dir: string, out: string[]): string[] {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (entry.name === "node_modules" || entry.name === ".next") continue;
    const path = `${dir}/${entry.name}`;
    if (entry.isDirectory()) walk(path, out);
    else out.push(path);
  }
  return out;
}

const FILES = CODE_ROOTS.filter((root) => existsSync(root)).flatMap((root) =>
  walk(root, [])
);
const ROOT_FILES = readdirSync(".", { withFileTypes: true })
  .filter((entry) => entry.isFile())
  .map((entry) => entry.name);
const NAMES = new Set([...FILES.map((f) => f.split("/").at(-1) ?? ""), ...ROOT_FILES]);
const MIGRATIONS = readdirSync("supabase/migrations");

/** Un patrón con `*` o `{a,b}` como expresión regular sobre la ruta entera. */
function globToRegExp(pattern: string): RegExp {
  const escaped = pattern
    .replace(/[.+^$()|[\]\\]/g, "\\$&")
    .replace(/\*/g, "[^/]*")
    .replace(
      /\{([^}]*)\}/g,
      (_, options: string) => `(?:${options.split(",").join("|")})`
    );
  return new RegExp(`(?:^|/)${escaped}$`);
}

type Column = "Código" | "Prueba";
interface Cited {
  row: string;
  column: Column;
  text: string;
}

/** Lo citado entre comillas invertidas en una columna, fila por fila. */
function cited(column: Column): Cited[] {
  const found: Cited[] = [];
  let index = -1;
  for (const line of DOC23.split("\n")) {
    if (line.startsWith("| Id |")) {
      index = line
        .split("|")
        .map((c) => c.trim())
        .indexOf(column);
      continue;
    }
    const row = /^\| ([NR]\d+) \|/.exec(line)?.[1];
    if (!row || index < 0) continue;
    const cell = line.split("|")[index] ?? "";
    for (const match of cell.matchAll(/`([^`]+)`/g)) {
      found.push({ row, column, text: match[1].trim().replace(LINE_SUFFIX, "") });
    }
  }
  return found;
}

/** Por qué no se encuentra lo citado, o null si existe (o no es un archivo). */
function missing({ text }: Cited): string | null {
  if (text.startsWith("-") || MIGRATION_STAMP.test(text)) return null;
  const isPattern = /[*{]/.test(text);
  if (text.includes("/")) {
    if (CODE_EXT.test(text) || isPattern) {
      if (isPattern)
        return FILES.some((f) => globToRegExp(text).test(f)) ? null : "patrón";
      const found = existsSync(text) || FILES.some((f) => f.endsWith(`/${text}`));
      return found ? null : "ruta";
    }
    const root = text.split("/")[0];
    if (!CODE_ROOTS.includes(root)) return null;
    return existsSync(text) ? null : "carpeta";
  }
  if (!CODE_EXT.test(text)) return null;
  if (isPattern) {
    const rx = globToRegExp(text);
    return [...NAMES].some((name) => rx.test(name)) ? null : "patrón";
  }
  return NAMES.has(text) ? null : "nombre";
}

function report(column: Column): string[] {
  return cited(column)
    .map((c) => ({ c, why: missing(c) }))
    .filter(({ why }) => why !== null)
    .map(({ c, why }) => `${c.row} · ${c.column} · ${c.text} (${why})`);
}

describe("docs/23: lo que cita la matriz existe en el repositorio (F-363)", () => {
  it("lee las dos tablas, con sus columnas Código y Prueba", () => {
    const headers = DOC23.split("\n").filter((l) => l.startsWith("| Id |"));
    expect(headers).toHaveLength(2);
    for (const header of headers) {
      expect(header).toContain("| Código |");
      expect(header).toContain("| Prueba |");
    }
    expect(cited("Código").length).toBeGreaterThan(0);
    expect(cited("Prueba").length).toBeGreaterThan(0);
  });

  it("los archivos de la columna «Código» existen", () => {
    expect(report("Código")).toEqual([]);
  });

  it("los archivos de la columna «Prueba» existen", () => {
    expect(report("Prueba")).toEqual([]);
  });

  it("las migraciones citadas por su marca de tiempo existen", () => {
    const stamps = [...cited("Código"), ...cited("Prueba")]
      .map((c) => MIGRATION_STAMP.exec(c.text)?.[1])
      .filter((stamp): stamp is string => stamp !== undefined);
    expect(stamps.length).toBeGreaterThan(0);
    expect(stamps.filter((s) => !MIGRATIONS.some((m) => m.startsWith(s)))).toEqual([]);
  });
});
