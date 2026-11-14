import { describe, expect, it } from "vitest";
import {
  canMoveUnit,
  orgForest,
  orgTree,
  permitState,
  sortBranches,
  type Branch,
  type OrgUnit,
} from "@/lib/branches-pure";

const unit = (id: string, parent: string | null, name: string): OrgUnit => ({
  id,
  parent_id: parent,
  kind_id: "k",
  name,
  path: id,
});
const branch = (
  id: string,
  name: string,
  isDefault = false,
  orgUnitId: string | null = null
): Branch => ({
  id,
  legal_entity_id: "e",
  org_unit_id: orgUnitId,
  name,
  address: null,
  city: null,
  status: "active",
  is_default: isDefault,
  table_count: 9,
  web_orders: isDefault,
  lat: null,
  lng: null,
});

/** Ecuador → {Guayaquil, Quito → Norte}, en desorden a propósito. */
const UNITS = [
  unit("q", "ec", "Quito"),
  unit("ec", null, "Ecuador"),
  unit("n", "q", "Norte"),
  unit("g", "ec", "Guayaquil"),
];

describe("Sucursales (G02)", () => {
  it("los permisos se avisan 30 días antes y los vencidos cuentan los días pasados", () => {
    expect(permitState("2026-10-01", "2026-10-12")).toEqual({
      state: "expired",
      days: -11,
    });
    expect(permitState("2026-11-01", "2026-10-12")).toEqual({ state: "soon", days: 20 });
    expect(permitState("2026-11-11", "2026-10-12")).toEqual({ state: "soon", days: 30 });
    expect(permitState("2027-01-01", "2026-10-12").state).toBe("ok");
    expect(permitState(null, "2026-10-12")).toEqual({ state: "no_date", days: null });
  });

  it("el árbol sale en orden de lectura con su profundidad", () => {
    const tree = orgTree(UNITS);
    expect(tree.map((n) => `${n.depth}:${n.name}`)).toEqual([
      "0:Ecuador",
      "1:Guayaquil",
      "1:Quito",
      "2:Norte",
    ]);
  });

  it("la sucursal principal va primero", () => {
    expect(
      sortBranches([
        branch("b", "Norte"),
        branch("a", "Matriz", true),
        branch("c", "Centro"),
      ]).map((b) => b.name)
    ).toEqual(["Matriz", "Centro", "Norte"]);
  });
});

describe("Tablero del árbol (G02b)", () => {
  it("orgForest anida padre → hijos por nombre y cuelga las sucursales de su nivel", () => {
    const forest = orgForest(UNITS, [
      branch("s1", "Sucursal Norte", false, "n"),
      branch("s2", "Matriz", true, "q"),
      branch("s3", "Zona sur", false, "q"),
      branch("s4", "Por abrir"),
      branch("s5", "Huérfana", false, "no-existe"),
    ]);
    expect(forest.roots.map((r) => r.unit.name)).toEqual(["Ecuador"]);
    const [ecuador] = forest.roots;
    expect(ecuador.children.map((c) => c.unit.name)).toEqual(["Guayaquil", "Quito"]);
    expect(ecuador.branches).toEqual([]);
    const quito = ecuador.children[1];
    expect(quito.children.map((c) => c.unit.name)).toEqual(["Norte"]);
    expect(quito.branches.map((b) => b.name)).toEqual(["Matriz", "Zona sur"]);
    expect(quito.children[0].branches.map((b) => b.name)).toEqual(["Sucursal Norte"]);
    expect(forest.unassigned.map((b) => b.name)).toEqual(["Huérfana", "Por abrir"]);
  });

  it("orgForest sin niveles deja todo en «sin nivel»", () => {
    const forest = orgForest([], [branch("s1", "Matriz", true)]);
    expect(forest.roots).toEqual([]);
    expect(forest.unassigned.map((b) => b.name)).toEqual(["Matriz"]);
  });

  it("canMoveUnit acepta arriba de todo, un hermano y un id desconocido", () => {
    expect(canMoveUnit(UNITS, "q", null)).toBe(true);
    expect(canMoveUnit(UNITS, "q", "g")).toBe(true);
    expect(canMoveUnit(UNITS, "q", "no-existe")).toBe(true);
  });

  it("canMoveUnit rechaza el propio nivel y sus descendientes", () => {
    expect(canMoveUnit(UNITS, "q", "q")).toBe(false);
    expect(canMoveUnit(UNITS, "ec", "q")).toBe(false);
    expect(canMoveUnit(UNITS, "ec", "n")).toBe(false);
  });

  it("canMoveUnit no se queda en un ciclo si los datos ya vienen rotos", () => {
    const broken = [unit("a", "b", "A"), unit("b", "a", "B")];
    expect(canMoveUnit(broken, "x", "a")).toBe(true);
  });
});
