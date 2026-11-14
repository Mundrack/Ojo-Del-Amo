import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { dirname, join, relative, resolve, sep } from "node:path";
import { describe, expect, it } from "vitest";

/**
 * W6 (D107): la web pública no carga lo del panel. Mis pedidos abría la
 * factura con `lib/services/sri.ts`, que trae la reautenticación fuerte
 * (`strong-auth.ts`) y su cliente aislado (`isolated-auth.ts`) al paquete del
 * público; el registro leía los módulos con `lib/services/modules.ts`, que
 * también los trae. Ahora la factura sale de `invoice-files.ts` y los
 * interruptores de `module-switches.ts`. Esta guarda recorre las
 * importaciones (estáticas y `import()`, sin contar `import type`, que no
 * entra al paquete) desde la web pública y falla si alcanza uno de esos.
 */
const ROOT = process.cwd();
const PUBLIC_ROOTS = [
  "app/(public)",
  "components/public",
  "app/layout.tsx",
  "app/error.tsx",
  "app/global-error.tsx",
  "app/not-found.tsx",
];
const PANEL_ONLY = [
  "lib/services/strong-auth.ts",
  "lib/services/isolated-auth.ts",
  "lib/services/sri.ts",
  "lib/services/modules.ts",
];
const SPEC =
  /(?:import|export)\s[^"';]*?from\s+["']([^"']+)["']|import\(\s*["']([^"']+)["']\s*\)/g;
const TYPE_ONLY = /^\s*(?:import|export)\s+type\s/;
const EXTENSIONS = ["", ".ts", ".tsx", "/index.ts", "/index.tsx"];

function files(path: string): string[] {
  if (!statSync(path).isDirectory()) return [path];
  return readdirSync(path).flatMap((name) => {
    const child = join(path, name);
    if (statSync(child).isDirectory()) return files(child);
    return /\.tsx?$/.test(name) ? [child] : [];
  });
}

function resolveSpec(from: string, spec: string): string | null {
  let base: string;
  if (spec.startsWith("@/")) base = join(ROOT, spec.slice(2));
  else if (spec.startsWith(".")) base = resolve(dirname(from), spec);
  else return null;
  for (const ext of EXTENSIONS) {
    const path = base.replace(/\.tsx?$/, "") + ext;
    if (existsSync(path) && statSync(path).isFile()) return path;
  }
  return null;
}

const rel = (path: string) => relative(ROOT, path).split(sep).join("/");

/** Lo que alcanza la web pública, con el camino por el que llega. */
function reach(): Map<string, string | null> {
  const parent = new Map<string, string | null>();
  const queue = PUBLIC_ROOTS.flatMap((r) => files(join(ROOT, r)));
  for (const f of queue) parent.set(f, null);
  while (queue.length > 0) {
    const file = queue.shift() as string;
    for (const m of readFileSync(file, "utf8").matchAll(SPEC)) {
      if (TYPE_ONLY.test(m[0])) continue;
      const next = resolveSpec(file, m[1] ?? m[2]);
      if (next && !parent.has(next)) {
        parent.set(next, file);
        queue.push(next);
      }
    }
  }
  return parent;
}

function chain(parent: Map<string, string | null>, file: string): string {
  const out: string[] = [];
  for (let p: string | null | undefined = file; p; p = parent.get(p)) out.push(rel(p));
  return out.reverse().join(" -> ");
}

describe("la web pública no carga los servicios del panel (W6, D107)", () => {
  const parent = reach();
  const reached = [...parent.keys()].map(rel);

  it("ningún camino desde la web pública llega a la reautenticación ni al SRI del panel", () => {
    const found = [...parent.keys()]
      .filter((f) => PANEL_ONLY.includes(rel(f)))
      .map((f) => chain(parent, f));
    expect(found).toEqual([]);
  });

  it("la guarda recorre de verdad (Mis pedidos llega a su factura y el registro a los módulos)", () => {
    expect(reached).toContain("lib/services/invoice-files.ts");
    expect(reached).toContain("lib/services/module-switches.ts");
  });
});
