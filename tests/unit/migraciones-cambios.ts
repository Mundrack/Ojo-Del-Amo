import { expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * Ayudantes para las pruebas de «la versión anterior con su cambio, y nada
 * más» (D83): cada migración que vuelve a crear una función parte de la
 * versión vigente y le aplica cambios exactos. Son los de
 * `contabilidad-norma.test.ts` (lote 1), en un módulo para no copiarlos otra
 * vez en cada archivo; los usa `contabilidad-recontra.test.ts` (D102, D104).
 */

/**
 * El cuerpo de una función en una migración dada, hasta su «end $$;». No
 * hasta el primer `revoke`, como `latestFunctionBody`: en una migración vieja
 * pueden venir otras funciones antes.
 */
export function bodyIn(file: string, name: string): string {
  const sql = migrationText(file);
  const start = sql.lastIndexOf(`create or replace function public.${name}(`);
  if (start < 0) throw new Error(`${file} no define ${name}`);
  const endMark = "\nend $$;";
  const end = sql.indexOf(endMark, start);
  return sql.slice(start, end < 0 ? undefined : end + endMark.length);
}

/** El código sin las líneas que son solo comentario y con los espacios juntos. */
export function code(sql: string): string {
  return sql
    .split("\n")
    .filter((line) => !/^\s*--/.test(line))
    .join("\n")
    .replace(/\s+/g, " ")
    .trim();
}

/** Cuántas veces aparece un texto en otro. */
export function count(text: string, part: string): number {
  return text.split(part).length - 1;
}

/** Las migraciones que definen la función, en orden. */
export function definitions(name: string): string[] {
  return migrationFiles.filter((f) =>
    migrationText(f).includes(`create or replace function public.${name}(`)
  );
}

/** La versión anterior con los reemplazos (cada uno una vez), en código normalizado. */
export function apply(previous: string, changes: [string, string][]): string {
  let out = code(previous);
  for (const [from, to] of changes) {
    expect(count(out, code(from)), from).toBe(1);
    out = out.replace(code(from), () => code(to));
  }
  return out;
}

/**
 * Una función: su versión anterior, la migración nueva y los cambios
 * exactos. La vigente es la de la migración nueva y viene justo después de
 * la anterior; el cuerpo nuevo es el anterior con los cambios, y nada más.
 * Con `next`, una migración posterior la vuelve a definir y tiene su propia
 * prueba (D83): esta fija el lugar de su versión en la cadena, como
 * `sameButChanges` de `contabilidad-norma.test.ts`.
 */
export function sameButChanges(
  name: string,
  previous: string,
  file: string,
  changes: [string, string][],
  next?: string
): void {
  if (next) {
    it(`${name}: la de ${file.slice(0, 14)} va justo después de la de ${previous.slice(0, 14)} y antes de la de ${next.slice(0, 14)} (D83)`, () => {
      const chain = definitions(name);
      const at = chain.indexOf(file);
      expect(at, `${file} no define ${name}`).toBeGreaterThan(0);
      expect(chain.slice(at - 1, at + 2)).toEqual([previous, file, next]);
    });
  } else {
    it(`${name}: la vigente es la de ${file.slice(0, 14)}, y la anterior la de ${previous.slice(0, 14)}`, () => {
      expect(definitions(name).slice(-2)).toEqual([previous, file]);
      expect(code(latestFunctionBody(name))).toBe(code(bodyIn(file, name)));
    });
  }
  it(`${name}: es la anterior con su cambio, y nada más`, () => {
    expect(code(bodyIn(file, name))).toBe(apply(bodyIn(previous, name), changes));
  });
}
