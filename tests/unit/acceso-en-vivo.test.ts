import { describe, expect, it } from "vitest";
import {
  routeAfterAccessChange,
  sameAccess,
  sectionForPath,
} from "@/lib/panel-route-pure";
import type { PanelAccess } from "@/lib/panel-sections-pure";

/**
 * Acceso en vivo (G03b): cuando cambian los permisos mientras la persona está
 * dentro del panel, a dónde se la lleva. La base vuelve a decidir cada
 * lectura igual; esto solo evita que se quede mirando una pantalla cerrada.
 */
const owner: PanelAccess = { admin: true, permissions: [] };
const employee: PanelAccess = { admin: false, permissions: ["orders.view"] };
const accountant: PanelAccess = {
  admin: false,
  permissions: ["orders.view", "accounting.view", "finance.view"],
};
const hr: PanelAccess = { admin: false, permissions: ["staff.manage", "audit.view"] };
const nobody: PanelAccess = { admin: false, permissions: [] };

describe("Acceso en vivo (G03b)", () => {
  it("encuentra la sección de una ruta por su prefijo; /admin solo exacto", () => {
    expect(sectionForPath("/admin")?.key).toBe("dashboard");
    expect(sectionForPath("/admin/ordenes")?.key).toBe("orders");
    expect(sectionForPath("/admin/ordenes/abc")?.key).toBe("orders");
    expect(sectionForPath("/admin/gerencia/caja")?.key).toBe("management");
    expect(sectionForPath("/admin/ordenesx")).toBeNull();
    expect(sectionForPath("/admin/mi-ficha")).toBeNull();
    expect(sectionForPath("/")).toBeNull();
  });

  it("dos accesos son iguales si abren lo mismo, sin importar el orden", () => {
    expect(sameAccess(employee, { admin: false, permissions: ["orders.view"] })).toBe(
      true
    );
    expect(
      sameAccess(accountant, {
        admin: false,
        permissions: ["finance.view", "accounting.view", "orders.view"],
      })
    ).toBe(true);
    expect(sameAccess(employee, accountant)).toBe(false);
    expect(sameAccess(owner, { admin: false, permissions: [] })).toBe(false);
  });

  it("si la pantalla sigue abierta no se mueve a nadie", () => {
    expect(routeAfterAccessChange(employee, "/admin/ordenes")).toBeNull();
    expect(routeAfterAccessChange(accountant, "/admin/contabilidad/asientos")).toBeNull();
    expect(routeAfterAccessChange(hr, "/admin/gerencia/roles")).toBeNull();
    expect(routeAfterAccessChange(owner, "/admin/configuracion")).toBeNull();
    // Rutas fuera del catálogo (la ficha propia, MFA…) no se tocan.
    expect(routeAfterAccessChange(nobody, "/admin/mi-ficha")).toBeNull();
  });

  it("al perder un módulo va a su primera sección; sin ninguna, a /admin", () => {
    expect(routeAfterAccessChange(employee, "/admin/contabilidad/asientos")).toBe(
      "/admin/ordenes"
    );
    expect(routeAfterAccessChange(employee, "/admin/rrhh/nomina")).toBe("/admin/ordenes");
    expect(routeAfterAccessChange(nobody, "/admin/ordenes")).toBe("/admin");
    expect(routeAfterAccessChange(nobody, "/admin/contabilidad")).toBe("/admin");
  });

  it("al perder solo una pestaña va a la primera pestaña que sí abre", () => {
    // Gerencia sigue abierta por audit.view, pero Caja ya no.
    expect(routeAfterAccessChange(hr, "/admin/gerencia/caja")).toBe("/admin/gerencia");
    // Sin audit.view, la bitácora (la pestaña raíz) se cierra y entra por Roles.
    expect(
      routeAfterAccessChange(
        { admin: false, permissions: ["staff.manage"] },
        "/admin/gerencia"
      )
    ).toBe("/admin/gerencia/roles");
    // RRHH: con hr.view la nómina se cierra; la entrada es la ficha del personal.
    expect(
      routeAfterAccessChange(
        { admin: false, permissions: ["hr.view"] },
        "/admin/rrhh/nomina"
      )
    ).toBe("/admin/rrhh");
    // Activos y Contabilidad piden su permiso de ver.
    expect(routeAfterAccessChange(accountant, "/admin/activos/bienes")).toBe(
      "/admin/ordenes"
    );
  });
});
