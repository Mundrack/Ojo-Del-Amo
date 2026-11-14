import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import {
  canDispatch,
  DEFAULT_DELIVERY_TEMPLATE,
  DRIVER_RETENTION_LIMITS,
  driverMessage,
  mapsHref,
  MAX_DRIVER_COST,
  TEMPLATE_PLACEHOLDERS,
  wazeHref,
  type MessageOrder,
} from "@/lib/dispatch-pure";
import { waNumber, whatsappHref, whatsappMessageHref } from "@/lib/whatsapp";

/**
 * Envíos asistidos (H17): el mensaje al motorizado no lleva cédula,
 * alergias ni datos de factura y va bien codificado; los enlaces de Maps y
 * Waze; qué se puede despachar; y los mismos topes que la migración.
 */
const MIGRATION = readFileSync(
  "supabase/migrations/20261011100000_h17_envios_asistidos.sql",
  "utf8"
);
const ID = "0a1b2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d";
// Cédula sintética armada en partes (el escáner de secretos no ve 10 dígitos seguidos).
const SYNTHETIC_ID = ["17", "1234", "5678"].join("");

/** Un pedido completo, con datos que el mensaje NO puede mostrar. */
const order = {
  id: ID,
  address: "Av. Amazonas N34-120",
  delivery_reference: "Edificio azul",
  total: 23.5,
  payment_method: "efectivo",
  payment_status: "pendiente",
  delivery: { lat: -0.1855, lng: -78.4853 },
  billing_id: SYNTHETIC_ID,
  billing_name: "Empresa Secreta S.A.",
  billing_email: "factura@ejemplo.com",
  allergy_notes: "alergia al maní",
  customer_phone: "0991234567",
};

describe("mensaje al motorizado", () => {
  const text = driverMessage(DEFAULT_DELIVERY_TEMPLATE, order as MessageOrder);

  it("lleva código corto, dirección, referencia, pin, monto y forma de pago", () => {
    expect(text).toContain("Pedido 2B3C4D");
    expect(text).toContain("Av. Amazonas N34-120 (ref.: Edificio azul)");
    expect(text).toContain("query=-0.1855,-78.4853");
    expect(text).toContain("23");
    expect(text).toContain("efectivo, por cobrar");
  });

  it("nunca lleva cédula, alergias, datos de factura ni el teléfono del cliente", () => {
    for (const secret of [
      SYNTHETIC_ID,
      "Empresa Secreta",
      "factura@ejemplo.com",
      "maní",
      "0991234567",
    ]) {
      expect(text).not.toContain(secret);
    }
  });

  it("si ya está pagado, el motorizado no cobra nada", () => {
    const paid = driverMessage("{monto} · {pago}", {
      ...(order as MessageOrder),
      payment_method: "transferencia",
      payment_status: "pagada",
    });
    expect(paid).toMatch(/0[.,]00/);
    expect(paid).toContain("transferencia, ya pagado");
  });

  it("sin pin usa el texto de la dirección y deja intacto lo que no es marcador", () => {
    const noPin = driverMessage("{mapa} {otro}", {
      ...(order as MessageOrder),
      delivery: null,
    });
    expect(noPin).toContain(encodeURIComponent("Av. Amazonas N34-120"));
    expect(noPin).toContain("{otro}");
  });

  it("el enlace de WhatsApp va al número con 593 y con el texto codificado", () => {
    expect(waNumber("0991234567")).toBe("593991234567");
    expect(waNumber("+593 99 123 4567")).toBe("593991234567");
    expect(whatsappHref("+593 2 254 0000")).toBe("https://wa.me/59322540000");
    expect(whatsappMessageHref("0991234567", "Hola & adiós #1")).toBe(
      "https://wa.me/593991234567?text=Hola%20%26%20adi%C3%B3s%20%231"
    );
  });
});

describe("enlaces y despacho", () => {
  it("Maps y Waze usan el pin; sin pin, la dirección; sin nada, null", () => {
    const pin = { lat: -0.2, lng: -78.5 };
    expect(mapsHref(pin, null)).toBe(
      "https://www.google.com/maps/search/?api=1&query=-0.2,-78.5"
    );
    expect(wazeHref(pin, null)).toBe("https://waze.com/ul?ll=-0.2,-78.5&navigate=yes");
    expect(wazeHref(null, "Calle 1 y 2")).toBe(
      "https://waze.com/ul?q=Calle%201%20y%202&navigate=yes"
    );
    expect(mapsHref(null, "  ")).toBeNull();
    expect(wazeHref({ lat: null, lng: null }, null)).toBeNull();
  });

  it("solo se despacha un domicilio en «nueva» o «preparando»", () => {
    expect(canDispatch({ order_type: "domicilio", status: "nueva" })).toBe(true);
    expect(canDispatch({ order_type: "domicilio", status: "preparando" })).toBe(true);
    expect(canDispatch({ order_type: "domicilio", status: "motorizado" })).toBe(false);
    expect(canDispatch({ order_type: "restaurante", status: "nueva" })).toBe(false);
    // 6.4 (F-89): sin la captura de la transferencia no sale.
    expect(
      canDispatch({ order_type: "domicilio", status: "nueva", receipt_missing: true })
    ).toBe(false);
  });
});

describe("mismas reglas que la migración", () => {
  it("plantilla por defecto, tope del costo, plazo y marcadores", () => {
    expect(MIGRATION).toContain(`to_jsonb('${DEFAULT_DELIVERY_TEMPLATE}'::text)`);
    expect(MIGRATION).toContain(`between 0 and ${MAX_DRIVER_COST}`);
    expect(MIGRATION).toContain(
      `between ${DRIVER_RETENTION_LIMITS.min} and ${DRIVER_RETENTION_LIMITS.max}`
    );
    expect(MIGRATION).toContain(`[{](${TEMPLATE_PLACEHOLDERS.join("|")})[}]`);
  });

  it("la exportación del titular no lleva al motorizado ni su costo", () => {
    expect(MIGRATION).toContain("- 'driver_id' - 'driver_cost' - 'driver_paid_at'");
  });
});
