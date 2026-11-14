import { describe, expect, it } from "vitest";
import {
  buyerIdDigits,
  mergeBuyerData,
  parseBuyerLookup,
  shouldLookup,
} from "@/lib/billing-lookup-pure";
import type { ChargeBilling } from "@/lib/billing-rule-pure";

/**
 * Los datos del comprador por su cédula en «Cobrar» (pedido del dueño del
 * 28-oct): cuándo se pregunta y qué campos se llenan. Identificaciones
 * inventadas que pasan el verificador, nunca de personas reales.
 */

// Las de verificar-datos-por-cedula.sql: provincia 30 y una racha de ceros.
// Solo cuentan la primera cifra (3·2 = 6) y la novena (2·2 = 4): suma 10,
// verificador 0. El RUC es esa identificación con 001 (el RUC va por formato).
const TEST_ID = "3000000020";
const RUC = "3000000020001";

const blank: ChargeBilling = {
  type: "factura",
  id: TEST_ID,
  name: "",
  email: "",
  address: "",
};
const found = {
  name: "Comprador de Prueba",
  email: "prueba@example.com",
  address: "Av. Inventada 123",
};

describe("shouldLookup", () => {
  it("pregunta con una cédula o un RUC completos y válidos", () => {
    expect(shouldLookup(TEST_ID)).toBe(true);
    expect(shouldLookup(RUC)).toBe(true);
    expect(shouldLookup(" 300000002-0 ")).toBe(true);
  });

  it("no pregunta a medias, con el verificador mal ni a consumidor final", () => {
    expect(shouldLookup(TEST_ID.slice(0, 9))).toBe(false);
    expect(shouldLookup("3000000021")).toBe(false);
    expect(shouldLookup("300000002012")).toBe(false);
    expect(shouldLookup("9999999999")).toBe(false);
    expect(shouldLookup("9999999999999")).toBe(false);
    expect(shouldLookup("")).toBe(false);
  });

  it("buyerIdDigits deja solo los dígitos", () => {
    expect(buyerIdDigits(" 30-0000 0020 ")).toBe(TEST_ID);
  });
});

describe("parseBuyerLookup", () => {
  it("lee al comprador encontrado y recorta los textos", () => {
    expect(
      parseBuyerLookup({
        ok: true,
        found: true,
        name: " Comprador ",
        email: null,
        address: " Calle 1 ",
      })
    ).toEqual({ name: "Comprador", email: "", address: "Calle 1" });
  });

  it("sin coincidencia, sin nombre o con error, null", () => {
    expect(parseBuyerLookup({ ok: true, found: false })).toBeNull();
    expect(parseBuyerLookup({ ok: true, found: true, name: "  " })).toBeNull();
    expect(parseBuyerLookup({ ok: false, error: "forbidden", message: "x" })).toBeNull();
    expect(parseBuyerLookup(null)).toBeNull();
    expect(parseBuyerLookup("x")).toBeNull();
  });
});

describe("mergeBuyerData", () => {
  it("llena los campos vacíos y dice cuáles", () => {
    const { billing, filled } = mergeBuyerData(blank, found, {});
    expect(billing).toEqual({ ...blank, ...found });
    expect(filled).toEqual(["name", "email", "address"]);
  });

  it("nunca pisa lo que la caja escribió en el cuadro", () => {
    const typed = {
      ...blank,
      name: "Lo que escribió la caja",
      email: "caja@example.com",
    };
    const { billing, filled } = mergeBuyerData(typed, found, { name: true, email: true });
    expect(billing.name).toBe("Lo que escribió la caja");
    expect(billing.email).toBe("caja@example.com");
    expect(billing.address).toBe(found.address);
    expect(filled).toEqual(["address"]);
  });

  it("reemplaza el nombre que trajo el pedido si la caja no lo tocó", () => {
    const prefilled = { ...blank, name: "Mesa 4" };
    const { billing, filled } = mergeBuyerData(prefilled, found, {});
    expect(billing.name).toBe(found.name);
    expect(filled).toContain("name");
  });

  it("un campo que la caja tocó y dejó vacío sí se llena", () => {
    const { billing } = mergeBuyerData(blank, found, { email: true });
    expect(billing.email).toBe(found.email);
  });

  it("lo encontrado vacío no borra nada y lo igual no cuenta como llenado", () => {
    const current = { ...blank, name: found.name, address: "Dirección de antes" };
    const { billing, filled } = mergeBuyerData(current, { ...found, address: "" }, {});
    expect(billing.address).toBe("Dirección de antes");
    expect(filled).toEqual(["email"]);
  });

  it("no cambia el tipo ni la identificación", () => {
    const { billing } = mergeBuyerData(blank, found, {});
    expect(billing.type).toBe("factura");
    expect(billing.id).toBe(TEST_ID);
  });
});
