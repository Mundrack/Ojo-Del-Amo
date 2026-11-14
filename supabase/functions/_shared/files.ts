/**
 * Revisión de un archivo privado (G10 y G14a, docs/21): el tipo real por
 * sus primeros bytes (no por la extensión), quitar los metadatos de las
 * fotos (GPS, modelo del teléfono, fecha) y la huella SHA-256. Puro: lo usan
 * las Edge Functions de documentos y comprobantes (Deno) y las pruebas (Node).
 */

export type DocMime = "application/pdf" | "image/jpeg" | "image/png";

const PNG_SIGNATURE = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

/** El tipo por la firma de los primeros bytes, o null si no es PDF, JPEG ni PNG. */
export function detectMime(bytes: Uint8Array): DocMime | null {
  if (bytes.length >= 5 && String.fromCharCode(...bytes.subarray(0, 5)) === "%PDF-")
    return "application/pdf";
  if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff)
    return "image/jpeg";
  if (bytes.length >= 8 && PNG_SIGNATURE.every((b, i) => bytes[i] === b))
    return "image/png";
  return null;
}

/** Une varios trozos en un solo arreglo. */
function concat(parts: Uint8Array[]): Uint8Array {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of parts) {
    out.set(p, at);
    at += p.length;
  }
  return out;
}

/** Marcadores JPEG con metadatos: APP1 (EXIF y XMP) y APP13 (IPTC). */
const JPEG_METADATA = new Set([0xe1, 0xed]);
const JPEG_SOS = 0xda;

/**
 * Quita los segmentos de metadatos de un JPEG. Si el archivo no tiene la
 * forma esperada, lo devuelve igual (la revisión de tipo ya pasó).
 */
export function stripJpegMetadata(bytes: Uint8Array): Uint8Array {
  const parts: Uint8Array[] = [bytes.subarray(0, 2)];
  let i = 2;
  while (i + 4 <= bytes.length) {
    if (bytes[i] !== 0xff) return bytes;
    const marker = bytes[i + 1];
    if (marker === JPEG_SOS) {
      parts.push(bytes.subarray(i));
      return concat(parts);
    }
    const length = (bytes[i + 2] << 8) | bytes[i + 3];
    if (length < 2 || i + 2 + length > bytes.length) return bytes;
    if (!JPEG_METADATA.has(marker)) parts.push(bytes.subarray(i, i + 2 + length));
    i += 2 + length;
  }
  return bytes;
}

/** Trozos PNG que pueden llevar datos personales (EXIF y textos). */
const PNG_METADATA = new Set(["eXIf", "tEXt", "iTXt", "zTXt", "tIME"]);

/** Quita los trozos de metadatos de un PNG (los de la imagen quedan iguales). */
export function stripPngMetadata(bytes: Uint8Array): Uint8Array {
  const parts: Uint8Array[] = [bytes.subarray(0, 8)];
  let i = 8;
  while (i + 12 <= bytes.length) {
    const length =
      ((bytes[i] << 24) | (bytes[i + 1] << 16) | (bytes[i + 2] << 8) | bytes[i + 3]) >>>
      0;
    const end = i + 12 + length;
    if (end > bytes.length) return bytes;
    const type = String.fromCharCode(...bytes.subarray(i + 4, i + 8));
    if (!PNG_METADATA.has(type)) parts.push(bytes.subarray(i, end));
    i = end;
    if (type === "IEND") return concat(parts);
  }
  return bytes;
}

/** Los bytes sin metadatos según el tipo (un PDF queda igual). */
export function stripMetadata(bytes: Uint8Array, mime: DocMime): Uint8Array {
  if (mime === "image/jpeg") return stripJpegMetadata(bytes);
  if (mime === "image/png") return stripPngMetadata(bytes);
  return bytes;
}

/** Huella SHA-256 en hexadecimal (Web Crypto: igual en Deno y en Node). */
export async function sha256Hex(bytes: Uint8Array): Promise<string> {
  // slice(): una copia con su propio ArrayBuffer (lo que pide Web Crypto).
  const digest = await crypto.subtle.digest("SHA-256", bytes.slice());
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join(
    ""
  );
}
