/**
 * Arma un GLB mínimo y válido para las pruebas del visor 3D (H29), sin Draco.
 * Lo escribe donde se le pida (la e2e lo sube al bucket de modelos).
 *
 * - Sin opciones: una hamburguesa por capas, dos mallas con nombre
 *   (`pan_arriba` y `carne`), cada una un triángulo.
 * - Con `--servido`: un plato servido como los de GPT (5.2, docs/14): `plato`,
 *   `papas_cocinadas`, `papas_fritas`, `ranura_1` y `ranura_2`, con la
 *   posición en los vértices y el origen de cada nodo en 0,0,0 (así la e2e
 *   reproduce F-74: medir el origen pondría las porciones en el centro).
 *
 * Uso: node scripts/crear-glb-de-prueba.mjs [--servido] <salida.glb>
 */
import { writeFileSync } from "node:fs";

const args = process.argv.slice(2);
const served = args.includes("--servido");
const out = args.find((a) => !a.startsWith("--"));
if (!out) {
  console.error("uso: node scripts/crear-glb-de-prueba.mjs [--servido] <salida.glb>");
  process.exit(1);
}

/** Un triángulo a la altura pedida: 3 vértices (x, y, z) en float32. */
function triangle(y) {
  return new Float32Array([-0.5, y, 0, 0.5, y, 0, 0, y, 0.5]);
}

/** Un triángulo centrado en (x, z) a la altura y, de lado `half`·2. */
function triangleAt(x, y, z, half) {
  return new Float32Array([x - half, y, z - half, x + half, y, z - half, x, y, z + half]);
}

/** Medidas del plato servido de prueba (metros, como los de GPT): las ranuras de parrillada_pollo.glb. */
const SERVED = [
  { name: "plato", vertices: triangleAt(0, 0.046, 0, 0.18) },
  { name: "papas_cocinadas", vertices: triangleAt(0.065, 0.06, 0.045, 0.03) },
  { name: "papas_fritas", vertices: triangleAt(0.078, 0.065, 0.035, 0.045) },
  { name: "ranura_1", vertices: triangleAt(-0.106, 0.046, -0.063, 0.03) },
  { name: "ranura_2", vertices: triangleAt(0.104, 0.046, 0.065, 0.03) },
];
const BURGER = [
  { name: "pan_arriba", vertices: triangle(0.6) },
  { name: "carne", vertices: triangle(0.0) },
];

const meshes = served ? SERVED : BURGER;
const VERTEX_BYTES = meshes[0].vertices.byteLength;
const bin = Buffer.concat(meshes.map((m) => Buffer.from(m.vertices.buffer)));

/** Lo mínimo y lo máximo de cada eje de un triángulo. */
function bounds(v) {
  const axis = (i) => [v[i], v[i + 3], v[i + 6]];
  return {
    min: [0, 1, 2].map((i) => Math.min(...axis(i))),
    max: [0, 1, 2].map((i) => Math.max(...axis(i))),
  };
}

const gltf = {
  asset: { version: "2.0", generator: "crear-glb-de-prueba (El Ojo del Amo)" },
  scene: 0,
  scenes: [{ nodes: meshes.map((_, i) => i) }],
  nodes: meshes.map((m, i) => ({ name: m.name, mesh: i })),
  meshes: meshes.map((m, i) => ({
    name: m.name,
    primitives: [{ attributes: { POSITION: i }, material: 0 }],
  })),
  materials: [{ pbrMetallicRoughness: { baseColorFactor: [0.8, 0.6, 0.3, 1] } }],
  buffers: [{ byteLength: bin.length }],
  bufferViews: meshes.map((m, i) => ({
    buffer: 0,
    byteOffset: i * VERTEX_BYTES,
    byteLength: m.vertices.byteLength,
  })),
  accessors: meshes.map((m, i) => ({
    bufferView: i,
    componentType: 5126,
    count: 3,
    type: "VEC3",
    ...bounds(m.vertices),
  })),
};

/** Cada trozo del GLB va alineado a 4 bytes. */
function pad(buffer, fill) {
  const rest = (4 - (buffer.length % 4)) % 4;
  return rest ? Buffer.concat([buffer, Buffer.alloc(rest, fill)]) : buffer;
}
const json = pad(Buffer.from(JSON.stringify(gltf), "utf8"), 0x20);
const binary = pad(bin, 0x00);
const header = Buffer.alloc(12);
header.write("glTF", 0, "ascii");
header.writeUInt32LE(2, 4);
header.writeUInt32LE(12 + 8 + json.length + 8 + binary.length, 8);
const jsonHeader = Buffer.alloc(8);
jsonHeader.writeUInt32LE(json.length, 0);
jsonHeader.write("JSON", 4, "ascii");
const binHeader = Buffer.alloc(8);
binHeader.writeUInt32LE(binary.length, 0);
binHeader.writeUInt32LE(0x004e4942, 4);
writeFileSync(out, Buffer.concat([header, jsonHeader, json, binHeader, binary]));
console.log(`glb de prueba: ${out} (${meshes.length} mallas)`);
