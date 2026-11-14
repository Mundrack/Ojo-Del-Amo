import { crc32 as nodeCrc32 } from "node:zlib";
import { describe, expect, it } from "vitest";
import { crc32, zipSingle } from "@/supabase/functions/compliance-files/zip";

const LOCAL_HEADER = 0x04034b50;
const END_OF_CENTRAL = 0x06054b50;

describe("ZIP del anexo (G14b)", () => {
  it("el CRC-32 es el de ZIP", () => {
    const bytes = new TextEncoder().encode("anexo de prueba áéí");
    expect(crc32(bytes)).toBe(nodeCrc32(bytes));
    expect(crc32(new Uint8Array())).toBe(0);
  });

  it("guarda un solo archivo sin comprimir, con su nombre, su tamaño y su CRC", () => {
    const data = new TextEncoder().encode("<rdep><anio>2026</anio></rdep>");
    const zip = zipSingle("RDEP-2026-9900000010001.xml", data);
    const view = new DataView(zip.buffer);
    expect(view.getUint32(0, true)).toBe(LOCAL_HEADER);
    expect(view.getUint16(8, true)).toBe(0);
    expect(view.getUint32(14, true)).toBe(nodeCrc32(data));
    expect(view.getUint32(18, true)).toBe(data.length);
    const nameLength = view.getUint16(26, true);
    expect(new TextDecoder().decode(zip.subarray(30, 30 + nameLength))).toBe(
      "RDEP-2026-9900000010001.xml"
    );
    expect(
      new TextDecoder().decode(
        zip.subarray(30 + nameLength, 30 + nameLength + data.length)
      )
    ).toBe("<rdep><anio>2026</anio></rdep>");
    expect(view.getUint32(zip.length - 22, true)).toBe(END_OF_CENTRAL);
    expect(view.getUint16(zip.length - 22 + 10, true)).toBe(1);
  });
});
