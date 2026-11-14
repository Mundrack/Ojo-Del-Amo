import { describe, expect, it } from "vitest";
import {
  DEFAULT_PEOPLE,
  findWantedItem,
  initialDetails,
  paymentFor,
  pickerCartLine,
  pickerUnitPrice,
  type OrderDetails,
} from "@/lib/order-flow-pure";
import {
  buildOrderPayload,
  cartToItems,
  EMPTY_CHECKOUT_FORM,
} from "@/lib/order-payload-pure";
import {
  RESERVATION_MAX_DAYS,
  RESERVATION_MIN_LEAD_MINUTES,
  reservationInputBounds,
  reservationInstant,
  reservationWindowError,
} from "@/lib/reservation-window-pure";
import { cedulaCheckDigit } from "./oraculos-pedido";

/**
 * Reglas del flujo de pedido público (H13a): las mismas que tenía
 * `OrderFlow.tsx` antes de partirlo, ahora sin React y con prueba.
 */
const base: OrderDetails = initialDetails("restaurante", "2026-10-11T19:00");
/** «Ahora» fijo para la ventana de la reserva: 31 horas antes de la de `base`. */
const NOW = new Date("2026-10-10T12:00:00-05:00");
/** Número de prueba con dígito verificador calculado (no es de nadie). */
const CEDULA = "171003406" + cedulaCheckDigit("171003406");

describe("detalles iniciales y forma de pago", () => {
  it("nace con transferencia, sin mesa y dos personas", () => {
    expect(base.payment).toBe("transferencia");
    expect(base.tableNumber).toBeNull();
    expect(base.peopleCount).toBe(DEFAULT_PEOPLE);
  });
  it("con las opciones de fábrica, lo que la web no ofrece vuelve a transferencia", () => {
    expect(paymentFor("restaurante", "efectivo")).toBe("efectivo");
    expect(paymentFor("restaurante", "tarjeta")).toBe("tarjeta");
    expect(paymentFor("para_llevar", "tarjeta")).toBe("tarjeta");
    expect(paymentFor("domicilio", "efectivo")).toBe("transferencia");
    expect(paymentFor("domicilio", "tarjeta")).toBe("transferencia");
    expect(paymentFor("reserva", "tarjeta")).toBe("transferencia");
  });
});

describe("ventana de la reserva web (1.7, flujo-1)", () => {
  it("anticipación mínima más estricta que la base y el mismo tope de 90 días", () => {
    expect(RESERVATION_MIN_LEAD_MINUTES).toBeGreaterThan(5);
    expect(RESERVATION_MAX_DAYS).toBe(90);
  });
  it("vacía, mal escrita o con segundos: no es una fecha que la base vaya a aceptar", () => {
    expect(reservationWindowError("", NOW)).toBe("reservation_datetime_required");
    expect(reservationWindowError("mañana a las 8", NOW)).toBe(
      "reservation_datetime_invalid"
    );
    expect(reservationWindowError("2026-10-11T19:00:30", NOW)).toBe(
      "reservation_datetime_invalid"
    );
    expect(reservationWindowError("2026-13-01T19:00", NOW)).toBe(
      "reservation_datetime_invalid"
    );
    expect(reservationInstant("2026-13-01T19:00")).toBeNull();
    expect(reservationInstant("2026-10-11T19:00")?.toISOString()).toBe(
      "2026-10-12T00:00:00.000Z"
    );
  });
  it("acepta desde la anticipación mínima hasta el tope, en hora de Ecuador", () => {
    expect(reservationWindowError("2026-10-10T12:59", NOW)).toBe(
      "reservation_datetime_invalid"
    );
    expect(reservationWindowError("2026-10-10T13:00", NOW)).toBeNull();
    expect(reservationWindowError("2027-01-08T12:00", NOW)).toBeNull();
    expect(reservationWindowError("2027-01-08T12:01", NOW)).toBe(
      "reservation_datetime_invalid"
    );
    expect(reservationWindowError("2026-10-09T19:00", NOW)).toBe(
      "reservation_datetime_invalid"
    );
  });
  it("min y max del campo: elegir justo el mínimo o el máximo vale", () => {
    expect(reservationInputBounds(NOW)).toEqual({
      min: "2026-10-10T13:00",
      max: "2027-01-08T12:00",
    });
    // Con segundos, el mínimo sube al minuto siguiente (el campo no tiene segundos).
    const withSeconds = new Date("2026-10-10T12:00:30-05:00");
    const bounds = reservationInputBounds(withSeconds);
    expect(bounds.min).toBe("2026-10-10T13:01");
    expect(reservationWindowError(bounds.min, withSeconds)).toBeNull();
    expect(reservationWindowError(bounds.max, withSeconds)).toBeNull();
    expect(reservationWindowError("2026-10-10T13:00", withSeconds)).toBe(
      "reservation_datetime_invalid"
    );
  });
});

describe("utilidades", () => {
  it("encuentra el plato de ?item= sin castear nada", () => {
    const items = [{ name: "Rack de Cordero" }, { name: "Oveja Negra" }];
    expect(findWantedItem(items, "oveja%20negra")?.name).toBe("Oveja Negra");
    expect(findWantedItem(items, "%E0%A4%A")).toBeNull();
    expect(findWantedItem(items, null)).toBeNull();
    expect(findWantedItem(items, "nada")).toBeNull();
  });
});

describe("checkout: la carga de create_order", () => {
  const form = {
    ...EMPTY_CHECKOUT_FORM,
    name: "Ana",
    phone: "0991234567",
    consentChecked: true,
  };
  it("arma p_order como la web de siempre: solo lo del tipo, factura solo si aplica", () => {
    const details: OrderDetails = {
      ...base,
      orderType: "domicilio",
      address: " Av. 1 ",
      reference: "casa",
      notes: " sin cebolla ",
      allergyNotes: "",
      healthConsent: false,
    };
    const p = buildOrderPayload(details, form, "ref-1", null, "2026-10-09");
    expect(p).toMatchObject({
      client_ref: "ref-1",
      customer_name: "Ana",
      order_type: "domicilio",
      address: "Av. 1",
      delivery_reference: "casa",
      table_number: null,
      people_count: null,
      reservation_at: null,
      billing_type: "consumidor_final",
      billing_id: null,
      billing_email: null,
      billing_address: null,
      notes: "sin cebolla",
      allergy_notes: null,
      consent_version: "2026-10-09",
      payment_receipt_url: null,
    });
    const table = buildOrderPayload(
      { ...base, tableNumber: 4 },
      form,
      "r",
      "https://x/y",
      "v"
    );
    expect(table.table_number).toBe(4);
    expect(table.address).toBeNull();
    expect(table.payment_receipt_url).toBe("https://x/y");
    const reservation = buildOrderPayload(
      { ...base, orderType: "reserva", peopleCount: 3 },
      form,
      "r",
      null,
      "v"
    );
    expect(reservation.people_count).toBe(3);
    expect(typeof reservation.reservation_at).toBe("string");
    const invoice = buildOrderPayload(
      base,
      {
        ...form,
        billingType: "factura",
        billingId: CEDULA,
        email: "a@b.co",
        billingAddr: "C 1",
      },
      "r",
      null,
      "v"
    );
    expect(invoice).toMatchObject({
      billing_type: "factura",
      billing_id: CEDULA,
      billing_email: "a@b.co",
      billing_address: "C 1",
    });
  });
  it("las líneas del carrito viajan con id, variante, cantidad, combo y notas", () => {
    expect(
      cartToItems([
        {
          id: "l1",
          menu_item_id: "m1",
          name: "Rack",
          variant_label: null,
          unit_price: 1,
          combo_extra_price: 0,
          quantity: 2,
          combo: false,
        },
      ])
    ).toEqual([
      {
        menu_item_id: "m1",
        variant_label: null,
        variant_key: null,
        quantity: 2,
        combo: false,
        notes: null,
        modifiers: [],
        addons: [],
        allergens: [],
      },
    ]);
  });
});

describe("selector de plato", () => {
  const burger = { id: "m1", name: "Oveja Negra", price: null, combo_extra_price: 2 };
  const double = { key: "doble", label: "Doble", price: 7 };
  it("el precio unitario suma la variante y el combo; sin variante usa el precio fijo", () => {
    expect(pickerUnitPrice(burger, double, true)).toBe(9);
    expect(pickerUnitPrice(burger, double, false)).toBe(7);
    expect(pickerUnitPrice({ price: 2.25, combo_extra_price: null }, null, true)).toBe(
      2.25
    );
  });
  it("la línea del carrito lleva el id de la base, y null si viene del catálogo de respaldo", () => {
    expect(pickerCartLine(burger, double, true, 2, "  sin tocino ")).toEqual({
      menu_item_id: "m1",
      name: "Oveja Negra",
      variant_label: "Doble",
      variant_key: "doble",
      unit_price: 7,
      combo_extra_price: 2,
      combo: true,
      quantity: 2,
      notes: "sin tocino",
      modifiers: [],
    });
    expect(
      pickerCartLine({ ...burger, id: "local-3" }, null, false, 1, "").menu_item_id
    ).toBeNull();
  });
});
