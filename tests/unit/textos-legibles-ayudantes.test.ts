import { describe, expect, it } from "vitest";
import { createTranslator } from "next-intl";
import es from "@/messages/es.json";
import en from "@/messages/en.json";
import { cantonLabel } from "@/lib/rrhh-pure";
import {
  DEFAULT_INVENTORY_CATEGORIES,
  inventoryCategoryLabel,
} from "@/lib/inventory-categories-pure";
import { voidWasteReasonCode } from "@/lib/movement-reason-pure";
import { sourceRunSummary } from "@/lib/source-runs-pure";
import type { SourceRun } from "@/lib/competition-pure";
import { purchasesComputedAt } from "@/lib/content-pure";
import { issuerTradeName } from "@/lib/sri-config-pure";
import { formatMoney } from "@/lib/utils";
import { latestFunctionBody } from "./migraciones";

/**
 * D110 (revisión visual del 3-nov): los ayudantes que ponen en palabras lo
 * que la base guarda como código. El índice del hallazgo va en cada nombre.
 */
// Sin el tipo de las claves: estas pruebas arman la clave con el código que guarda la base.
type Loose = (key: string, values?: Record<string, string | number>) => string;
const tEs = createTranslator({ locale: "es", messages: es }) as unknown as Loose;
const tEn = createTranslator({ locale: "en", messages: en }) as unknown as Loose;

describe("El cantón con su nombre (hallazgo 62)", () => {
  it("«quito» → «Quito» y las palabras separadas", () => {
    expect(cantonLabel("quito")).toBe("Quito");
    expect(cantonLabel("santo_domingo")).toBe("Santo Domingo");
    expect(cantonLabel("la_libertad")).toBe("La Libertad");
  });

  it("Ajustes ya no pide escribir el código", () => {
    expect(es.admin.hr.filings.settings.domicile_canton).not.toContain("quito");
    expect(en.admin.hr.filings.settings.domicile_canton).not.toContain("quito");
  });
});

describe("Las categorías del inventario con tilde (hallazgo 19)", () => {
  it("cada categoría por defecto tiene su nombre en es y en; las del dueño, tal cual", () => {
    const ts = (k: string) => tEs(`admin.inventory.categories.${k}`);
    expect(inventoryCategoryLabel("lacteos", ts)).toBe("Lácteos");
    expect(inventoryCategoryLabel("panaderia", ts)).toBe("Panadería");
    expect(inventoryCategoryLabel("proteinas", ts)).toBe("Proteínas");
    expect(inventoryCategoryLabel("especias de la casa", ts)).toBe("especias de la casa");
    const categories = es.admin.inventory.categories as Record<string, string>;
    const enCategories = en.admin.inventory.categories as Record<string, string>;
    for (const c of DEFAULT_INVENTORY_CATEGORIES) {
      expect(categories[c], c).toBeTruthy();
      expect(enCategories[c], c).toBeTruthy();
    }
  });
});

describe("La merma por anulación con su motivo (hallazgo 15)", () => {
  it("reconoce la nota de order_void_waste y deja las demás", () => {
    expect(voidWasteReasonCode("Merma: pedido anulado (restaurant_error)")).toBe(
      "restaurant_error"
    );
    expect(voidWasteReasonCode("Pedido anulado")).toBeNull();
    expect(voidWasteReasonCode("Merma: se cayó al piso")).toBeNull();
    expect(voidWasteReasonCode(null)).toBeNull();
    expect(
      tEs("admin.inventory.movements.void_waste", {
        reason: tEs("admin.orders.reasons.restaurant_error"),
      })
    ).toBe("Merma: pedido anulado (Error del local)");
  });

  it("la base sigue escribiendo esa forma (si cambia, la pantalla vuelve a mostrar el código)", () => {
    expect(latestFunctionBody("order_void_waste")).toContain(
      "left('Merma: pedido anulado (' || p_code || ')', 200)"
    );
  });
});

describe("La corrida de las fuentes con su plural (hallazgo 56)", () => {
  const run: SourceRun = {
    id: "r1",
    platform: "youtube",
    status: "ok",
    competitors: 1,
    fetched: 2,
    inserted: 2,
    updated: 0,
    note: "(simulado) · 1 cuentas, 2 publicaciones (2 nuevas, 0 actualizadas)",
    triggered_by: "manual",
    started_at: "2026-11-03T19:00:00Z",
  };

  it("los números de la corrida y lo que la nota agrega después del resumen", () => {
    const s = sourceRunSummary(run);
    expect(s).toEqual({
      simulated: true,
      accounts: 1,
      posts: 2,
      inserted: 2,
      updated: 0,
      extra: [],
    });
    const text = tEs("admin.competition.sources.summary", {
      simulated: s?.simulated ? "yes" : "no",
      accounts: 1,
      posts: 2,
      inserted: 2,
      updated: 0,
    });
    expect(text).toBe(
      "(simulado) · 1 cuenta, 2 publicaciones (2 nuevas, 0 actualizadas)"
    );
    expect(
      sourceRunSummary({
        ...run,
        note: "4 cuentas, 9 publicaciones (1 nuevas, 8 actualizadas) · @x: sin acceso",
      })?.extra
    ).toEqual(["@x: sin acceso"]);
  });

  it("una corrida fallida o sin clave muestra su nota tal cual", () => {
    expect(sourceRunSummary({ ...run, status: "fallido" })).toBeNull();
    expect(sourceRunSummary({ ...run, status: "sin_clave" })).toBeNull();
  });
});

describe("Las compras de Contenido dicen de cuándo son (hallazgo 54)", () => {
  it("la más reciente de la lista, o null sin compras", () => {
    expect(
      purchasesComputedAt([
        { created_at: "2026-10-24T04:24:00+00:00" },
        { created_at: "2026-10-24T04:25:00+00:00" },
      ])
    ).toBe("2026-10-24T04:25:00+00:00");
    expect(purchasesComputedAt([])).toBeNull();
  });
});

describe("El nombre comercial del emisor frente al de Negocio (hallazgo 89)", () => {
  it("propone el de Negocio si está vacío y avisa si difieren", () => {
    expect(issuerTradeName(null, "El Ojo del Amo")).toEqual({
      value: "El Ojo del Amo",
      differs: null,
    });
    expect(issuerTradeName("El Ojo Del Amo", "El Ojo del Amo")).toEqual({
      value: "El Ojo Del Amo",
      differs: "El Ojo del Amo",
    });
    expect(issuerTradeName(" El Ojo del Amo ", "El Ojo del Amo").differs).toBeNull();
  });
});

describe("El gasto de la traducción con el formato del panel (revisión g7)", () => {
  it("«$0,50» como la IA, con los decimales que pida", () => {
    expect(formatMoney(0.5, "es", 4)).toBe(formatMoney(0.5, "es"));
    expect(formatMoney(0.0012, "es", 4)).toMatch(/^\$\s?0,0012$/);
    expect(formatMoney(0.0012, "es")).toMatch(/^\$\s?0,00$/);
  });
});

describe("Los motivos de la cola y las métricas de la IA en palabras (hallazgos 78 y 51)", () => {
  it("cada motivo que escriben las funciones tiene su texto", () => {
    for (const r of ["orphan", "sin_usar", "retention", "delete_my_account"]) {
      expect(tEs(`admin.data.receipt_reasons.${r}`), r).not.toBe(
        `admin.data.receipt_reasons.${r}`
      );
      expect(
        (en.admin.data.receipt_reasons as Record<string, string>)[r],
        r
      ).toBeTruthy();
    }
    expect(tEs("admin.data.receipt_reasons.orphan")).toBe("descartado por el cliente");
  });

  it("las cuatro métricas del esquema de la IA, en el idioma del panel", () => {
    const metrics = es.admin.content.evidence_metric as Record<string, string>;
    expect(metrics.comments).toBe("comentarios");
    for (const m of ["comments", "likes", "views", "engagement"]) {
      expect(metrics[m], m).toBeTruthy();
      expect(tEn(`admin.content.evidence_metric.${m}`)).toBeTruthy();
    }
  });
});
