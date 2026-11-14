/**
 * Un ZIP con un solo archivo, sin comprimir (método «stored»), para el anexo
 * RDEP que el SRI pide comprimido (G14b). Puro y sin dependencias: lo usan
 * la Edge Function (Deno) y las pruebas (Node).
 */

const LOCAL_HEADER = 0x04034b50;
const CENTRAL_HEADER = 0x02014b50;
const END_OF_CENTRAL = 0x06054b50;
const VERSION = 20;
/** Bit 11: el nombre va en UTF-8. */
const UTF8_FLAG = 0x0800;
const STORED = 0;
const DOS_DATE_1980 = 0x0021;

let table: Uint32Array | null = null;

/** CRC-32 (el de ZIP), con la tabla calculada una vez. */
export function crc32(bytes: Uint8Array): number {
  if (!table) {
    table = new Uint32Array(256);
    for (let n = 0; n < 256; n++) {
      let c = n;
      for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
      table[n] = c >>> 0;
    }
  }
  let crc = 0xffffffff;
  for (const b of bytes) crc = table[(crc ^ b) & 0xff] ^ (crc >>> 8);
  return (crc ^ 0xffffffff) >>> 0;
}

/** El ZIP con `name` y su contenido. */
export function zipSingle(name: string, data: Uint8Array): Uint8Array {
  const nameBytes = new TextEncoder().encode(name);
  const crc = crc32(data);
  const local = new DataView(new ArrayBuffer(30));
  local.setUint32(0, LOCAL_HEADER, true);
  local.setUint16(4, VERSION, true);
  local.setUint16(6, UTF8_FLAG, true);
  local.setUint16(8, STORED, true);
  local.setUint16(10, 0, true);
  local.setUint16(12, DOS_DATE_1980, true);
  local.setUint32(14, crc, true);
  local.setUint32(18, data.length, true);
  local.setUint32(22, data.length, true);
  local.setUint16(26, nameBytes.length, true);
  local.setUint16(28, 0, true);
  const central = new DataView(new ArrayBuffer(46));
  central.setUint32(0, CENTRAL_HEADER, true);
  central.setUint16(4, VERSION, true);
  central.setUint16(6, VERSION, true);
  central.setUint16(8, UTF8_FLAG, true);
  central.setUint16(10, STORED, true);
  central.setUint16(12, 0, true);
  central.setUint16(14, DOS_DATE_1980, true);
  central.setUint32(16, crc, true);
  central.setUint32(20, data.length, true);
  central.setUint32(24, data.length, true);
  central.setUint16(28, nameBytes.length, true);
  central.setUint32(42, 0, true);
  const localSize = 30 + nameBytes.length + data.length;
  const centralSize = 46 + nameBytes.length;
  const end = new DataView(new ArrayBuffer(22));
  end.setUint32(0, END_OF_CENTRAL, true);
  end.setUint16(8, 1, true);
  end.setUint16(10, 1, true);
  end.setUint32(12, centralSize, true);
  end.setUint32(16, localSize, true);
  const out = new Uint8Array(localSize + centralSize + 22);
  let at = 0;
  for (const part of [
    new Uint8Array(local.buffer),
    nameBytes,
    data,
    new Uint8Array(central.buffer),
    nameBytes,
    new Uint8Array(end.buffer),
  ]) {
    out.set(part, at);
    at += part.length;
  }
  return out;
}
