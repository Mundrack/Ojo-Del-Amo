import { beforeEach, describe, expect, it } from "vitest";
import {
  addToCart,
  clearCart,
  getCart,
  keepAccounts,
  type CartLine,
} from "@/lib/cart-store";
import { makeDraft, parseDraft } from "@/lib/guided-draft-pure";
import { stepError, stepsFor, type StepContext } from "@/lib/guided-order-pure";
import {
  accountNames,
  accountsError,
  advanceAmount,
  DEFAULT_PLAN,
  linesByAccount,
  MAX_ACCOUNT_NAME,
  MAX_ACCOUNTS,
  parsePlan,
  resizeAccounts,
  type ReservationPlan,
} from "@/lib/guided-reservation-pure";
import { initialDetails } from "@/lib/order-flow-pure";
import { EMPTY_CHECKOUT_FORM } from "@/lib/order-payload-pure";
import {
  buildReservationPayload,
  reservationAccounts,
} from "@/lib/reservation-payload-pure";
import { cedulaCheckDigit } from "./oraculos-pedido";

/**
 * La reserva por cuentas en la web (6.1, parte B, docs/42): las cuentas y sus
 * nombres, «Pidiendo para», el anticipo (todo o la mitad, como lo redondea la
 * base), el borrador y lo que viaja a `create_reservation`.
 */
const UUID = "11111111-1111-4111-8111-111111111111";
const NOW = new Date("2026-10-10T12:00:00-05:00");
const RESERVATION = "2026-10-11T19:00";
const CEDULA = "171003406" + cedulaCheckDigit("171003406");
const SPLIT: ReservationPlan = {
  split: true,
  accounts: ["Ana", "Luis", "Familia Pérez"],
  active: 1,
  advance: "mitad",
};

function line(partial: Partial<CartLine> = {}): CartLine {
  return {
    id: "l1",
    menu_item_id: UUID,
    name: "Rack de Cordero",
    variant_label: null,
    unit_price: 16.5,
    combo_extra_price: 0,
    quantity: 1,
    combo: false,
    notes: null,
    modifiers: [],
    addons: [],
    allergens: [],
    ...partial,
  };
}

function ctx(partial: Partial<StepContext> = {}): StepContext {
  return {
    orderType: "reserva",
    details: initialDetails("reserva", RESERVATION),
    form: { ...EMPTY_CHECKOUT_FORM, name: "Ana", phone: "0991234567" },
    cart: [line()],
    degraded: false,
    overCap: false,
    needsConsent: false,
    plan: SPLIT,
    now: NOW,
    ...partial,
  };
}

describe("las cuentas de la reserva", () => {
  it("la reserva pasa por las cuentas y el anticipo, no por la forma de pago", () => {
    const steps = stepsFor("reserva");
    expect(steps.indexOf("cuentas")).toBeLessThan(steps.indexOf("carta"));
    expect(steps).toContain("anticipo");
    expect(steps).not.toContain("pago");
  });

  it("separadas, cada una con nombre y sin repetir (sin importar mayúsculas)", () => {
    expect(accountsError(DEFAULT_PLAN)).toBeNull();
    expect(accountsError(SPLIT)).toBeNull();
    expect(accountsError({ ...SPLIT, accounts: ["Ana", " "] })).toBe(
      "account_name_required"
    );
    expect(accountsError({ ...SPLIT, accounts: ["Ana", " ana "] })).toBe(
      "account_name_repeated"
    );
    expect(stepError("cuentas", ctx({ plan: { ...SPLIT, accounts: ["", "x"] } }))).toBe(
      "account_name_required"
    );
  });

  it("de 2 a 8, conservando los nombres, y la activa sigue existiendo", () => {
    const two = resizeAccounts(SPLIT, 1);
    expect(two.accounts).toEqual(["Ana", "Luis"]);
    expect(resizeAccounts(SPLIT, 99).accounts).toHaveLength(MAX_ACCOUNTS);
    expect(resizeAccounts({ ...SPLIT, active: 2 }, 2).active).toBe(1);
  });

  it("una sola cuenta va a nombre del titular; los nombres se recortan", () => {
    expect(accountNames(DEFAULT_PLAN, "  Ana Pérez ")).toEqual(["Ana Pérez"]);
    const long = "x".repeat(MAX_ACCOUNT_NAME + 5);
    expect(accountNames({ ...SPLIT, accounts: [long, "Luis"] }, "")[0]).toHaveLength(
      MAX_ACCOUNT_NAME
    );
  });

  it("cada plato va a su cuenta; una cuenta que ya no está cae en la última", () => {
    const cart = [
      line({ id: "a", account: 0 }),
      line({ id: "b", account: 1 }),
      line({ id: "c", account: 5 }),
    ];
    const groups = linesByAccount(cart, 3);
    expect(groups.map((g) => g.map((l) => l.id))).toEqual([["a"], ["b"], ["c"]]);
    expect(linesByAccount(cart, 1)[0]).toHaveLength(3);
  });
});

describe("el carrito con cuentas", () => {
  beforeEach(() => clearCart());

  it("el mismo plato en dos cuentas son dos líneas; con menos cuentas, pasa a la primera", () => {
    const { id: _id, quantity: _q, ...base } = line();
    void _id;
    void _q;
    addToCart({ ...base, account: 0 });
    addToCart({ ...base, account: 2 });
    addToCart({ ...base, account: 2 });
    expect(getCart().map((l) => [l.account, l.quantity])).toEqual([
      [0, 1],
      [2, 2],
    ]);
    keepAccounts(2);
    expect(getCart().map((l) => l.account)).toEqual([0, 0]);
  });
});

describe("el anticipo", () => {
  it("todo o la mitad, con el medio centavo hacia arriba como la base", () => {
    expect(advanceAmount(22.5, "total")).toBe(22.5);
    expect(advanceAmount(22.5, "mitad")).toBe(11.25);
    expect(advanceAmount(10.25, "mitad")).toBe(5.13);
    expect(advanceAmount(0.29, "mitad")).toBe(0.15);
  });

  it("en la web no hay paso de forma de pago; la captura del anticipo puede llegar después (6.4)", () => {
    expect(stepError("anticipo", ctx())).toBeNull();
    expect(stepError("confirmar", ctx())).toBeNull();
  });

  it("con cuentas separadas no se pide la factura aquí: sale en el local", () => {
    const form = { ...EMPTY_CHECKOUT_FORM, name: "Ana", phone: "0991234567" };
    expect(stepError("comprobante", ctx({ overCap: true, form }))).toBeNull();
    expect(
      stepError("comprobante", ctx({ overCap: true, form, plan: DEFAULT_PLAN }))
    ).toBe("billing_required");
  });
});

describe("el borrador guarda las cuentas", () => {
  it("vuelven igual, y lo raro se corrige (regla S11)", () => {
    const details = initialDetails("reserva", RESERVATION);
    const draft = makeDraft(
      "reserva",
      "carta",
      details,
      { name: "Ana", phone: "0991234567" },
      SPLIT,
      NOW.getTime()
    );
    expect(parseDraft(JSON.parse(JSON.stringify(draft)), NOW.getTime())?.plan).toEqual(
      SPLIT
    );
    expect(parsePlan({ split: true, accounts: ["solo una"], active: 7 })).toEqual({
      split: false,
      accounts: ["solo una"],
      active: 0,
      advance: "total",
    });
    const many = parsePlan({
      split: true,
      accounts: Array.from({ length: 20 }, (_, i) => `C${i}`),
      active: 3,
      advance: "mitad",
    });
    expect(many.accounts).toHaveLength(MAX_ACCOUNTS);
    expect(many.active).toBe(3);
    expect(parsePlan("basura")).toEqual(DEFAULT_PLAN);
  });
});

describe("lo que viaja a create_reservation", () => {
  const details = { ...initialDetails("reserva", RESERVATION), peopleCount: 6 };
  const invoice = {
    ...EMPTY_CHECKOUT_FORM,
    name: "Ana",
    phone: "0991234567",
    billingType: "factura" as const,
    billingId: CEDULA,
    email: "ana@ejemplo.ec",
    billingAddr: "Quito",
  };

  it("sin precios ni monto del anticipo: lo calcula la base con el plan", () => {
    const p = buildReservationPayload(
      details,
      invoice,
      SPLIT,
      UUID,
      "https://x/r.png",
      "v1"
    );
    expect(p).toMatchObject({
      client_ref: UUID,
      customer_name: "Ana",
      people_count: 6,
      advance_plan: "mitad",
      payment_method: "transferencia",
      payment_receipt_url: "https://x/r.png",
      consent_version: "v1",
    });
    expect(Object.keys(p)).not.toContain("advance_due");
    expect(Object.keys(p)).not.toContain("total");
  });

  it("con cuentas separadas no viajan datos de factura; con una sola, sí", () => {
    const split = buildReservationPayload(details, invoice, SPLIT, UUID, null, "v1");
    expect(Object.keys(split).some((k) => k.startsWith("billing_"))).toBe(false);
    const one = buildReservationPayload(details, invoice, DEFAULT_PLAN, UUID, null, "v1");
    expect(one).toMatchObject({ billing_type: "factura", billing_id: CEDULA });
  });

  it("cada cuenta con sus platos, en orden; la vacía viaja sin platos", () => {
    const cart = [
      line({ id: "a", account: 0, quantity: 2 }),
      line({ id: "b", account: 1 }),
    ];
    const accounts = reservationAccounts(SPLIT, "Ana", cart);
    expect(accounts.map((a) => [a.name, a.items.length])).toEqual([
      ["Ana", 1],
      ["Luis", 1],
      ["Familia Pérez", 0],
    ]);
    expect(accounts[0]?.items[0]).toMatchObject({ menu_item_id: UUID, quantity: 2 });
    expect(Object.keys(accounts[0]?.items[0] ?? {})).not.toContain("unit_price");
    expect(reservationAccounts(DEFAULT_PLAN, " Ana ", cart)).toEqual([
      { name: "Ana", items: expect.any(Array) },
    ]);
  });
});
