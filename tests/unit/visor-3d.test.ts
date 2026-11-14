import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  explodeOffsets,
  fitScale,
  hiddenLayers,
  isServedDish,
  modelFileError,
  modelObjectPath,
  modelUrl,
  optionHiddenNodes,
  portionOffset,
  portionPiece,
  portionsForSlots,
  servedExplodeOffsets,
  slugWords,
} from "@/lib/viewer-pure";
import { inspectGlb, MAX_MODEL_TRIANGLES, modelWarnings } from "@/lib/glb-pure";

/** Un archivo de tests/fixtures como ArrayBuffer (lo que da `File.arrayBuffer()`). */
function fixture(name: string): ArrayBuffer {
  const b = readFileSync(`tests/fixtures/${name}`);
  return b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength);
}

/** Visor 3D (H29): lo puro de la vista despiezada y de las capas. */
describe("explodeOffsets", () => {
  it("separa cada capa hacia arriba según su orden, salvo las configuradas", () => {
    expect(explodeOffsets(["pan_abajo", "carne", "pan_arriba"])).toEqual({
      pan_abajo: { x: 0, y: 0, z: 0 },
      carne: { x: 0, y: 0.35, z: 0 },
      pan_arriba: { x: 0, y: 0.7, z: 0 },
    });
    expect(explodeOffsets(["a", "b"], { b: { x: 1 } }, 0.5)).toEqual({
      a: { x: 0, y: 0, z: 0 },
      b: { x: 1, y: 0, z: 0 },
    });
  });
});

describe("hiddenLayers", () => {
  const components = [
    { id: "c1", layer_key: "lechuga", default_included: true },
    { id: "c2", layer_key: "huevo", default_included: false },
    { id: "c3", layer_key: null, default_included: true },
  ];
  it("esconde la capa de lo quitado y de lo opcional no agregado", () => {
    expect(Array.from(hiddenLayers(components, []))).toEqual(["huevo"]);
    expect(
      Array.from(hiddenLayers(components, [{ component_id: "c1", action: "remove" }]))
    ).toEqual(["lechuga", "huevo"]);
    expect(
      Array.from(hiddenLayers(components, [{ component_id: "c2", action: "add" }]))
    ).toEqual([]);
  });
});

describe("el archivo del modelo", () => {
  it("solo GLB dentro de 1,5 MB, con su ruta en el bucket y su URL pública", () => {
    expect(modelFileError("burger.glb", 1000)).toBeNull();
    expect(modelFileError("burger.gltf", 1000)).toBe("format");
    expect(modelFileError("burger.glb", 2 * 1024 * 1024)).toBe("too_large");
    expect(modelObjectPath("11111111-1111-4111-8111-111111111111")).toBe(
      "modelos/11111111-1111-4111-8111-111111111111.glb"
    );
    expect(modelUrl("https://x.supabase.co/", "modelos/a.glb")).toBe(
      "https://x.supabase.co/storage/v1/object/public/menu-models/modelos/a.glb"
    );
  });
});

/** 5.2 (22-oct): los platos servidos de la segunda tanda y el kit de porciones. */
describe("los platos servidos", () => {
  const PARRILLADA = [
    "plato",
    "pollo_parrilla",
    "papas_cocinadas",
    "papas_fritas",
    "verduras",
    "ranura_1",
    "ranura_2",
  ];

  it("un plato servido tiene su recipiente; una hamburguesa por capas, no", () => {
    expect(isServedDish(PARRILLADA)).toBe(true);
    expect(isServedDish(["pan_abajo", "carne", "pan_arriba"])).toBe(false);
  });

  it("la opción elegida muestra su parte y esconde la de las otras opciones", () => {
    const keys = ["cocinadas", "fritas"];
    expect(Array.from(optionHiddenNodes(PARRILLADA, keys, "cocinadas"))).toEqual([
      "papas_fritas",
    ]);
    expect(Array.from(optionHiddenNodes(PARRILLADA, keys, "fritas"))).toEqual([
      "papas_cocinadas",
    ]);
    expect(optionHiddenNodes(PARRILLADA, keys, null).size).toBe(0);
    // Las opciones de tamaño de una hamburguesa no tocan ninguna parte.
    expect(optionHiddenNodes(PARRILLADA, ["normal", "doble"], "doble").size).toBe(0);
  });

  it("lo agregado con «Agrégale» encuentra su pieza del kit por sus palabras", () => {
    expect(portionPiece("Papas fritas")).toBe("papas_fritas");
    expect(portionPiece("Chorizo cuencano (3 unidades)")).toBe("chorizo");
    expect(portionPiece("Porción de seco de chivo")).toBe("seco_porcion");
    expect(portionPiece("Ensalada fresca")).toBe("ensalada");
    expect(portionPiece("Vegetales salteados")).toBe("vegetales_salteados");
    expect(portionPiece("Huevo")).toBeNull();
  });

  it("caben dos porciones, una por ranura y sin repetir", () => {
    expect(
      portionsForSlots(["Huevo", "Arroz", "Arroz", "Papas salteadas", "Chorizo cuencano"])
    ).toEqual(["arroz", "papas_salteadas"]);
    expect(portionsForSlots([])).toEqual([]);
  });

  it("al separar, el recipiente se queda y lo demás sube; la escala encuadra cualquier modelo", () => {
    expect(servedExplodeOffsets(["plato", "arroz"], 0.2)).toEqual({
      plato: { x: 0, y: 0, z: 0 },
      arroz: { x: 0, y: 0.2, z: 0 },
    });
    expect(fitScale({ x: 0.375, y: 0.077, z: 0.25 }, 2.2)).toBeCloseTo(5.867, 3);
    expect(fitScale({ x: 0, y: 0, z: 0 }, 2.2)).toBe(1);
    expect(slugWords("Porción de Ñandú")).toEqual(["porcion", "de", "nandu"]);
  });
});

/** B1 del plan de cierre (23-oct): dónde cae cada porción y la revisión del modelo al subirlo. */
describe("las porciones caen en su ranura (F-74, F-75)", () => {
  // Las cajas reales de parrillada_pollo.glb (ranura_1) y kit_porciones.glb (papas_salteadas):
  // las dos con el origen del nodo en 0,0,0 y la posición en los vértices.
  const RANURA_1 = {
    min: { x: -0.136, y: 0.045, z: -0.093 },
    max: { x: -0.076, y: 0.047, z: -0.033 },
  };
  const PAPAS_SALTEADAS = {
    min: { x: 0.12, y: 0, z: -0.04 },
    max: { x: 0.22, y: 0.04, z: 0.04 },
  };

  it("la pieza se centra en la ranura en X y Z y se apoya encima", () => {
    const shift = portionOffset(RANURA_1, PAPAS_SALTEADAS);
    expect(shift.x).toBeCloseTo(-0.106 - 0.17, 6);
    expect(shift.y).toBeCloseTo(0.047, 6);
    expect(shift.z).toBeCloseTo(-0.063, 6);
    // Movida así, su centro queda sobre el de la ranura y su base a la altura de ella.
    const centroX = (PAPAS_SALTEADAS.min.x + PAPAS_SALTEADAS.max.x) / 2 + shift.x;
    expect(centroX).toBeCloseTo(-0.106, 6);
    expect(PAPAS_SALTEADAS.min.y + shift.y).toBeCloseTo(RANURA_1.max.y, 6);
  });

  it("una pieza ya centrada solo sube a la ranura", () => {
    const centrada = {
      min: { x: -0.05, y: 0, z: -0.05 },
      max: { x: 0.05, y: 0.05, z: 0.05 },
    };
    const enOrigen = {
      min: { x: -0.03, y: 0.02, z: -0.03 },
      max: { x: 0.03, y: 0.03, z: 0.03 },
    };
    expect(portionOffset(enOrigen, centrada)).toEqual({ x: 0, y: 0.03, z: 0 });
  });
});

describe("la revisión del modelo al subirlo (5.2)", () => {
  it("lee los nombres de las mallas y los triángulos del GLB", () => {
    expect(inspectGlb(fixture("hamburguesa.glb"))).toEqual({
      meshNames: ["pan_arriba", "carne"],
      triangles: 2,
    });
    expect(inspectGlb(fixture("plato-servido.glb"))).toEqual({
      meshNames: ["plato", "papas_cocinadas", "papas_fritas", "ranura_1", "ranura_2"],
      triangles: 5,
    });
  });

  it("lo que no es un GLB 2.0 no pasa", () => {
    expect(inspectGlb(new ArrayBuffer(0))).toBeNull();
    expect(
      inspectGlb(new TextEncoder().encode("no soy un modelo, solo texto").buffer)
    ).toBeNull();
    const roto = fixture("hamburguesa.glb").slice(0, 30);
    expect(inspectGlb(roto)).toBeNull();
  });

  it("avisa sin partes para separar, plato sin ranuras y muchos triángulos", () => {
    expect(modelWarnings({ meshNames: ["pan_arriba", "carne"], triangles: 2 })).toEqual(
      []
    );
    expect(
      modelWarnings({ meshNames: ["plato", "arroz", "ranura_1"], triangles: 10 })
    ).toEqual([]);
    expect(modelWarnings({ meshNames: ["Mesh_0"], triangles: 10 })).toEqual(["no_parts"]);
    expect(modelWarnings({ meshNames: ["plato", "arroz"], triangles: 10 })).toEqual([
      "no_slots",
    ]);
    expect(
      modelWarnings({ meshNames: ["pan_arriba"], triangles: MAX_MODEL_TRIANGLES + 1 })
    ).toEqual(["heavy"]);
    expect(
      modelWarnings({ meshNames: ["pan_arriba"], triangles: MAX_MODEL_TRIANGLES })
    ).toEqual([]);
  });
});
