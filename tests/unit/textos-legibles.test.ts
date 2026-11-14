import { describe, expect, it } from "vitest";
import { createTranslator } from "next-intl";
import { formatNumber } from "@/lib/utils";
import es from "@/messages/es.json";
import en from "@/messages/en.json";

/**
 * D110 (revisión visual del 3-nov): los textos del panel concuerdan en
 * número, no repiten lo que dice el enlace de al lado, no mezclan idiomas y
 * formatean los números con la coma del panel. Cada caso es una frase que se
 * vio mal en la captura (el índice del hallazgo va en el nombre).
 */
const tEs = createTranslator({ locale: "es", messages: es });
const tEn = createTranslator({ locale: "en", messages: en });

describe("Concuerdan en número con 1 (hallazgos 4, 6, 17 y 48)", () => {
  it("las alertas de caja", () => {
    const v = { person: "Ana", events: 1, days: 1, amount: "$5,00" };
    expect(tEs("admin.management.cash.alert_shortages", v)).toBe(
      "Ana: cerró 1 turno con faltante en 1 día (en total $5,00)"
    );
    expect(tEs("admin.management.cash.alert_voids", { ...v, events: 1, days: 7 })).toBe(
      "Ana: 1 anulación en efectivo en 7 días ($5,00)"
    );
    expect(
      tEs("admin.management.cash.alert_shortages", { ...v, events: 3, days: 7 })
    ).toBe("Ana: cerró 3 turnos con faltante en 7 días (en total $5,00)");
    expect(tEn("admin.management.cash.alert_voids", v)).toBe(
      "Ana: 1 cash void in 1 day ($5,00)"
    );
  });

  it("los requerimientos de autoridad", () => {
    expect(tEs("admin.management.customers.row.subjects", { count: 1 })).toBe(
      "1 titular"
    );
    expect(
      tEs("admin.management.customers.row.exported", {
        date: "3 nov",
        found: 1,
        orders: 1,
      })
    ).toBe("Última exportación: 3 nov · 1 titular hallado · 1 pedido");
    expect(
      tEs("admin.management.customers.row.exported", {
        date: "3 nov",
        found: 0,
        orders: 0,
      })
    ).toBe("Última exportación: 3 nov · 0 titulares hallados · 0 pedidos");
    expect(
      tEs("admin.management.customers.actions.exported", { found: 1, orders: 2 })
    ).toBe("Archivo generado: 1 titular hallado, 2 pedidos.");
    expect(
      tEs("admin.management.customers.disclosures.row", {
        date: "3 nov",
        recipient: "Fiscalía",
        channel: "Correo",
        subjects: 1,
        orders: 0,
      })
    ).toBe("3 nov · Fiscalía · Correo · 1 titular · 0 pedidos");
  });

  it("los activos por poner al día y los sectores que no se muestran", () => {
    expect(tEs("admin.assets.summary.pending", { n: 1 })).toBe(
      "1 bien tiene meses por poner al día: entra en el próximo cierre."
    );
    expect(tEs("admin.assets.summary.pending", { n: 2 })).toBe(
      "2 bienes tienen meses por poner al día: entran en el próximo cierre."
    );
    expect(tEs("admin.marketing.sectors.hidden", { n: 2, k: 3 })).toBe(
      "2 sectores sin 3 pedidos de 3 clientes distintos no se muestran."
    );
    expect(tEs("admin.marketing.sectors.hidden", { n: 1, k: 3 })).toBe(
      "1 sector sin 3 pedidos de 3 clientes distintos no se muestra."
    );
  });
});

describe("Lo que dicen los datos (hallazgo 43)", () => {
  it("«Los domingos» en plural y los números con la coma del panel", () => {
    // Integración del lote 4: los números llegan escritos con formatNumber,
    // como en PatternsList, y la frase no usa `{pct, number}` (D109,
    // «Descartado»: next-intl formatea con «es» y no con «es-EC»).
    const nums = (locale: string) => ({
      pct: formatNumber(592.3, locale),
      weekday_avg: formatNumber(0.08, locale),
      overall_avg: formatNumber(0.01, locale),
    });
    const v = { weekday: tEs("admin.marketing.weekdays_plural.d0"), item: "Oveja Negra" };
    expect(tEs("admin.marketing.summary.finding", { ...v, ...nums("es") })).toBe(
      "Los domingos se vende un 592,3 % más de Oveja Negra que el promedio: 0,08 al día frente a 0,01."
    );
    expect(
      tEn("admin.marketing.summary.finding", {
        ...v,
        ...nums("en"),
        weekday: tEn("admin.marketing.weekdays_plural.d6"),
      })
    ).toBe(
      "On Saturdays, Oveja Negra sells 592.3% more than average: 0.08 per day versus 0.01."
    );
  });
});

describe("Sin repetir, sin anglicismos y sin decir lo que no es (hallazgos 18, 20, 44, 58 y 64)", () => {
  it("cada texto como se lee en el panel", () => {
    expect(
      tEs("admin.marketing.summary.prep_hint", { percentile: 75, weeks: 8 })
    ).not.toContain("Configuración → Operación");
    expect(es.admin.marketing.summary.prep_link).toContain("Configuración → Operación");
    expect(es.admin.menu.page.tip).not.toMatch(/\bTip\b/);
    expect(es.admin.marketing.subtitle).not.toContain("Sin inteligencia artificial");
    for (const text of [
      es.admin.inventory.stats.total,
      es.admin.inventory.form.open,
      es.admin.inventory.form.title,
      es.admin.inventory.page.empty,
      es.admin.inventory.help.step5,
    ]) {
      expect(text).not.toMatch(/\bitems?\b/i);
      expect(text).toMatch(/insumo/i);
    }
    // El RUC del dueño es una persona natural (formulario 102), no una sociedad (101).
    expect(es.admin.hr.annual.ps_source_placeholder).toContain("102");
  });
});
