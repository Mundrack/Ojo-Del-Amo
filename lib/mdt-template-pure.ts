/**
 * El encabezado del CSV de ejemplo de Salarios en Línea (G14b): se lee tal
 * cual llegó del portal, con su codificación, para que el archivo salga
 * igual y su huella sea la de lo que se descarga (revisión de G14b, mdt-6).
 */

/** Cómo venía escrito el archivo de ejemplo del portal (el CSV sale igual). */
export type TemplateEncoding = "windows-1252" | "utf-8" | "utf-8-bom";

const UTF8_BOM = [0xef, 0xbb, 0xbf];
const LINE_BREAKS = [0x0a, 0x0d];

/**
 * La primera línea del archivo de ejemplo y su codificación: UTF-8 (con la
 * marca BOM o sin ella) si los bytes lo son; si no, Windows-1252, como
 * guarda Excel en español (revisión de G14b, mdt-6).
 */
export function decodeHeader(bytes: Uint8Array): {
  line: string;
  encoding: TemplateEncoding;
} {
  const bom = UTF8_BOM.every((b, i) => bytes[i] === b);
  const body = bom ? bytes.subarray(UTF8_BOM.length) : bytes;
  const end = body.findIndex((b) => LINE_BREAKS.includes(b));
  const first = end === -1 ? body : body.subarray(0, end);
  try {
    const line = new TextDecoder("utf-8", { fatal: true }).decode(first);
    return { line, encoding: bom ? "utf-8-bom" : "utf-8" };
  } catch {
    return {
      line: new TextDecoder("windows-1252").decode(first),
      encoding: "windows-1252",
    };
  }
}
