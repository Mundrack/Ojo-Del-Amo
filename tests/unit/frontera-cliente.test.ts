import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";

/**
 * Un componente de servidor no puede importar valores (constantes, funciones)
 * de un módulo `"use client"`: en el build de producción llegan como
 * referencias de cliente, no como valores («RETENTION_KEYS is not iterable»
 * en Configuración → Datos, 2026-10-10). Solo se importa el componente por
 * defecto o tipos; lo compartido va en módulos puros (CLAUDE.md).
 */
const ROOT = process.cwd();
const SERVER_DIRS = ["app"];

function listFiles(dir: string, out: string[] = []): string[] {
  for (const entry of readdirSync(dir)) {
    const full = join(dir, entry);
    if (statSync(full).isDirectory()) listFiles(full, out);
    else if (/\.tsx?$/.test(entry)) out.push(full);
  }
  return out;
}

function isClientModule(path: string): boolean {
  return /^\s*(["'])use client\1/.test(readFileSync(path, "utf8"));
}

function resolveAlias(spec: string): string | null {
  if (!spec.startsWith("@/")) return null;
  const base = join(ROOT, spec.slice(2));
  for (const candidate of [base + ".tsx", base + ".ts", join(base, "index.tsx")]) {
    try {
      if (statSync(candidate).isFile()) return candidate;
    } catch {
      /* siguiente candidato */
    }
  }
  return null;
}

/** Importaciones con nombre de valores (sin `type`) desde un módulo cliente. */
function offendingImports(file: string): string[] {
  const code = readFileSync(file, "utf8");
  const out: string[] = [];
  const re =
    /import\s+(?:[A-Za-z_$][\w$]*\s*,\s*)?\{([^}]*)\}\s+from\s+["']([^"']+)["']/g;
  for (const match of code.matchAll(re)) {
    const [, names, spec] = match;
    if (/^import\s+type/.test(match[0])) continue;
    const target = resolveAlias(spec);
    if (!target || !isClientModule(target)) continue;
    const values = names
      .split(",")
      .map((n) => n.trim())
      .filter((n) => n && !n.startsWith("type "));
    if (values.length > 0) {
      out.push(
        `${relative(ROOT, file)} importa ${values.join(", ")} de ${spec} (módulo "use client")`
      );
    }
  }
  return out;
}

describe("frontera servidor/cliente", () => {
  it('ningún archivo de app/ importa valores con nombre de un módulo "use client"', () => {
    const problems: string[] = [];
    for (const dir of SERVER_DIRS) {
      for (const file of listFiles(join(ROOT, dir))) {
        if (isClientModule(file)) continue;
        problems.push(...offendingImports(file));
      }
    }
    expect(problems).toEqual([]);
  });
});
