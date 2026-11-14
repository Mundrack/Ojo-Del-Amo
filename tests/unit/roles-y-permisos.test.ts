import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { expenseTabsFor } from "@/lib/expenses-pure";
import { financeTabsFor } from "@/lib/finance-advanced-pure";
import {
  PANEL_SECTIONS,
  can,
  canOpen,
  panelHome,
  sectionOf,
  type PanelAccess,
} from "@/lib/panel-sections-pure";
import {
  GERENCIA_SECTIONS,
  gerenciaHome,
  gerenciaTabOpens,
} from "@/lib/gerencia-sections";
import {
  assignmentExpired,
  groupPermissions,
  parseOverview,
  scopeFromValue,
  sortRoles,
  type Role,
  type StaffAssignment,
} from "@/lib/roles-pure";
import es from "@/messages/es.json";

const owner: PanelAccess = { admin: true, permissions: [] };
const employee: PanelAccess = { admin: false, permissions: ["orders.view"] };
const hr: PanelAccess = { admin: false, permissions: ["staff.manage", "audit.view"] };
const nobody: PanelAccess = { admin: false, permissions: [] };

/** Los permisos que crean las migraciones (G03 y las fases que suman, como G09). */
function migrationPermissions(): string[] {
  const dir = join(process.cwd(), "supabase/migrations");
  const keys: string[] = [];
  for (const file of readdirSync(dir)
    .filter((f) => f.endsWith(".sql"))
    .sort()) {
    const sql = readFileSync(join(dir, file), "utf8");
    let at = sql.indexOf("insert into public.permissions");
    while (at >= 0) {
      const block = sql.slice(at, sql.indexOf("on conflict", at));
      for (const m of block.matchAll(/\('([a-z_]+\.[a-z_]+)', '[a-z]+', \d+\)/g))
        if (!keys.includes(m[1])) keys.push(m[1]);
      at = sql.indexOf("insert into public.permissions", at + 1);
    }
  }
  return keys;
}

describe("Roles y permisos en el panel (G03)", () => {
  it("el dueño abre todo; el personal, solo lo que ya funciona con sus permisos", () => {
    for (const s of PANEL_SECTIONS) expect(canOpen(owner, s), s.href).toBe(true);
    const opens = (a: PanelAccess) =>
      PANEL_SECTIONS.filter((s) => canOpen(a, s)).map((s) => s.href);
    expect(opens(employee)).toEqual(["/admin/ordenes"]);
    expect(opens(hr)).toEqual(["/admin/gerencia"]);
    expect(opens(nobody)).toEqual([]);
    // DR34: Finanzas se abre con finance.view, e Inventario con verlo o
    // llevarlo; Configuración sigue del dueño aunque tenga settings.manage.
    const finance: PanelAccess = { admin: false, permissions: ["finance.view"] };
    expect(canOpen(finance, sectionOf("/admin/finanzas")!)).toBe(true);
    expect(canOpen(finance, sectionOf("/admin/inventario")!)).toBe(false);
    for (const key of ["inventory.view", "inventory.manage"]) {
      expect(
        canOpen({ admin: false, permissions: [key] }, sectionOf("/admin/inventario")!),
        key
      ).toBe(true);
    }
    expect(
      canOpen(
        { admin: false, permissions: ["settings.manage"] },
        sectionOf("/admin/configuracion")!
      )
    ).toBe(false);
    expect(
      opens({ admin: false, permissions: ["finance.view", "inventory.view"] })
    ).toEqual(["/admin/inventario", "/admin/finanzas", "/admin/gerencia"]);
    // Segunda parte: la Carta y los Gastos, para sus roles propios; Marketing
    // y los Datos personales siguen del dueño.
    expect(opens({ admin: false, permissions: ["menu.manage"] })).toEqual([
      "/admin/menu",
    ]);
    expect(opens({ admin: false, permissions: ["expenses.manage"] })).toEqual([
      "/admin/gastos",
    ]);
    expect(opens({ admin: false, permissions: ["marketing.view"] })).toEqual([]);
    expect(can(employee, "orders.create")).toBe(false);
    expect(can(owner, "orders.create")).toBe(true);
  });

  it("en Gastos, el hogar es solo del dueño (DR34)", () => {
    expect(expenseTabsFor(true).map((tab) => tab.key)).toEqual([
      "stock",
      "restaurant",
      "household",
    ]);
    expect(expenseTabsFor(false).map((tab) => tab.key)).toEqual(["stock", "restaurant"]);
  });

  it("en Finanzas, el hogar también es solo del dueño (DR34, F-149)", () => {
    const keys = (admin: boolean) => financeTabsFor(admin).map((tab) => tab.key);
    // D49: «Cuándo vendo» suma una pestaña para todos; el hogar sigue solo del dueño (DR34, F-149).
    expect(keys(true)).toHaveLength(11);
    expect(keys(true).at(-1)).toBe("household");
    expect(keys(false)).toHaveLength(10);
    expect(keys(false)).not.toContain("household");
  });

  it("cada persona entra a su primera sección; sin ninguna, a «sin permiso»", () => {
    expect(panelHome(owner)).toBe("/admin");
    expect(panelHome(employee)).toBe("/admin/ordenes");
    expect(panelHome(hr)).toBe("/admin/gerencia");
    expect(panelHome(nobody)).toBeNull();
  });

  it("las pestañas de Gerencia piden su permiso; Sucursales sigue siendo del dueño", () => {
    const tabs = (a: PanelAccess) =>
      GERENCIA_SECTIONS.filter((s) => gerenciaTabOpens(a, s)).map((s) => s.key);
    expect(tabs(owner)).toEqual(GERENCIA_SECTIONS.map((s) => s.key));
    expect(tabs(hr)).toEqual(["audit", "roles", "staff"]);
    expect(tabs(employee)).toEqual([]);
    expect(gerenciaHome(hr)).toBe("/admin/gerencia");
    expect(gerenciaHome({ admin: false, permissions: ["staff.manage"] })).toBe(
      "/admin/gerencia/roles"
    );
    expect(gerenciaHome(employee)).toBeNull();
  });

  it("los permisos del panel, de Gerencia y de los textos son los del catálogo de la base", () => {
    const catalog = migrationPermissions();
    // 22 de G03 + hr.manage de G09 + los 4 de contabilidad de G16a + los 3 de activos de G15a
    // + orders.history de 2.3 + invoices.view e invoices.send de 3.1 + payments.refund de 3.4
    // + orders.adjust de P4 (3.5) + cash.supervise de F-154.
    expect(catalog).toHaveLength(36);
    expect(catalog).toContain("payments.refund");
    expect(catalog).toContain("orders.adjust");
    expect(catalog).toContain("cash.supervise");
    const used = [
      ...PANEL_SECTIONS.flatMap((s) => s.permissions),
      ...GERENCIA_SECTIONS.flatMap((s) => s.permissions ?? []),
    ];
    for (const key of used) expect(catalog, key).toContain(key);
    const labels = es.admin.permissions.keys as Record<string, Record<string, string>>;
    for (const key of catalog) {
      const [group, name] = key.split(".");
      expect(labels[group]?.[name], key).toBeTruthy();
    }
  });

  it("cada área de permisos de la base tiene su nombre en Gerencia → Roles", () => {
    const dir = join(process.cwd(), "supabase/migrations");
    const areas = new Set<string>();
    for (const file of readdirSync(dir).filter((f) => f.endsWith(".sql"))) {
      const sql = readFileSync(join(dir, file), "utf8");
      for (const block of sql.split("insert into public.permissions").slice(1))
        for (const m of block
          .slice(0, block.indexOf("on conflict"))
          .matchAll(/\('[a-z_]+\.[a-z_]+', '([a-z]+)', \d+\)/g))
          areas.add(m[1]);
    }
    // 3.1 suma el área de facturación electrónica.
    expect(areas).toContain("invoices");
    const names = es.admin.permissions.areas as Record<string, string>;
    for (const area of areas) expect(names[area], area).toBeTruthy();
  });

  it("el menú lateral solo tiene secciones con su permiso definido", () => {
    const sidebar = readFileSync(
      join(process.cwd(), "components/admin/Sidebar.tsx"),
      "utf8"
    );
    const hrefs = [...sidebar.matchAll(/href: "(\/admin[^"]*)"/g)].map((m) => m[1]);
    expect(hrefs.length).toBeGreaterThan(0);
    for (const href of hrefs) expect(sectionOf(href), href).not.toBeNull();
  });
});

describe("Gerencia → Roles (G03)", () => {
  const role = (name: string, system_key: string | null): Role => ({
    id: name,
    name,
    system_key,
    permissions: [],
  });

  it("agrupa los permisos por área en el orden del catálogo", () => {
    const groups = groupPermissions([
      { key: "payments.confirm", area: "orders", sort_order: 4 },
      { key: "orders.view", area: "orders", sort_order: 1 },
      { key: "audit.view", area: "management", sort_order: 21 },
    ]);
    expect(groups).toEqual([
      { area: "orders", keys: ["orders.view", "payments.confirm"] },
      { area: "management", keys: ["audit.view"] },
    ]);
  });

  it("los roles del sistema van primero y los propios por nombre", () => {
    const sorted = sortRoles([
      role("Zeta", null),
      role("RRHH", "hr"),
      role("Barra", null),
      role("Encargado de caja", "cashier"),
    ]).map((r) => r.name);
    expect(sorted).toEqual(["Encargado de caja", "RRHH", "Barra", "Zeta"]);
  });

  it("el alcance del formulario y la vigencia", () => {
    expect(scopeFromValue("all")).toEqual({ branch_id: null, org_unit_id: null });
    expect(scopeFromValue("branch:b1")).toEqual({ branch_id: "b1", org_unit_id: null });
    expect(scopeFromValue("unit:u1")).toEqual({ branch_id: null, org_unit_id: "u1" });
    const a = { ends_on: "2026-10-11" } as StaffAssignment;
    expect(assignmentExpired(a, "2026-10-12")).toBe(true);
    expect(assignmentExpired({ ...a, ends_on: "2026-10-12" }, "2026-10-12")).toBe(false);
    expect(assignmentExpired({ ...a, ends_on: null }, "2026-10-12")).toBe(false);
  });

  it("lo que no es una respuesta buena de la base queda como fallo", () => {
    expect(parseOverview(null)).toBeNull();
    expect(parseOverview({ ok: false, error: "forbidden" })).toBeNull();
    expect(parseOverview({ ok: true, assignments: "x" })).toEqual({
      assignments: [],
      branches: [],
      orgUnits: [],
    });
  });
});
