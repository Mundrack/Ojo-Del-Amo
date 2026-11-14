import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  INVOICE_GROUPS,
  INVOICING_PATH,
  URGENCY_TONE,
  invoicesHref,
  parseInvoicesFilters,
} from "@/lib/invoicing-pure";
import { GERENCIA_SECTIONS } from "@/lib/gerencia-sections";
import { PANEL_SECTIONS } from "@/lib/panel-sections-pure";
import { latestFunctionBody } from "./migraciones";

/**
 * La migración de la P3 (3.2), donde vive invoice_urgency. invoices_list se
 * lee en su última versión (P6b y, desde el 28-oct, 20261028018000), como
 * pide la revisión adversaria (unit-catalog-pinned-migration, ver
 * tests/unit/migraciones.ts).
 */
const MIGRATION = (() => {
  const dir = join(process.cwd(), "supabase/migrations");
  const file = readdirSync(dir).find((f) => f.endsWith("_gerencia_facturacion.sql"));
  return readFileSync(join(dir, file ?? ""), "utf8");
})();

/** El cuerpo de una función de la migración. */
function body(name: string): string {
  const start = MIGRATION.indexOf(`create or replace function public.${name}(`);
  return MIGRATION.slice(start, MIGRATION.indexOf("end $$;", start));
}

describe("Gerencia → Facturación (3.2): la pantalla y la base dicen lo mismo", () => {
  it("los grupos de las pestañas son los que acepta invoices_list, en el mismo orden", () => {
    const list =
      /v_group not in \(([^)]*)\)/.exec(latestFunctionBody("invoices_list"))?.[1] ?? "";
    expect([...list.matchAll(/'([a-z_]+)'/g)].map((m) => m[1])).toEqual([
      ...INVOICE_GROUPS,
    ]);
  });

  it("cada urgencia que devuelve la base tiene su color", () => {
    // Lo que va en 'level': directo o como resultado de un case (then/else).
    const levels = new Set(
      [...body("invoice_urgency").matchAll(/(?:'level', |then |else )'([a-z]+)'/g)].map(
        (m) => m[1]
      )
    );
    expect([...levels].sort()).toEqual(Object.keys(URGENCY_TONE).sort());
  });

  it("los plazos son los del diseño (docs/39 P3): 5 y 60 minutos; 24 h para corregir, rojo a las 6; 24 h una solicitud", () => {
    const value = (name: string) =>
      Number(
        new RegExp(`${name}\\s+constant int := (\\d+);`).exec(
          body("invoice_urgency")
        )?.[1]
      );
    expect(value("c_fresh_min")).toBe(5);
    expect(value("c_late_min")).toBe(60);
    expect(value("c_fix_hours")).toBe(24);
    expect(value("c_fix_alert_h")).toBe(6);
    expect(value("c_request_hours")).toBe(24);
  });

  it("la pestaña la abren invoices.view o invoices.send, y esos permisos dejan entrar a Gerencia", () => {
    const tab = GERENCIA_SECTIONS.find((s) => s.key === "invoicing");
    expect(tab?.slug).toBe("facturacion");
    expect(tab?.permissions).toEqual(["invoices.view", "invoices.send"]);
    const management = PANEL_SECTIONS.find((s) => s.key === "management");
    expect(management?.permissions).toEqual(
      expect.arrayContaining(["invoices.view", "invoices.send"])
    );
  });
});

describe("Los filtros de la URL de Gerencia → Facturación", () => {
  it("sin nada: «Por enviar», sin filtros", () => {
    expect(parseInvoicesFilters({})).toEqual({
      group: "por_enviar",
      from: null,
      to: null,
      q: null,
      environment: null,
      cursor: null,
    });
    expect(invoicesHref(parseInvoicesFilters({}))).toBe(INVOICING_PATH);
  });

  it("lo inválido se ignora: grupo, fechas al revés, ambiente y cursor raros", () => {
    const f = parseInvoicesFilters({
      grupo: "todas",
      desde: "2026-10-20",
      hasta: "2026-10-01",
      ambiente: "3",
      despues: "1; drop table",
      buscar: "x".repeat(150),
    });
    expect(f.group).toBe("por_enviar");
    expect(f.from).toBeNull();
    expect(f.to).toBeNull();
    expect(f.environment).toBeNull();
    expect(f.cursor).toBeNull();
    expect(f.q).toHaveLength(100);
  });

  it("ida y vuelta: los filtros válidos sobreviven al enlace, con el cursor de la base", () => {
    const cursor = "2026-10-20 21:48:19.732+00_8b1e2c4f-1a2b-4c3d-9e8f-0123456789ab";
    const f = parseInvoicesFilters({
      grupo: "rechazadas",
      desde: "2026-10-01",
      hasta: "2026-10-20",
      buscar: "001-001",
      ambiente: "1",
      despues: cursor,
    });
    const href = invoicesHref(f);
    const back = parseInvoicesFilters(
      Object.fromEntries(new URL(href, "https://ejemplo.ec").searchParams)
    );
    expect(back).toEqual(f);
    expect(back.cursor).toBe(cursor);
  });
});
