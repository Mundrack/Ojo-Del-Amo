import { describe, expect, it } from "vitest";
import {
  activeTab,
  buildSectionTabs,
  groupTabs,
  sectionHref,
  tabIsActive,
  type TabLink,
} from "@/lib/section-tabs-pure";
import { CONFIG_GROUPS, CONFIG_SECTIONS, configGroupOf } from "@/lib/config-sections";
import { RRHH_SECTIONS, rrhhTabOpens } from "@/lib/rrhh-sections";
import { GERENCIA_SECTIONS, gerenciaTabOpens } from "@/lib/gerencia-sections";
import { MARKETING_SECTIONS } from "@/lib/marketing-sections";
import { ORDERS_FILTERS, ordersFilterHref } from "@/lib/admin-orders-pure";
import type { PanelAccess } from "@/lib/panel-sections-pure";
import es from "@/messages/es.json";
import en from "@/messages/en.json";

/**
 * Fila 2.2 del plan de la fase 2: las pestañas que no se esconden. Lo que
 * se prueba aquí es lo puro (enlaces, activa, permisos y grupos); que se vean
 * todas en el celular y en la tableta lo prueba la e2e `pestanas.spec.ts`.
 */
const owner: PanelAccess = { admin: true, permissions: [] };
const hrViewer: PanelAccess = { admin: false, permissions: ["hr.view"] };
const payroll: PanelAccess = { admin: false, permissions: ["payroll.review"] };
const cashier: PanelAccess = { admin: false, permissions: ["cash.operate"] };
const nobody: PanelAccess = { admin: false, permissions: [] };

const keys = (tabs: readonly TabLink[]) => tabs.map((t) => t.key);
const label = (key: string) => key.toUpperCase();

describe("enlace y pestaña activa", () => {
  it("el segmento vacío es la portada de la sección", () => {
    expect(sectionHref("/admin/rrhh", "")).toBe("/admin/rrhh");
    expect(sectionHref("/admin/rrhh", "nomina")).toBe("/admin/rrhh/nomina");
  });

  it("la portada solo con la ruta exacta; las demás también en sus subrutas", () => {
    expect(tabIsActive("/admin/rrhh", "/admin/rrhh", true)).toBe(true);
    expect(tabIsActive("/admin/rrhh/nomina", "/admin/rrhh", true)).toBe(false);
    expect(tabIsActive("/admin/rrhh/nomina/abc", "/admin/rrhh/nomina", false)).toBe(true);
    // Un segmento que solo empieza igual no es la misma pestaña.
    expect(tabIsActive("/admin/rrhh/nominas", "/admin/rrhh/nomina", false)).toBe(false);
  });

  it("en cada ruta hay a lo sumo una activa", () => {
    const tabs = buildSectionTabs(CONFIG_SECTIONS, {
      base: "/admin/configuracion",
      path: "/admin/configuracion/pagos",
      label,
    });
    expect(tabs.filter((t) => t.active).map((t) => t.key)).toEqual(["payments"]);
    const home = buildSectionTabs(CONFIG_SECTIONS, {
      base: "/admin/configuracion",
      path: "/admin/configuracion",
      label,
    });
    expect(home.filter((t) => t.active).map((t) => t.key)).toEqual(["business"]);
  });

  it("activeTab encuentra la activa entre grupos, o null", () => {
    const a: TabLink = { key: "a", href: "/a", label: "A", active: false };
    const b: TabLink = { key: "b", href: "/b", label: "B", active: true };
    expect(
      activeTab([
        { key: "g1", tabs: [a] },
        { key: "g2", tabs: [b] },
      ])
    ).toBe(b);
    expect(activeTab([{ key: "g1", tabs: [a] }])).toBeNull();
    expect(activeTab([])).toBeNull();
  });
});

describe("solo las pestañas que abren los permisos (como antes)", () => {
  const rrhh = (access: PanelAccess) =>
    keys(
      buildSectionTabs(RRHH_SECTIONS, {
        base: "/admin/rrhh",
        path: "/admin/rrhh",
        label,
        opens: (s) => rrhhTabOpens(access, s),
      })
    );
  const gerencia = (access: PanelAccess) =>
    keys(
      buildSectionTabs(GERENCIA_SECTIONS, {
        base: "/admin/gerencia",
        path: "/admin/gerencia",
        label,
        opens: (s) => gerenciaTabOpens(access, s),
      })
    );

  it("RRHH: el dueño todas; hr.view sin nómina; nómina sin documentos", () => {
    expect(rrhh(owner)).toEqual(RRHH_SECTIONS.map((s) => s.key));
    expect(rrhh(hrViewer)).toEqual(["staff", "schedules", "annual"]);
    expect(rrhh(payroll)).toEqual(["staff", "payroll", "annual", "filings"]);
    expect(rrhh(nobody)).toEqual([]);
  });

  it("Gerencia: quien opera la caja solo ve Caja", () => {
    expect(gerencia(owner)).toEqual(GERENCIA_SECTIONS.map((s) => s.key));
    expect(gerencia(cashier)).toEqual(["cash"]);
    expect(gerencia(nobody)).toEqual([]);
  });
});

describe("Marketing conserva los filtros al cambiar de pestaña", () => {
  it("la consulta viaja a las pestañas que existen", () => {
    const tabs = buildSectionTabs(MARKETING_SECTIONS, {
      base: "/admin/marketing",
      path: "/admin/marketing/platos",
      label,
      query: "from=2026-09-01&channel=local",
    });
    const items = tabs.find((t) => t.key === "items");
    expect(items?.href).toBe("/admin/marketing/platos?from=2026-09-01&channel=local");
    expect(items?.active).toBe(true);
    expect(tabs.find((t) => t.key === "summary")?.href).toBe(
      "/admin/marketing?from=2026-09-01&channel=local"
    );
  });

  it("una pestaña de una fase futura no recibe la consulta", () => {
    const tabs = buildSectionTabs([{ key: "later", slug: "luego", phase: "H99" }], {
      base: "/admin/marketing",
      path: "/admin/marketing",
      label,
      query: "from=2026-09-01",
    });
    expect(tabs[0]).toMatchObject({ href: "/admin/marketing/luego", pending: true });
  });
});

describe("Configuración en cuatro grupos", () => {
  const tabs = buildSectionTabs(CONFIG_SECTIONS, {
    base: "/admin/configuracion",
    path: "/admin/configuracion",
    label,
  });
  const groups = groupTabs(
    tabs,
    CONFIG_GROUPS.map((g) => ({ key: g, label: g })),
    configGroupOf
  );

  it("El negocio · Cobros y facturas · Clientes · Sistema, en ese orden", () => {
    expect(groups.map((g) => g.key)).toEqual([
      "business",
      "billing",
      "customers",
      "system",
    ]);
    expect(CONFIG_GROUPS.map((g) => es.admin.config.groups[g])).toEqual([
      "El negocio",
      "Cobros y facturas",
      "Clientes",
      "Sistema",
    ]);
  });

  it("el reparto documentado en docs/07", () => {
    expect(Object.fromEntries(groups.map((g) => [g.key, keys(g.tabs)]))).toEqual({
      business: ["business", "operations", "shipping"],
      billing: ["payments", "invoicing"],
      customers: ["marketing", "data", "notices"],
      system: ["modules", "security", "languages", "integrations", "ai", "automations"],
    });
  });

  it("ninguna pestaña se pierde ni se repite al agrupar", () => {
    const grouped = groups.flatMap((g) => keys(g.tabs));
    expect([...grouped].sort()).toEqual(CONFIG_SECTIONS.map((s) => s.key).sort());
    expect(new Set(grouped).size).toBe(grouped.length);
    expect(new Set(CONFIG_SECTIONS.map((s) => s.slug)).size).toBe(CONFIG_SECTIONS.length);
  });

  it("cada pestaña y cada grupo tienen su texto en español e inglés", () => {
    for (const s of CONFIG_SECTIONS) {
      const k = s.key as keyof typeof es.admin.config.nav;
      expect(es.admin.config.nav[k], s.key).toBeTruthy();
      expect(en.admin.config.nav[k], s.key).toBeTruthy();
    }
    for (const g of CONFIG_GROUPS) {
      expect(es.admin.config.groups[g]).toBeTruthy();
      expect(en.admin.config.groups[g]).toBeTruthy();
    }
  });

  it("un grupo que queda sin pestañas no se dibuja", () => {
    const onlyPayments = tabs.filter((t) => t.key === "payments");
    const result = groupTabs(
      onlyPayments,
      CONFIG_GROUPS.map((g) => ({ key: g, label: g })),
      configGroupOf
    );
    expect(result.map((g) => g.key)).toEqual(["billing"]);
  });

  it("una pestaña sin grupo conocido es un error del programa", () => {
    const stray: TabLink = { key: "stray", href: "/x", label: "X", active: false };
    expect(() =>
      groupTabs([stray], [{ key: "business", label: "B" }], configGroupOf)
    ).toThrow(/stray/);
  });
});

describe("filtros de Órdenes como enlaces", () => {
  it("«Activas» quita el estado; las demás lo fijan", () => {
    expect(ordersFilterHref("", "activas")).toBe("/admin/ordenes");
    expect(ordersFilterHref("estado=pagadas", "activas")).toBe("/admin/ordenes");
    expect(ordersFilterHref("", "sin_pagar")).toBe("/admin/ordenes?estado=sin_pagar");
  });

  it("vuelve a la primera página y conserva el resto de la consulta", () => {
    expect(
      ordersFilterHref("estado=todas&antes=2026-10-14T10%3A00&x=1", "canceladas")
    ).toBe("/admin/ordenes?estado=canceladas&x=1");
  });

  it("cada filtro tiene su texto en español e inglés", () => {
    for (const k of ORDERS_FILTERS) {
      expect(es.admin.orders.filters[k]).toBeTruthy();
      expect(en.admin.orders.filters[k]).toBeTruthy();
    }
  });
});
