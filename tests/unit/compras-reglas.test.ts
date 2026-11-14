import { describe, expect, it } from "vitest";
import {
  PURCHASE_BACK_DAYS,
  purchaseDateWindow,
  purchaseDayAllowed,
  purchaseErrorField,
  purchaseUnitFor,
} from "@/lib/purchase-rules-pure";
import { STOCK_REASON_MIN, stockReasonMissing } from "@/lib/stock-rules-pure";

/**
 * D89 (F-317, F-318) y D90 (F-326): lo que «Nueva compra» y el editor de la
 * cantidad de Inventario repiten de la base para avisar en su campo (espejo
 * B12). La base lo vuelve a validar y manda; lo prueban
 * `verificar-gastos-y-compras.sql` y `verificar-inventario.sql` §4.
 */
describe("la ventana de la fecha de una compra (D89, F-317)", () => {
  it("el día 2 del mes admite hasta 7 días atrás, en el mes anterior", () => {
    expect(PURCHASE_BACK_DAYS).toBe(7);
    expect(purchaseDateWindow("2026-11-02")).toEqual({
      minDay: "2026-10-26",
      maxDay: "2026-11-02",
    });
    expect(purchaseDayAllowed("2026-10-26", "2026-11-02")).toBe(true);
    expect(purchaseDayAllowed("2026-10-25", "2026-11-02")).toBe(false);
  });

  it("el día 20 admite desde el primero del mes, que es más antiguo que 7 días", () => {
    expect(purchaseDateWindow("2026-10-20")).toEqual({
      minDay: "2026-10-01",
      maxDay: "2026-10-20",
    });
    expect(purchaseDayAllowed("2026-10-01", "2026-10-20")).toBe(true);
    expect(purchaseDayAllowed("2026-09-30", "2026-10-20")).toBe(false);
  });

  it("nunca mañana, y cruza el año y febrero", () => {
    expect(purchaseDayAllowed("2026-10-21", "2026-10-20")).toBe(false);
    expect(purchaseDayAllowed("2026-10-20", "2026-10-20")).toBe(true);
    expect(purchaseDateWindow("2027-01-03").minDay).toBe("2026-12-27");
    expect(purchaseDateWindow("2028-03-05").minDay).toBe("2028-02-27");
  });
});

describe("la unidad de una compra ligada a un insumo (D89, F-318)", () => {
  it("manda la del insumo; sin insumo, la elegida", () => {
    expect(purchaseUnitFor({ unit: "kg" }, "unidad")).toBe("kg");
    expect(purchaseUnitFor(null, "unidad")).toBe("unidad");
  });

  it("el mensaje de la base va al campo de la fecha o de la unidad", () => {
    expect(purchaseErrorField("invalid_date")).toBe("date");
    expect(purchaseErrorField("invalid_unit")).toBe("unit");
    expect(purchaseErrorField("internal_error")).toBeNull();
  });
});

describe("el motivo de lo que baja el stock (D90, F-326)", () => {
  it("bajar la cantidad con un ajuste lo pide; subirla o dejarla igual, no", () => {
    expect(stockReasonMissing("ajuste", 4, 10, "")).toBe(true);
    expect(stockReasonMissing("ajuste", 4, 10, " ok ")).toBe(true);
    expect(stockReasonMissing("ajuste", 4, 10, "conteo del lunes")).toBe(false);
    expect(stockReasonMissing("ajuste", 12, 10, "")).toBe(false);
    expect(stockReasonMissing("ajuste", 10, 10, "")).toBe(false);
  });

  it("toda merma lo pide, de al menos 3 caracteres", () => {
    expect(STOCK_REASON_MIN).toBe(3);
    expect(stockReasonMissing("merma", 2, 10, "")).toBe(true);
    expect(stockReasonMissing("merma", 2, 10, "se mojó")).toBe(false);
  });
});
