import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

/**
 * Lectura de las migraciones para las pruebas que comparan el código con la
 * base sin levantarla (T7, fila 2.5): siempre la ÚLTIMA definición de cada
 * función, no la primera migración que la trae (revisión adversaria,
 * unit-catalog-pinned-migration).
 */
const MIGRATIONS = "supabase/migrations";

/** Las migraciones en el orden en que se aplican. */
export const migrationFiles = readdirSync(MIGRATIONS)
  .filter((f) => f.endsWith(".sql"))
  .sort();

/** El texto de una migración por su nombre de archivo. */
export function migrationText(file: string): string {
  return readFileSync(join(MIGRATIONS, file), "utf8");
}

/**
 * Cuerpo de la última versión de una función: la migración más reciente que
 * la redefine, desde `create or replace function public.<name>(` (o
 * `create function`, la forma de una función que se borra y se vuelve a
 * crear porque cambia su tipo de retorno, como `daily_points` v9) hasta su
 * primer `revoke`. Lanza si ninguna migración la define.
 */
export function latestFunctionBody(name: string): string {
  const head = new RegExp(`create (?:or replace )?function public\\.${name}\\(`, "g");
  for (const file of [...migrationFiles].reverse()) {
    const sql = migrationText(file);
    const start = [...sql.matchAll(head)].at(-1)?.index;
    if (start === undefined) continue;
    const end = sql.indexOf("\nrevoke", start);
    return sql.slice(start, end < 0 ? undefined : end);
  }
  throw new Error(`No se encontró la función ${name} en las migraciones`);
}
