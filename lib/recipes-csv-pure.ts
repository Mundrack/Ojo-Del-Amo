/**
 * El CSV de las recetas (B10.2): lo lee y lo escribe sin saber de la carta ni
 * del inventario; el plan lo arma `lib/recipes-import-pure.ts`. Separador «;»
 * (lo que exporta Excel en español) o «,», con comillas y BOM. Puro: lo
 * prueba `tests/unit/recetas-importar.test.ts`.
 */

/** Una fila del CSV, con su número de línea para los mensajes. */
export interface RecipeCsvRow {
  line: number;
  dish: string;
  ingredient: string;
  quantity: string;
  target: string;
  /** F-133: la variante (Doble, Triple…); vacía, la receta del plato. */
  variant: string;
  /** F-133: «sí» si la fila es de lo que agrega el combo. */
  combo: string;
}

/** Los encabezados que se aceptan para cada columna. */
const HEADERS = {
  dish: ["plato"],
  ingredient: ["insumo", "ingrediente"],
  quantity: ["cantidad"],
  target: ["objetivo"],
  variant: ["variante"],
  combo: ["combo"],
} as const;
type Column = keyof typeof HEADERS;
/** Las columnas que pueden faltar. */
const OPTIONAL: readonly Column[] = ["target", "variant", "combo"];
/** Lo que vale como «sí» en la columna combo (y como «no»). */
const YES = new Set(["si", "x", "1", "combo", "true"]);
const NO = new Set(["", "no", "0", "false"]);

const QUOTE = '"';

/** El nombre para comparar: sin mayúsculas, tildes ni espacios de más. */
export function normalizeName(name: string): string {
  return name
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase()
    .replace(/\s+/g, " ")
    .trim();
}

/** Separa una línea respetando las comillas («"Papas, fritas"»). */
function splitLine(line: string, separator: string): string[] {
  const cells: string[] = [];
  let cell = "";
  let quoted = false;
  for (let i = 0; i < line.length; i++) {
    const char = line[i];
    if (char === QUOTE) {
      if (quoted && line[i + 1] === QUOTE) {
        cell += QUOTE;
        i++;
      } else quoted = !quoted;
    } else if (char === separator && !quoted) {
      cells.push(cell);
      cell = "";
    } else cell += char;
  }
  cells.push(cell);
  return cells.map((c) => c.trim());
}

/**
 * Lee el CSV: los encabezados plato, insumo (o ingrediente) y cantidad, y si
 * se quiere objetivo, variante y combo, en cualquier orden.
 */
export function parseRecipeCsv(text: string): { rows: RecipeCsvRow[]; errors: string[] } {
  const lines = text.replace(/^﻿/, "").split(/\r?\n/);
  const header = lines[0] ?? "";
  const separator = header.includes(";") ? ";" : ",";
  const names = splitLine(header, separator).map(normalizeName);
  const index = {} as Record<Column, number>;
  const errors: string[] = [];
  for (const column of Object.keys(HEADERS) as Column[]) {
    index[column] = names.findIndex((n) =>
      (HEADERS[column] as readonly string[]).includes(n)
    );
    if (index[column] < 0 && !OPTIONAL.includes(column))
      errors.push(`Falta la columna «${HEADERS[column][0]}» en la primera línea.`);
  }
  if (errors.length > 0) return { rows: [], errors };
  const rows: RecipeCsvRow[] = [];
  lines.slice(1).forEach((text, i) => {
    if (text.trim() === "") return;
    const cells = splitLine(text, separator);
    const at = (column: Column) =>
      index[column] >= 0 ? (cells[index[column]] ?? "") : "";
    rows.push({
      line: i + 2,
      dish: at("dish"),
      ingredient: at("ingredient"),
      quantity: at("quantity"),
      target: at("target"),
      variant: at("variant"),
      combo: at("combo"),
    });
  });
  return { rows, errors };
}

/** Una cantidad del CSV, con coma o punto decimal; null si no es un número mayor que 0. */
export function parseQuantity(raw: string): number | null {
  const value = Number(raw.trim().replace(",", "."));
  return raw.trim() !== "" && Number.isFinite(value) && value > 0 ? value : null;
}

/** La columna combo: true con «sí», false vacía o con «no»; null si no se entiende. */
export function parseCombo(raw: string): boolean | null {
  const value = normalizeName(raw);
  if (YES.has(value)) return true;
  if (NO.has(value)) return false;
  return null;
}

/** Una celda del CSV de salida, con comillas si las necesita. */
export function csvCell(value: string): string {
  return /[;"\n]/.test(value) ? `"${value.replace(/"/g, '""')}"` : value;
}
