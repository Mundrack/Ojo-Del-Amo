/**
 * El archivo de una declaración (G14b): el anexo RDEP (XML comprimido) o el
 * CSV de Salarios en Línea, armado con los datos congelados que entrega la
 * base (`compliance_filing_export`). Puro: lo usan la Edge Function
 * `compliance-files` (Deno) y las pruebas (Node). La base decide los montos;
 * aquí solo se escriben en el formato de cada entidad y se calcula la huella.
 */
import { buildRdepXml, rdepErrors, rdepFileName, type RdepEmployee } from "./rdep.ts";
import { buildMdtCsv, type MdtRow } from "./mdt-csv.ts";
import { zipSingle } from "./zip.ts";

/** Lo que devuelve `compliance_filing_export`. */
export interface FilingExport {
  id: string;
  kind: string;
  ruc: string;
  year: number;
  region: string | null;
  period_start: string;
  rows: unknown[];
  header_line: string | null;
  /** Cómo venía escrito el ejemplo del portal (el CSV sale igual; mdt-6). */
  encoding?: string | null;
  /** Presentada: el archivo guardado y su huella (se entrega tal cual). */
  stored_content?: string | null;
  stored_sha256?: string | null;
}

export type GeneratedFile =
  | {
      ok: true;
      name: string;
      mime: string;
      bytes: Uint8Array;
      /** El texto que se guarda (el XML o el CSV) y su huella. */
      content: string;
      sha256: string;
    }
  | { ok: false; error: string; message: string; details: string[] };

const MDT_KINDS: Record<string, string> = {
  mdt_d13_registration: "decimotercera",
  mdt_d14_registration: "decimocuarta",
  mdt_profit_sharing_registration: "utilidades",
};

/** La huella SHA-256 en hexadecimal de los bytes (Web Crypto: Deno y Node). */
export async function sha256Hex(bytes: Uint8Array): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", Uint8Array.from(bytes));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** Las codificaciones de un archivo guardado (la que reproduce su huella). */
const ENCODINGS = ["windows-1252", "utf-8", "utf-8-bom"] as const;
const UTF8_BOM = [0xef, 0xbb, 0xbf];
const UNKNOWN_CHAR = 63; // «?»
const BYTE_LIMIT = 256;

/** Los caracteres de Windows-1252 que no son de ISO-8859-1 (bytes 0x80 a 0x9F). */
const CP1252: Record<string, number> = {
  "€": 0x80,
  "‚": 0x82,
  ƒ: 0x83,
  "„": 0x84,
  "…": 0x85,
  "†": 0x86,
  "‡": 0x87,
  ˆ: 0x88,
  "‰": 0x89,
  Š: 0x8a,
  "‹": 0x8b,
  Œ: 0x8c,
  Ž: 0x8e,
  "‘": 0x91,
  "’": 0x92,
  "“": 0x93,
  "”": 0x94,
  "•": 0x95,
  "–": 0x96,
  "—": 0x97,
  "˜": 0x98,
  "™": 0x99,
  š: 0x9a,
  "›": 0x9b,
  œ: 0x9c,
  ž: 0x9e,
  Ÿ: 0x9f,
};

/**
 * El texto en los bytes de una codificación: la del ejemplo del portal para
 * el CSV (UTF-8, con BOM o sin ella, o Windows-1252) y Windows-1252 para el
 * XML del SRI, que solo lleva ASCII (mdt-6).
 */
export function encodeText(
  text: string,
  encoding: string | null | undefined
): Uint8Array {
  if (encoding === "utf-8" || encoding === "utf-8-bom") {
    const body = new TextEncoder().encode(text);
    if (encoding === "utf-8") return body;
    const out = new Uint8Array(UTF8_BOM.length + body.length);
    out.set(UTF8_BOM);
    out.set(body, UTF8_BOM.length);
    return out;
  }
  return Uint8Array.from(text, (ch) => {
    const code = ch.charCodeAt(0);
    return CP1252[ch] ?? (code < BYTE_LIMIT ? code : UNKNOWN_CHAR);
  });
}

/** El nombre del CSV: el año que muestra la pantalla (el del fin del periodo; mdt-11). */
function mdtFileName(exp: FilingExport): string {
  const region = exp.region ? `-${exp.region}` : "";
  return `${MDT_KINDS[exp.kind]}-${exp.year}${region}-${exp.ruc}.csv`;
}

/**
 * El archivo de una declaración presentada, tal como se guardó (D38): no se
 * vuelve a armar, así que no cambia aunque cambien el encabezado del portal,
 * el RUC o el armado. Se comprueba su huella.
 */
export async function storedFilingFile(exp: FilingExport): Promise<GeneratedFile> {
  const content = exp.stored_content ?? "";
  // La codificación con que se guardó es la que reproduce su huella (el
  // encabezado del portal pudo cambiar después).
  let xmlBytes: Uint8Array | null = null;
  for (const encoding of ENCODINGS) {
    const candidate = encodeText(content, encoding);
    if (content && (await sha256Hex(candidate)) === exp.stored_sha256) {
      xmlBytes = candidate;
      break;
    }
  }
  const sha = exp.stored_sha256 ?? "";
  if (!xmlBytes)
    return {
      ok: false,
      error: "invalid_state",
      message: "El archivo guardado no coincide con su huella.",
      details: [],
    };
  if (exp.kind === "sri_rdep") {
    const name = rdepFileName({ ruc: exp.ruc, year: exp.year });
    return {
      ok: true,
      name: name.replace(/\.xml$/, ".zip"),
      mime: "application/zip",
      bytes: zipSingle(name, xmlBytes),
      content,
      sha256: sha,
    };
  }
  return {
    ok: true,
    name: mdtFileName(exp),
    mime: "text/csv",
    bytes: xmlBytes,
    content,
    sha256: sha,
  };
}

export async function generateFilingFile(exp: FilingExport): Promise<GeneratedFile> {
  if (exp.kind === "sri_rdep") {
    const input = {
      ruc: exp.ruc,
      year: exp.year,
      employees: exp.rows as RdepEmployee[],
    };
    const details = rdepErrors(input);
    if (details.length > 0)
      return {
        ok: false,
        error: "invalid_file",
        message: "El anexo tiene datos que el esquema del SRI no acepta.",
        details,
      };
    const xml = buildRdepXml(input);
    const name = rdepFileName(input);
    const xmlBytes = encodeText(xml, "windows-1252");
    return {
      ok: true,
      name: name.replace(/\.xml$/, ".zip"),
      mime: "application/zip",
      bytes: zipSingle(name, xmlBytes),
      content: xml,
      // La huella es la del XML tal como va dentro del ZIP.
      sha256: await sha256Hex(xmlBytes),
    };
  }
  const label = MDT_KINDS[exp.kind];
  if (label) {
    if (!exp.header_line)
      return {
        ok: false,
        error: "invalid_state",
        message: "Falta el encabezado del archivo de ejemplo del portal.",
        details: [],
      };
    const built = buildMdtCsv(exp.header_line, exp.rows as MdtRow[]);
    if (!built.csv && built.invalid.length > 0)
      return {
        ok: false,
        error: "invalid_file",
        message:
          "Hay datos con comas, comillas, saltos de línea o que empiezan con = + - @ (por ejemplo, el código sectorial de un cargo): corrígelos y vuelve a calcular.",
        details: built.invalid,
      };
    if (!built.csv)
      return {
        ok: false,
        error: "invalid_file",
        message: "El encabezado del portal tiene columnas que el sistema no reconoce.",
        details: built.unknown,
      };
    const bytes = encodeText(built.csv, exp.encoding);
    return {
      ok: true,
      name: mdtFileName(exp),
      mime: "text/csv",
      bytes,
      content: built.csv,
      // La huella es la de los bytes que se descargan (la codificación del ejemplo).
      sha256: await sha256Hex(bytes),
    };
  }
  return {
    ok: false,
    error: "invalid_input",
    message: "Esa declaración no tiene archivo.",
    details: [],
  };
}
