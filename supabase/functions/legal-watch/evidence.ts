// La copia privada de la evidencia del vigilante (G08): qué archivo es por
// sus primeros bytes (no por lo que dice quien lo sube), su ruta en el
// bucket `legal-evidence` y su tope de tamaño. Puro: lo prueba Vitest.

/** Lo más grande que se guarda (el PDF de un Registro Oficial con anexos). */
export const MAX_EVIDENCE_BYTES = 25 * 1024 * 1024;

/** Los tipos que se guardan, con su extensión. */
export const EVIDENCE_EXTENSIONS = ["pdf", "xlsx", "xls", "xsd", "xml"] as const;
export type EvidenceExt = (typeof EVIDENCE_EXTENSIONS)[number];

/** El tipo de un archivo por sus primeros bytes: PDF, xlsx (zip), xls (OLE) o XML. */
export function evidenceKind(bytes: Uint8Array): "pdf" | "zip" | "ole" | "xml" | null {
  const head = new TextDecoder("latin1").decode(bytes.slice(0, 8));
  if (head.startsWith("%PDF-")) return "pdf";
  if (bytes[0] === 0x50 && bytes[1] === 0x4b && bytes[2] === 0x03 && bytes[3] === 0x04)
    return "zip";
  if (bytes[0] === 0xd0 && bytes[1] === 0xcf && bytes[2] === 0x11 && bytes[3] === 0xe0)
    return "ole";
  const text = new TextDecoder("utf-8")
    .decode(bytes.slice(0, 64))
    .replace(/^\uFEFF/, "")
    .trimStart();
  return text.startsWith("<?xml") || text.startsWith("<xs:schema") ? "xml" : null;
}

/** ¿Los bytes son de la extensión que se dijo? */
export function matchesExtension(bytes: Uint8Array, ext: EvidenceExt): boolean {
  const kind = evidenceKind(bytes);
  if (ext === "pdf") return kind === "pdf";
  if (ext === "xlsx") return kind === "zip";
  if (ext === "xls") return kind === "ole";
  return kind === "xml";
}

/** La ruta de la copia: <fuente>/<sha256>.<ext>; null si algo no es válido. */
export function evidencePath(source: string, sha256: string, ext: string): string | null {
  if (!/^[a-z0-9_]{2,40}$/.test(source) || !/^[0-9a-f]{64}$/.test(sha256)) return null;
  if (!(EVIDENCE_EXTENSIONS as readonly string[]).includes(ext)) return null;
  return `${source}/${sha256}.${ext}`;
}
