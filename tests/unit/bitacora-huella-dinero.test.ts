import { describe, expect, it } from "vitest";
import { auditDetailParts, auditPermissionChange } from "@/lib/audit-pure";
import es from "@/messages/es.json";
import en from "@/messages/en.json";

/**
 * F-323 (migración 20261030045000): cómo pinta la bitácora las filas nuevas
 * del plato y de un rol. La base guarda el antes y el después como texto;
 * la visibilidad como código (`visible`/`hidden`) y los permisos como sus
 * claves, que la pantalla traduce.
 */
describe("F-323 · la bitácora pinta lo que cambió de un plato y de un rol", () => {
  it("el precio y el objetivo van «antes → después» tal como los guardó la base", () => {
    expect(
      auditDetailParts("menu_items.price_changed", {
        name: "Seco",
        from: "5.00",
        to: "6.50",
      })
    ).toEqual([[{ text: "5.00" }, { text: "→" }, { text: "6.50" }]]);
    expect(
      auditDetailParts("inventory_items.target_changed", {
        name: "Seco",
        from: "0",
        to: "12",
      })
    ).toEqual([[{ text: "0" }, { text: "→" }, { text: "12" }]]);
    // Un plato que tenía variantes no tenía precio: solo el después.
    expect(
      auditDetailParts("menu_items.price_changed", {
        name: "Seco",
        from: null,
        to: "7.00",
      })
    ).toEqual([[{ text: "→" }, { text: "7.00" }]]);
  });

  it("la visibilidad se traduce; otro valor no se inventa", () => {
    expect(
      auditDetailParts("menu_items.visibility_changed", { from: "visible", to: "hidden" })
    ).toEqual([
      [
        { key: "audit.visibility_visible" },
        { text: "→" },
        { key: "audit.visibility_hidden" },
      ],
    ]);
    expect(
      auditDetailParts("menu_items.visibility_changed", { from: "visible", to: "raro" })
    ).toEqual([[{ key: "audit.visibility_visible" }, { text: "→" }, { text: "raro" }]]);
  });

  it("un rol trae lo que se agregó y lo que se quitó; sin listas (o en otra acción), nada", () => {
    expect(
      auditPermissionChange("staff.role_saved", {
        name: "Cocina",
        permissions: 2,
        added: ["inventory.view"],
        removed: ["menu.manage", 3],
      })
    ).toEqual({ added: ["inventory.view"], removed: ["menu.manage"] });
    // Las filas de antes (solo el conteo) y un rol que no cupo (solo conteos).
    expect(auditPermissionChange("staff.role_saved", { permissions: 4 })).toBeNull();
    expect(
      auditPermissionChange("staff.role_saved", { permissions: 60, added_count: 60 })
    ).toBeNull();
    expect(
      auditPermissionChange("staff.role_assigned", { added: ["orders.view"] })
    ).toBeNull();
  });

  it("los textos nuevos están en español y en inglés", () => {
    for (const messages of [es, en]) {
      const audit = messages.admin.management.audit;
      expect(audit.visibility_visible).toBeTruthy();
      expect(audit.visibility_hidden).toBeTruthy();
      expect(audit.permissions_added).toContain("{list}");
      expect(audit.permissions_removed).toContain("{list}");
    }
  });
});
