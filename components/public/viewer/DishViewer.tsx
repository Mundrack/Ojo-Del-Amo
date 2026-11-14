"use client";

import { Suspense, useEffect, useMemo, useRef } from "react";
import { Canvas, useFrame } from "@react-three/fiber";
import { Center, OrbitControls, useGLTF } from "@react-three/drei";
import { Box3, Matrix4, Vector3, type Object3D } from "three";
import {
  EXPLODE_GAP,
  PORTIONS_KIT_URL,
  SERVED_GAP,
  SLOT_NODES,
  explodeOffsets,
  fitScale,
  isServedDish,
  optionHiddenNodes,
  portionOffset,
  servedExplodeOffsets,
  type Bounds,
  type LayerOffset,
  type LayerOffsets,
} from "@/lib/viewer-pure";

/** El decodificador Draco se sirve desde `/public/draco/` (mismo origen, sin CDN). */
const DRACO_PATH = "/draco/";
/** Qué tan rápido se separan las capas (0–1 por cuadro). */
const EASE = 0.12;
/**
 * El lado mayor de cualquier modelo en el visor: los modelos llegan en metros
 * (un plato mide 0,37) o en otras unidades, y así la cámara los encuadra igual.
 */
const VIEW_SIZE = 2.2;
const SLOTS: readonly string[] = SLOT_NODES;

useGLTF.setDecoderPath(DRACO_PATH);

/** Las mallas del modelo y a dónde va cada una al despiezar. */
interface Layers {
  meshes: Object3D[];
  targets: Record<string, LayerOffset>;
}

/**
 * La posición de reposo de una malla, guardada una sola vez en `userData`:
 * drei cachea la escena por URL y el visor la mueve, así que no se puede
 * volver a leer de `position` al montar de nuevo.
 */
function restOf(m: Object3D): LayerOffset {
  const u = m.userData as { rest?: LayerOffset };
  if (!u.rest) u.rest = { x: m.position.x, y: m.position.y, z: m.position.z };
  return u.rest;
}

/** El tamaño del modelo en reposo, medido una sola vez (la misma razón que `restOf`). */
function sizeOf(scene: Object3D): Vector3 {
  const u = scene.userData as { size?: Vector3 };
  if (!u.size) u.size = new Box3().setFromObject(scene).getSize(new Vector3());
  return u.size;
}

/** Las mallas del plato (sin las porciones que el visor le pone encima). */
function meshesOf(scene: Object3D): Object3D[] {
  const meshes: Object3D[] = [];
  scene.traverse((o) => {
    if ((o as { isMesh?: boolean }).isMesh && !o.userData.portion) meshes.push(o);
  });
  return meshes;
}

/**
 * Recorre la escena: cada malla se llama como el `layer_key` de un
 * ingrediente o como una parte del plato servido (docs/14). Una hamburguesa
 * se separa por capas; un plato servido deja el recipiente y sube lo demás.
 * Las separaciones van en unidades del visor (se dividen por la escala). Las
 * mutaciones de three viven fuera del componente, donde el compilador de
 * React no las toma por estado.
 */
function collectLayers(scene: Object3D, offsets: LayerOffsets, fit: number): Layers {
  const meshes = meshesOf(scene);
  for (const m of meshes) restOf(m);
  const names = meshes.map((m) => m.name);
  return {
    meshes,
    targets: isServedDish(names)
      ? servedExplodeOffsets(names, SERVED_GAP / fit)
      : explodeOffsets(names, offsets, EXPLODE_GAP / fit),
  };
}

/** Esconde las capas quitadas, las opciones no elegidas y las ranuras. */
function showLayers(layers: Layers, hidden: ReadonlySet<string>): void {
  for (const m of layers.meshes)
    m.visible = !hidden.has(m.name) && !SLOTS.includes(m.name);
}

/** Acerca cada capa a su posición (animado, o de golpe con movimiento reducido). */
function moveLayers(layers: Layers, exploded: boolean, snap: boolean): void {
  for (const m of layers.meshes) {
    const rest = restOf(m);
    const t = layers.targets[m.name] ?? { x: 0, y: 0, z: 0 };
    const goalX = rest.x + (exploded ? t.x : 0);
    const goalY = rest.y + (exploded ? t.y : 0);
    const goalZ = rest.z + (exploded ? t.z : 0);
    if (snap) {
      m.position.set(goalX, goalY, goalZ);
    } else {
      m.position.x += (goalX - m.position.x) * EASE;
      m.position.y += (goalY - m.position.y) * EASE;
      m.position.z += (goalZ - m.position.z) * EASE;
    }
  }
}

/** Las porciones suben con el plato al separar (`gap` en unidades del modelo). */
function movePortions(
  copies: Object3D[],
  exploded: boolean,
  snap: boolean,
  gap: number
): void {
  for (const c of copies) {
    const goal = restOf(c).y + (exploded ? gap : 0);
    c.position.y = snap ? goal : c.position.y + (goal - c.position.y) * EASE;
  }
}

/** La caja de `object` en las coordenadas de `root` (la escena del plato o la del kit). */
function boxIn(root: Object3D, object: Object3D): Bounds {
  const box = new Box3()
    .setFromObject(object)
    .applyMatrix4(new Matrix4().copy(root.matrixWorld).invert());
  return { min: box.min, max: box.max };
}

/**
 * Pone una copia de cada pieza del kit sobre su ranura del plato; devuelve
 * las copias. Se miden las cajas, no los orígenes: en los modelos de GPT la
 * posición está en los vértices (`portionOffset`, F-74 y F-75).
 */
function placePortions(
  scene: Object3D,
  kit: Object3D,
  pieces: readonly string[]
): Object3D[] {
  scene.updateMatrixWorld(true);
  kit.updateMatrixWorld(true);
  const placed: Object3D[] = [];
  pieces.forEach((piece, i) => {
    const slot = scene.getObjectByName(SLOTS[i] ?? "");
    const source = kit.getObjectByName(piece);
    if (!slot || !source) return;
    const shift = portionOffset(boxIn(scene, slot), boxIn(kit, source));
    const copy = source.clone();
    copy.position.set(
      source.position.x + shift.x,
      source.position.y + shift.y,
      source.position.z + shift.z
    );
    copy.userData.portion = true;
    copy.userData.rest = { x: copy.position.x, y: copy.position.y, z: copy.position.z };
    scene.add(copy);
    placed.push(copy);
  });
  return placed;
}

/**
 * Las porciones agregadas («Agrégale», 5.2): del kit de porciones a los
 * lugares libres del plato. Solo se baja el kit si hay algo que poner.
 */
function Portions({
  scene,
  pieces,
  exploded,
  reducedMotion,
  fit,
}: {
  scene: Object3D;
  pieces: string[];
  exploded: boolean;
  reducedMotion: boolean;
  fit: number;
}) {
  const kit = useGLTF(PORTIONS_KIT_URL);
  const placed = useRef<Object3D[]>([]);
  useEffect(() => {
    const copies = placePortions(scene, kit.scene, pieces);
    placed.current = copies;
    return () => {
      for (const c of copies) scene.remove(c);
      placed.current = [];
    };
  }, [scene, kit, pieces]);
  useFrame(() => movePortions(placed.current, exploded, reducedMotion, SERVED_GAP / fit));
  return null;
}

/**
 * El modelo con sus capas, a la escala del visor. Al despiezar, cada capa se
 * desplaza a su posición (animada, o de golpe con movimiento reducido); las
 * capas escondidas no se dibujan. Un plato servido lleva además las
 * porciones agregadas en sus ranuras.
 */
function Model({
  url,
  exploded,
  hidden,
  offsets,
  reducedMotion,
  variantKeys,
  variantKey,
  portions,
}: ViewerProps) {
  const { scene } = useGLTF(url);
  const layers = useRef<Layers>({ meshes: [], targets: {} });
  const fit = useMemo(() => fitScale(sizeOf(scene), VIEW_SIZE), [scene]);
  const names = useMemo(() => meshesOf(scene).map((m) => m.name), [scene]);
  const served = isServedDish(names);
  const allHidden = useMemo(
    () => new Set([...hidden, ...optionHiddenNodes(names, variantKeys, variantKey)]),
    [hidden, names, variantKeys, variantKey]
  );

  useEffect(() => {
    layers.current = collectLayers(scene, offsets, fit);
    showLayers(layers.current, allHidden);
  }, [scene, offsets, fit, allHidden]);

  useFrame(() => moveLayers(layers.current, exploded, reducedMotion));

  return (
    <Center>
      <group scale={fit}>
        <primitive object={scene} />
        {served && portions.length > 0 && (
          <Suspense fallback={null}>
            <Portions
              scene={scene}
              pieces={portions}
              exploded={exploded}
              reducedMotion={reducedMotion}
              fit={fit}
            />
          </Suspense>
        )}
      </group>
    </Center>
  );
}

interface ViewerProps {
  url: string;
  exploded: boolean;
  hidden: Set<string>;
  offsets: LayerOffsets;
  reducedMotion: boolean;
  /** 5.2: las opciones del plato y la elegida (muestran su parte, papas_fritas). */
  variantKeys: string[];
  variantKey: string | null;
  /** 5.2: las piezas del kit de porciones para las ranuras (`portionsForSlots`). */
  portions: string[];
}

/** El lienzo: luces, órbita y el modelo; se carga diferido desde el selector. */
export default function DishViewer(props: ViewerProps) {
  return (
    <Canvas camera={{ position: [0, 1.2, 3], fov: 40 }} dpr={[1, 1.5]} frameloop="always">
      <ambientLight intensity={0.9} />
      <directionalLight position={[3, 4, 2]} intensity={1.1} />
      <Suspense fallback={null}>
        <Model {...props} />
      </Suspense>
      <OrbitControls enablePan={false} minDistance={1.5} maxDistance={6} />
    </Canvas>
  );
}
