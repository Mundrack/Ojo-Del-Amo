import { describe, expect, it } from "vitest";
import type { CartLine } from "@/lib/cart-store";
import { DEFAULT_PLAN } from "@/lib/guided-reservation-pure";
import { stepError, type StepContext } from "@/lib/guided-order-pure";
import { initialDetails, MAX_PEOPLE, MIN_PEOPLE } from "@/lib/order-flow-pure";
import { EMPTY_CHECKOUT_FORM } from "@/lib/order-payload-pure";
import { panelStepError, type PanelContext } from "@/lib/panel-order-pure";
import { cedulaCheckDigit } from "./oraculos-pedido";

/**
 * F-356 (D107.1): las reglas del checkout de antes del pedido guiado
 * (`detailsError`, `checkoutFormError` y `adminDetailsError`) se borraron. La
 * app valida con `stepError` (`guided-order-pure`) y `panelStepError`
 * (`panel-order-pure`). Aquí van los casos que solo probaban los validadores
 * viejos, ahora contra el código que corre; los que ya tenían prueba en
 * `pedido-guiado.test.ts` y `nueva-orden-guiada.test.ts` no se repiten.
 */
const NOW = new Date("2026-10-10T12:00:00-05:00");
/** 31 horas después de `NOW`: dentro de la ventana de la web. */
const RESERVATION = "2026-10-11T19:00";
const PIN = { lat: -0.1855, lng: -78.4853, source: "pin" as const };
/** Número de prueba con dígito verificador calculado (no es de nadie). */
const CEDULA = "171003406" + cedulaCheckDigit("171003406");
const FORM = { ...EMPTY_CHECKOUT_FORM, name: "Ana", phone: "0991234567" };

function line(partial: Partial<CartLine> = {}): CartLine {
  return {
    id: "l1",
    menu_item_id: "m1",
    name: "Oveja Negra",
    variant_label: null,
    unit_price: 5.5,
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

function guided(partial: Partial<StepContext> = {}): StepContext {
  return {
    orderType: "restaurante",
    details: initialDetails("restaurante", RESERVATION),
    form: { ...FORM, consentChecked: true },
    cart: [line()],
    degraded: false,
    overCap: false,
    needsConsent: false,
    now: NOW,
    ...partial,
  };
}

function panel(partial: Partial<PanelContext> = {}): PanelContext {
  return {
    orderType: "reserva",
    details: initialDetails("reserva", RESERVATION),
    customer: { name: "Ana", phone: "" },
    lines: [],
    plan: DEFAULT_PLAN,
    tables: 9,
    advance: "ninguno",
    payment: { paidNow: false, method: null },
    ...partial,
  };
}

describe("el paso «Dirección» del pedido guiado", () => {
  const home = { ...initialDetails("domicilio", ""), address: "Av. 1", location: PIN };
  const beyond = (mode: "reject" | "whatsapp") => ({
    status: "beyond" as const,
    mode,
    distanceM: 600,
  });

  it("sin dirección no se sigue", () => {
    expect(
      stepError(
        "direccion",
        guided({ orderType: "domicilio", details: initialDetails("domicilio", "") })
      )
    ).toBe("address_required");
  });

  it("fuera de zona con «no se entrega» no deja seguir; con «por WhatsApp», sí", () => {
    expect(
      stepError(
        "direccion",
        guided({
          orderType: "domicilio",
          details: { ...home, deliveryQuote: beyond("reject") },
        })
      )
    ).toBe("out_of_delivery_range");
    expect(
      stepError(
        "direccion",
        guided({
          orderType: "domicilio",
          details: { ...home, deliveryQuote: beyond("whatsapp") },
        })
      )
    ).toBeNull();
  });
});

describe("el paso «Reserva» del pedido guiado", () => {
  const reservation = (over: Partial<StepContext["details"]>) =>
    guided({
      orderType: "reserva",
      details: { ...initialDetails("reserva", RESERVATION), ...over },
    });

  it("de 1 a 50 personas, como la base (CP-16)", () => {
    expect(MIN_PEOPLE).toBe(1);
    expect(MAX_PEOPLE).toBe(50);
    expect(stepError("reserva", reservation({ peopleCount: 0 }))).toBe("people_required");
    expect(stepError("reserva", reservation({ peopleCount: MAX_PEOPLE + 1 }))).toBe(
      "people_required"
    );
    expect(stepError("reserva", reservation({ peopleCount: MIN_PEOPLE }))).toBeNull();
    expect(stepError("reserva", reservation({ peopleCount: MAX_PEOPLE }))).toBeNull();
  });

  it("una fecha fuera de la ventana de la web no sigue, y va antes que las personas", () => {
    expect(stepError("reserva", reservation({ reservationAt: "2026-10-10T12:30" }))).toBe(
      "reservation_datetime_invalid"
    );
    expect(stepError("reserva", reservation({ reservationAt: "no es fecha" }))).toBe(
      "reservation_datetime_invalid"
    );
    expect(
      stepError(
        "reserva",
        reservation({ reservationAt: "2026-10-09T12:00", peopleCount: 0 })
      )
    ).toBe("reservation_datetime_invalid");
  });
});

describe("el contacto y el comprobante del pedido guiado", () => {
  const retiro = (phone: string) =>
    stepError("retiro", guided({ orderType: "para_llevar", form: { ...FORM, phone } }));

  it("sin teléfono lo pide; con uno, de 7 a 15 dígitos y hasta 30 caracteres", () => {
    expect(retiro("")).toBe("phone_required");
    expect(retiro("0991")).toBe("phone_invalid");
    expect(retiro("0991234567890123")).toBe("phone_invalid");
    expect(retiro("(099) --- ---")).toBe("phone_invalid");
    // Más de 30 caracteres: la base lo rechaza aunque tenga 7 a 15 dígitos.
    expect(retiro("099 123 4567 · llamar después de las seis")).toBe("phone_invalid");
    expect(retiro("+593 99 123 4567")).toBeNull();
  });

  it("con factura, la cédula válida, un correo con «@» y la dirección", () => {
    const invoice = { ...FORM, billingType: "factura" as const, billingId: CEDULA };
    const comprobante = (form: StepContext["form"]) =>
      stepError("comprobante", guided({ form }));
    expect(comprobante(invoice)).toBe("invoice_email_required");
    expect(comprobante({ ...invoice, email: "sin-arroba" })).toBe(
      "invoice_email_required"
    );
    expect(comprobante({ ...invoice, email: "a@b.co" })).toBe("invoice_address_required");
    expect(
      comprobante({ ...invoice, email: "a@b.co", billingAddr: "Calle 1" })
    ).toBeNull();
  });

  it("la casilla de la política solo se pide cuando hace falta", () => {
    const table = { ...initialDetails("restaurante", RESERVATION), tableNumber: 4 };
    expect(
      stepError("confirmar", guided({ details: table, needsConsent: false, form: FORM }))
    ).toBeNull();
  });

  it("las alergias escritas, sin plato marcado, también piden la autorización", () => {
    const written = {
      ...initialDetails("restaurante", RESERVATION),
      allergyNotes: "maní",
    };
    expect(stepError("pedido", guided({ details: written }))).toBe(
      "allergy_consent_required"
    );
    expect(
      stepError("pedido", guided({ details: { ...written, healthConsent: true } }))
    ).toBeNull();
  });
});

describe("«Nueva orden» del panel: la reserva por teléfono", () => {
  it("sin hora o fuera de 1 a 50 personas no se sigue", () => {
    const datos = (over: Partial<PanelContext["details"]>) =>
      panelStepError(
        "datos",
        panel({ details: { ...initialDetails("reserva", RESERVATION), ...over } })
      );
    expect(datos({})).toBeNull();
    expect(datos({ reservationAt: "" })).toBe("reservation_required");
    expect(datos({ peopleCount: 0 })).toBe("reservation_required");
    expect(datos({ peopleCount: MAX_PEOPLE + 1 })).toBe("reservation_required");
    expect(datos({ peopleCount: MAX_PEOPLE })).toBeNull();
  });
});
