import { readFileSync } from "node:fs";
import { join } from "node:path";

/**
 * Ancho y alto de un PNG o un WebP de `public/`, leídos de su cabecera (sin
 * dependencias). Lo usan las pruebas del logo y de las fotos de la portada.
 */
export function imageSize(url: string): { width: number; height: number } {
  const b = readFileSync(join("public", url));
  if (b.toString("ascii", 1, 4) === "PNG")
    return { width: b.readUInt32BE(16), height: b.readUInt32BE(20) };
  if (b.toString("ascii", 8, 12) !== "WEBP") throw new Error(`${url}: ni PNG ni WebP`);
  const chunk = b.toString("ascii", 12, 16);
  if (chunk === "VP8X")
    return { width: b.readUIntLE(24, 3) + 1, height: b.readUIntLE(27, 3) + 1 };
  if (chunk === "VP8L") {
    const bits = b.readUInt32LE(21);
    return { width: (bits & 0x3fff) + 1, height: ((bits >> 14) & 0x3fff) + 1 };
  }
  if (chunk !== "VP8 ") throw new Error(`${url}: WebP sin cabecera conocida`);
  return { width: b.readUInt16LE(26) & 0x3fff, height: b.readUInt16LE(28) & 0x3fff };
}
