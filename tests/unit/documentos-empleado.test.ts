import { describe, expect, it } from "vitest";
import {
  detectMime,
  sha256Hex,
  stripJpegMetadata,
  stripMetadata,
  stripPngMetadata,
} from "@/supabase/functions/_shared/files";

const bytes = (...xs: number[]) => Uint8Array.from(xs);
const ascii = (s: string) => Array.from(s, (c) => c.charCodeAt(0));

/** Un trozo PNG: largo (4), tipo (4), datos y un CRC falso (4). */
function pngChunk(type: string, data: number[]): number[] {
  const n = data.length;
  return [
    (n >>> 24) & 255,
    (n >>> 16) & 255,
    (n >>> 8) & 255,
    n & 255,
    ...ascii(type),
    ...data,
    0,
    0,
    0,
    0,
  ];
}

describe("Documentos del empleado (G10): revisión del archivo", () => {
  it("reconoce PDF, JPEG y PNG por sus primeros bytes, no por la extensión", () => {
    expect(detectMime(bytes(...ascii("%PDF-1.7")))).toBe("application/pdf");
    expect(detectMime(bytes(0xff, 0xd8, 0xff, 0xe0))).toBe("image/jpeg");
    expect(detectMime(bytes(0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a))).toBe(
      "image/png"
    );
    // Un texto con extensión .pdf no pasa.
    expect(detectMime(bytes(...ascii("hola, no soy un pdf")))).toBeNull();
    expect(detectMime(bytes(0xff))).toBeNull();
  });

  it("quita el EXIF (APP1) de un JPEG y deja la imagen igual", () => {
    const exif = [0xff, 0xe1, 0x00, 0x08, ...ascii("Exif"), 0x00, 0x00];
    const jfif = [0xff, 0xe0, 0x00, 0x04, 0x01, 0x02];
    const scan = [0xff, 0xda, 0x00, 0x02, 0x11, 0x22, 0x33, 0xff, 0xd9];
    const original = bytes(0xff, 0xd8, ...exif, ...jfif, ...scan);
    const clean = stripJpegMetadata(original);
    expect(Array.from(clean)).toEqual([0xff, 0xd8, ...jfif, ...scan]);
    expect(String.fromCharCode(...clean)).not.toContain("Exif");
  });

  it("quita los textos y el EXIF de un PNG y conserva los trozos de la imagen", () => {
    const signature = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
    const ihdr = pngChunk("IHDR", [0, 0, 0, 1, 0, 0, 0, 1, 8, 2, 0, 0, 0]);
    const text = pngChunk("tEXt", ascii("Author\0Ana Prueba"));
    const exif = pngChunk("eXIf", [1, 2, 3]);
    const idat = pngChunk("IDAT", [9, 9, 9]);
    const iend = pngChunk("IEND", []);
    const clean = stripPngMetadata(
      bytes(...signature, ...ihdr, ...text, ...exif, ...idat, ...iend)
    );
    expect(Array.from(clean)).toEqual([...signature, ...ihdr, ...idat, ...iend]);
  });

  it("un PDF queda igual; un archivo raro tampoco se rompe", () => {
    const pdf = bytes(...ascii("%PDF-1.4 contenido"));
    expect(stripMetadata(pdf, "application/pdf")).toBe(pdf);
    const broken = bytes(0xff, 0xd8, 0x00, 0x01);
    expect(stripJpegMetadata(broken)).toBe(broken);
  });

  it("la huella SHA-256 es la estándar", async () => {
    expect(await sha256Hex(bytes(...ascii("abc")))).toBe(
      "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    );
  });
});
