/**
 * CSV de Salarios en Línea del Ministerio de Trabajo (G14b): décimo tercero,
 * décimo cuarto y utilidades. El encabezado es el del archivo de ejemplo que
 * el contador baja del portal (no se publica fuera): se copia byte a byte y
 * cada columna se reconoce por su nombre. Una columna desconocida bloquea el
 * archivo y se nombra. Reglas del manual (IT-GET-GTE-REC-01):
 *   · nombres y apellidos en mayúsculas, sin tildes ni ñ y sin espacios al
 *     inicio; extranjeros con #UIO delante del pasaporte;
 *   · punto decimal, sin separador de miles; enteros sin decimales;
 *   · ninguna celda de valor vacía (0); las marcas son «X» o vacías;
 *   · «Información MDT» siempre vacía; líneas con CRLF.
 * Puro: lo usan la Edge Function (Deno) y las pruebas (Node).
 */
import { normalizeName } from "./rdep.ts";

/** Lo que la base entrega por persona (`mdt_dataset`). */
export interface MdtRow {
  idType: "C" | "P";
  id: string;
  firstNames: string;
  lastNames: string;
  gender: "M" | "F" | null;
  sectoralCode: string | null;
  days: number;
  paymentType: "P" | "A" | "E";
  partTime: boolean;
  weeklyHours: number;
  disability: boolean;
  monthly: boolean;
  amount: number;
  dependents: number;
  withheld: number;
}

/** Cada campo del dato, con los nombres de columna que lo reconocen. */
const COLUMNS: {
  field: keyof MdtRow | "mdt_info";
  names: string[];
  kind: "text" | "int" | "money" | "flag";
}[] = [
  {
    field: "id",
    names: ["CEDULA", "CEDULA DE IDENTIDAD", "IDENTIFICACION"],
    kind: "text",
  },
  { field: "firstNames", names: ["NOMBRES", "NOMBRE"], kind: "text" },
  { field: "lastNames", names: ["APELLIDOS", "APELLIDO"], kind: "text" },
  { field: "gender", names: ["GENERO", "SEXO"], kind: "text" },
  { field: "sectoralCode", names: ["OCUPACION", "CODIGO SECTORIAL"], kind: "text" },
  { field: "days", names: ["DIAS LABORADOS", "DIAS TRABAJADOS"], kind: "int" },
  { field: "paymentType", names: ["TIPO DE PAGO", "TIPO PAGO"], kind: "text" },
  {
    field: "partTime",
    names: ["JORNADA PARCIAL PERMANENTE", "JORNADA PARCIAL"],
    kind: "flag",
  },
  {
    field: "weeklyHours",
    names: ["HORAS JORNADA PARCIAL", "HORAS SEMANALES", "HORAS"],
    kind: "int",
  },
  { field: "disability", names: ["DISCAPACIDAD", "DISCAPACITADO"], kind: "flag" },
  {
    field: "monthly",
    names: ["MENSUALIZA", "MENSUALIZA DECIMOS", "DECIMO MENSUALIZADO"],
    kind: "flag",
  },
  {
    field: "amount",
    names: [
      "VALOR",
      "VALOR DECIMO",
      "VALOR DECIMOTERCERA",
      "VALOR DECIMOCUARTA",
      "VALOR UTILIDADES",
      "UTILIDADES",
    ],
    kind: "money",
  },
  { field: "dependents", names: ["CARGAS", "CARGAS FAMILIARES"], kind: "int" },
  { field: "withheld", names: ["RETENCION JUDICIAL", "VALOR RETENCION"], kind: "money" },
  { field: "mdt_info", names: ["INFORMACION MDT"], kind: "text" },
];

/** El nombre de una columna sin tildes, en mayúsculas y con un solo espacio. */
export function columnKey(raw: string): string {
  return raw
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toUpperCase()
    .replace(/[^A-Z0-9]+/g, " ")
    .trim();
}

/** Separa una línea CSV con comas (las comillas agrupan). */
export function splitCsvLine(line: string): string[] {
  const out: string[] = [];
  let cell = "";
  let quoted = false;
  for (const ch of line) {
    if (ch === '"') quoted = !quoted;
    else if (ch === "," && !quoted) {
      out.push(cell);
      cell = "";
    } else cell += ch;
  }
  out.push(cell);
  return out;
}

const CRLF = "\r\n";
const money = (n: number) => (Number.isFinite(n) ? Number(n).toFixed(2) : "0");
const int = (n: number) => String(Math.round(Number.isFinite(n) ? n : 0));
const FOREIGN_PREFIX = "#UIO";

/** Una celda según su tipo (nunca vacía si es un valor). */
function cell(row: MdtRow, field: keyof MdtRow | "mdt_info", kind: string): string {
  if (field === "mdt_info") return "";
  if (field === "id") return row.idType === "P" ? `${FOREIGN_PREFIX}${row.id}` : row.id;
  if (field === "firstNames" || field === "lastNames")
    return normalizeName(row[field]).value;
  const v = row[field];
  if (kind === "flag") return v ? "X" : "";
  if (kind === "money") return money(Number(v ?? 0));
  if (kind === "int") return int(Number(v ?? 0));
  return v === null || v === undefined ? "" : String(v);
}

/** Una celda que correría las columnas o se volvería fórmula en una planilla. */
const UNSAFE_CELL = /[",\r\n]|^[=+\-@]/;

/**
 * El archivo: el encabezado tal cual llegó y una fila por persona. Si hay
 * columnas que no se reconocen, o una celda con comas, comillas, saltos de
 * línea o que empieza con = + - @ (seg-4), no se genera y se devuelven.
 */
export function buildMdtCsv(
  headerLine: string,
  rows: MdtRow[]
): { csv: string | null; unknown: string[]; invalid: string[] } {
  const header = headerLine.replace(/[\r\n]+$/, "");
  const cols = splitCsvLine(header).map((c) => c.trim().replace(/^"|"$/g, ""));
  const mapped = cols.map(
    (c) => COLUMNS.find((k) => k.names.includes(columnKey(c))) ?? null
  );
  const unknown = cols.filter((_, i) => mapped[i] === null);
  if (unknown.length > 0) return { csv: null, unknown, invalid: [] };
  const invalid: string[] = [];
  const lines = rows.map((r, i) =>
    mapped
      .map((m) => {
        const value = m ? cell(r, m.field, m.kind) : "";
        if (m && UNSAFE_CELL.test(value)) invalid.push(`${i}:${String(m.field)}`);
        return value;
      })
      .join(",")
  );
  if (invalid.length > 0) return { csv: null, unknown: [], invalid };
  return { csv: [header, ...lines].join(CRLF) + CRLF, unknown: [], invalid: [] };
}
