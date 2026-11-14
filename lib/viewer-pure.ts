import type { CartModifier, MenuComponent } from "@/lib/customization-pure";

/**
 * Visor 3D (H29, docs/14): lo puro de la vista despiezada y de qué capas se
 * ven con los cambios del cliente. Sin three ni React, para probarlo.
 */
export interface LayerOffset {
  x: number;
  y: number;
  z: number;
}
export type LayerOffsets = Record<string, Partial<LayerOffset>>;

/** La fila de `menu_item_models` que acompaña a un plato en la carta. */
export interface MenuItemModel {
  path: string;
  size_kb: number;
  layer_offsets: LayerOffsets;
}

/** Separación vertical entre capas al despiezar, en unidades del visor. */
export const EXPLODE_GAP = 0.35;
/** Peso máximo del GLB (el bucket también lo exige). */
const MAX_MODEL_KB = 1536;
export const MENU_MODELS_BUCKET = "menu-models";

/**
 * Platos servidos (5.2, docs/14): el recipiente se llama `plato` y nunca se
 * mueve ni se esconde; `ranura_1` y `ranura_2` marcan los lugares libres
 * donde van las porciones agregadas, y se esconden.
 */
export const BASE_NODE = "plato";
export const SLOT_NODES = ["ranura_1", "ranura_2"] as const;
/** Cuánto sube cada parte de un plato servido al separar, en unidades del visor. */
export const SERVED_GAP = 0.25;
/** El kit de porciones (tercera tanda del 3D), servido con la web. */
export const PORTIONS_KIT_URL = "/modelos/kit-porciones.glb";
/** Las piezas de ese kit, con su nombre exacto (el del nodo en el GLB). */
const PORTION_PIECES = [
  "papas_fritas",
  "papas_salteadas",
  "papas_cocinadas",
  "arroz",
  "vegetales_salteados",
  "ensalada",
  "chorizo",
  "seco_porcion",
] as const;

/** Las palabras de un nombre, en minúsculas y sin tildes: «Porción de seco» → porcion, de, seco. */
export function slugWords(text: string): string[] {
  return text
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase()
    .split(/[^a-z0-9]+/)
    .filter(Boolean);
}

/** ¿El modelo es un plato servido (tiene su recipiente) y no una hamburguesa por capas? */
export function isServedDish(nodeNames: readonly string[]): boolean {
  return nodeNames.includes(BASE_NODE);
}

/**
 * Las partes que no se ven por la opción elegida: la opción «fritas» se
 * dibuja con la parte que termina en «_fritas» (o se llama así), y las de
 * las otras opciones del plato se esconden. Sin opción elegida, ninguna.
 */
export function optionHiddenNodes(
  nodeNames: readonly string[],
  variantKeys: readonly string[],
  selectedKey: string | null
): Set<string> {
  const hidden = new Set<string>();
  if (!selectedKey) return hidden;
  const selected = slugWords(selectedKey).join("_");
  for (const key of variantKeys) {
    const k = slugWords(key).join("_");
    if (!k || k === selected) continue;
    for (const n of nodeNames) if (n === k || n.endsWith(`_${k}`)) hidden.add(n);
  }
  return hidden;
}

/**
 * La pieza del kit para algo agregado con «Agrégale»: la que tiene todas sus
 * palabras en el nombre del plato agregado (la de más palabras si hay
 * varias). «Chorizo cuencano (3 unidades)» → chorizo; «Porción de seco de
 * chivo» → seco_porcion. Sin pieza, null.
 */
export function portionPiece(
  itemName: string,
  pieces: readonly string[] = PORTION_PIECES
): string | null {
  const words = new Set(slugWords(itemName));
  let best: string | null = null;
  let bestWords = 0;
  for (const piece of pieces) {
    const pw = piece.split("_").filter(Boolean);
    if (pw.length > bestWords && pw.every((w) => words.has(w))) {
      best = piece;
      bestWords = pw.length;
    }
  }
  return best;
}

/** Lo agregado que cabe en el plato: una pieza por lugar libre, sin repetir. */
export function portionsForSlots(
  addonNames: readonly string[],
  pieces: readonly string[] = PORTION_PIECES
): string[] {
  const out: string[] = [];
  for (const name of addonNames) {
    if (out.length === SLOT_NODES.length) break;
    const piece = portionPiece(name, pieces);
    if (piece && !out.includes(piece)) out.push(piece);
  }
  return out;
}

/** Una caja alineada a los ejes: lo mínimo y lo máximo de cada eje. */
export interface Bounds {
  min: LayerOffset;
  max: LayerOffset;
}

/**
 * Cuánto se mueve una pieza del kit para quedar sobre su ranura: centrada en
 * X y Z, con su base a la altura de la ranura. Las dos cajas, en las
 * coordenadas del plato; el resultado se suma a la posición de la pieza. Los
 * modelos de GPT traen la posición en los vértices y no en el nodo (las
 * ranuras y las piezas tienen su origen en 0,0,0): por eso se miden las cajas
 * y no los orígenes (F-74 y F-75 de docs/41).
 */
export function portionOffset(slot: Bounds, piece: Bounds): LayerOffset {
  const mid = (b: Bounds, axis: "x" | "z") => (b.min[axis] + b.max[axis]) / 2;
  return {
    x: mid(slot, "x") - mid(piece, "x"),
    y: slot.max.y - piece.min.y,
    z: mid(slot, "z") - mid(piece, "z"),
  };
}

/** Al separar un plato servido, el recipiente se queda y cada parte sube lo mismo. */
export function servedExplodeOffsets(
  meshNames: readonly string[],
  gap: number = SERVED_GAP
): Record<string, LayerOffset> {
  const out: Record<string, LayerOffset> = {};
  for (const name of meshNames)
    out[name] = { x: 0, y: name === BASE_NODE ? 0 : gap, z: 0 };
  return out;
}

/** Cuánto se escala un modelo para que su lado mayor mida `target` en el visor. */
export function fitScale(
  size: { x: number; y: number; z: number },
  target: number
): number {
  const largest = Math.max(size.x, size.y, size.z);
  return largest > 0 ? target / largest : 1;
}

/** URL pública de un modelo a partir de su ruta en el bucket. */
export function modelUrl(supabaseUrl: string, path: string): string {
  return `${supabaseUrl.replace(/\/$/, "")}/storage/v1/object/public/${MENU_MODELS_BUCKET}/${path}`;
}

/**
 * A dónde se mueve cada malla al despiezar: el desplazamiento configurado
 * para su capa o, si no hay, hacia arriba según su orden (la primera malla,
 * la de más abajo, no se mueve). Los nombres van en el orden del archivo.
 */
export function explodeOffsets(
  meshNames: string[],
  offsets: LayerOffsets = {},
  gap: number = EXPLODE_GAP
): Record<string, LayerOffset> {
  const out: Record<string, LayerOffset> = {};
  meshNames.forEach((name, i) => {
    const custom = offsets[name];
    out[name] = custom
      ? { x: custom.x ?? 0, y: custom.y ?? 0, z: custom.z ?? 0 }
      : { x: 0, y: i * gap, z: 0 };
  });
  return out;
}

/**
 * Las capas que no se muestran con los cambios: las de los ingredientes
 * quitados; y las que sí se muestran aunque no vengan: las de los
 * agregados. Una capa sin ingrediente asociado siempre se ve.
 */
export function hiddenLayers(
  components: Pick<MenuComponent, "id" | "layer_key" | "default_included">[],
  modifiers: Pick<CartModifier, "component_id" | "action">[]
): Set<string> {
  const removed = new Set(
    modifiers.filter((m) => m.action === "remove").map((m) => m.component_id)
  );
  const added = new Set(
    modifiers.filter((m) => m.action === "add").map((m) => m.component_id)
  );
  const hidden = new Set<string>();
  for (const c of components) {
    if (!c.layer_key) continue;
    const visible = (c.default_included && !removed.has(c.id)) || added.has(c.id);
    if (!visible) hidden.add(c.layer_key);
  }
  return hidden;
}

/** ¿El archivo elegido es un GLB dentro del límite? Devuelve el motivo si no. */
export function modelFileError(
  name: string,
  size: number
): "format" | "too_large" | null {
  if (!/\.glb$/i.test(name)) return "format";
  if (size > MAX_MODEL_KB * 1024) return "too_large";
  return null;
}

/** Ruta dentro del bucket (`modelos/<uuid>.glb`) para un modelo nuevo. */
export function modelObjectPath(uuid: string): string {
  return `modelos/${uuid}.glb`;
}
