import { BASE_NODE, SLOT_NODES } from "./viewer-pure";

/**
 * La revisión de un modelo 3D al subirlo (5.2, B1 del plan de cierre): se lee
 * el encabezado del GLB sin three, para avisar en el panel lo que conviene
 * revisar antes de mostrarlo en la web. No descarga nada ni impide subir.
 */

/**
 * Triángulos desde los que un modelo pesa en un celular. Propuesto en el plan
 * de cierre (B1.4) con los modelos de hoy (de 2 a 26 712 triángulos); se
 * ajusta con el primer modelo con texturas.
 */
export const MAX_MODEL_TRIANGLES = 50_000;
/** Las cuatro letras «glTF» y la marca del trozo JSON, leídas como enteros. */
const GLB_MAGIC = 0x46546c67;
const GLB_JSON_CHUNK = 0x4e4f534a;
const GLB_HEADER_BYTES = 20;
const VERTICES_PER_TRIANGLE = 3;

/** Lo que dice un GLB de sí mismo: los nombres de sus mallas y cuántos triángulos dibuja. */
export interface GlbSummary {
  meshNames: string[];
  triangles: number;
}

/**
 * Lee el encabezado JSON de un GLB sin three: los nodos con malla (su
 * nombre) y los triángulos (por sus índices, o vértices ÷ 3 sin índices;
 * Draco conserva esas cuentas). Null si no es un GLB 2.0.
 */
export function inspectGlb(buffer: ArrayBuffer): GlbSummary | null {
  if (buffer.byteLength < GLB_HEADER_BYTES) return null;
  const view = new DataView(buffer);
  if (view.getUint32(0, true) !== GLB_MAGIC || view.getUint32(4, true) !== 2) return null;
  const jsonLength = view.getUint32(12, true);
  if (view.getUint32(16, true) !== GLB_JSON_CHUNK) return null;
  if (GLB_HEADER_BYTES + jsonLength > buffer.byteLength) return null;
  type Gltf = {
    nodes?: { name?: string; mesh?: number }[];
    meshes?: {
      primitives?: { indices?: number; attributes?: { POSITION?: number } }[];
    }[];
    accessors?: { count?: number }[];
  };
  let gltf: Gltf;
  try {
    gltf = JSON.parse(
      new TextDecoder().decode(new Uint8Array(buffer, GLB_HEADER_BYTES, jsonLength))
    ) as Gltf;
  } catch {
    return null;
  }
  const count = (i: number | undefined) =>
    i === undefined ? 0 : (gltf.accessors?.[i]?.count ?? 0);
  const meshNames: string[] = [];
  let triangles = 0;
  for (const node of gltf.nodes ?? []) {
    if (node.mesh === undefined) continue;
    meshNames.push(node.name ?? "");
    for (const p of gltf.meshes?.[node.mesh]?.primitives ?? []) {
      const vertices =
        p.indices !== undefined ? count(p.indices) : count(p.attributes?.POSITION);
      triangles += Math.floor(vertices / VERTICES_PER_TRIANGLE);
    }
  }
  return { meshNames, triangles };
}

/** Lo que conviene revisar de un modelo antes de mostrarlo; no impide subirlo. */
export type ModelWarning = "no_parts" | "no_slots" | "heavy";

/**
 * Los avisos de un modelo (5.2): sin `plato` ni `pan_arriba` se verá entero,
 * sin separar; un plato servido sin ranuras no muestra lo de «Agrégale»; y
 * muchos triángulos pesan en un celular.
 */
export function modelWarnings(summary: GlbSummary): ModelWarning[] {
  const names = new Set(summary.meshNames);
  const warnings: ModelWarning[] = [];
  if (!names.has(BASE_NODE) && !names.has("pan_arriba")) warnings.push("no_parts");
  if (names.has(BASE_NODE) && !SLOT_NODES.some((s) => names.has(s)))
    warnings.push("no_slots");
  if (summary.triangles > MAX_MODEL_TRIANGLES) warnings.push("heavy");
  return warnings;
}
