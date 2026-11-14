import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { assetYearCloseState, openingIsSystemStart } from "@/lib/assets-reports-pure";

/**
 * Lote 4, frente p3 (revisión visual del 3-nov-2026): Activos → Reportes en
 * el primer ejercicio. El sistema de la base del dueño deprecia desde julio
 * de 2026: el cierre del ejercicio pedía doce meses (nunca iba a aparecer) y
 * «Dep. inicial» era el saldo de apertura de junio. Las cifras las da
 * `asset_reports` (`verificar-activos.sql` §3); aquí, lo que decide la
 * pantalla con ellas.
 */
const base = {
  fiscal_year: 2026,
  year_close: null,
  year_ready: false,
  opening_at: "2025-12-31",
};

describe("el cierre del ejercicio de Activos", () => {
  it("con diciembre cerrado se puede cerrar, aunque el ejercicio tenga seis meses", () => {
    expect(assetYearCloseState({ ...base, year_ready: true }, true)).toBe("ready");
    expect(assetYearCloseState({ ...base, year_ready: true }, false)).toBe(
      "no_permission"
    );
    expect(assetYearCloseState(base, true)).toBe("incomplete");
  });

  it("un ejercicio cerrado dice que está cerrado", () => {
    const closed = {
      closed_at: "2027-01-05T10:00:00Z",
      rate: 25,
      assets: 1,
      temporary_generated: 0,
      temporary_reversed: 0,
      tax_generated: 0,
      tax_reversed: 0,
      ledger: [],
    };
    expect(
      assetYearCloseState({ ...base, year_close: closed, year_ready: true }, true)
    ).toBe("closed");
  });

  it("la pantalla ya no cuenta doce meses: usa la regla de la base", () => {
    const view = readFileSync(
      join(process.cwd(), "components/admin/assets/ReportsView.tsx"),
      "utf8"
    );
    expect(view).not.toMatch(/MONTHS_IN_YEAR|months_closed\s*>=/);
    expect(view).toMatch(/assetYearCloseState\(data, canClose\)/);
  });
});

describe("la depreciación inicial del primer ejercicio", () => {
  it("es la del 31-dic anterior, salvo el año en que empieza el sistema", () => {
    expect(openingIsSystemStart({ fiscal_year: 2027, opening_at: "2026-12-31" })).toBe(
      false
    );
    // Primer mes del sistema: julio de 2026 → saldo inicial al 30-jun-2026.
    expect(openingIsSystemStart({ fiscal_year: 2026, opening_at: "2026-06-30" })).toBe(
      true
    );
  });
});
