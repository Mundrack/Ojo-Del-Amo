import { describe, expect, it } from "vitest";
import {
  initialCenter,
  locationFromGps,
  locationFromPin,
  MAP_STYLE_URL,
  PIN_ZOOM,
  QUITO_CENTER,
  START_ZOOM,
} from "@/lib/delivery-map-pure";
import { MAP_HOSTS } from "@/lib/csp";
import { initialDetails } from "@/lib/order-flow-pure";
import {
  buildAdminOrderPayload,
  buildOrderPayload,
  EMPTY_CHECKOUT_FORM,
} from "@/lib/order-payload-pure";

/**
 * H15b: el mapa arma la ubicación sin pasar de lo que la base acepta, el
 * estilo sale del mismo origen que permite la CSP, y la ubicación viaja a
 * `create_order` solo en domicilio.
 */
describe("ubicación desde el mapa", () => {
  it("el GPS deja la precisión en metros enteros entre 0 y 10000", () => {
    expect(
      locationFromGps({ latitude: -0.1855371, longitude: -78.4853182, accuracy: 12.6 })
    ).toEqual({
      lat: -0.185537,
      lng: -78.485318,
      source: "gps",
      accuracy_m: 13,
    });
    expect(
      locationFromGps({ latitude: 0, longitude: 0, accuracy: 99999 }).accuracy_m
    ).toBe(10000);
    expect(locationFromGps({ latitude: 0, longitude: 0 })).not.toHaveProperty(
      "accuracy_m"
    );
  });
  it("el pin no lleva precisión y el mapa arranca en Quito o en el pin", () => {
    expect(locationFromPin(-78.48, -0.18)).toEqual({
      lat: -0.18,
      lng: -78.48,
      source: "pin",
    });
    expect(initialCenter(null)).toEqual({ center: QUITO_CENTER, zoom: START_ZOOM });
    expect(initialCenter({ lat: -0.2, lng: -78.5, source: "pin" })).toEqual({
      center: [-78.5, -0.2],
      zoom: PIN_ZOOM,
    });
  });
  it("el estilo del mapa sale del origen que permite la CSP", () => {
    expect(MAP_STYLE_URL.startsWith(`${MAP_HOSTS}/`)).toBe(true);
  });
});

describe("la ubicación en create_order", () => {
  const pin = { lat: -0.1855, lng: -78.4853, source: "pin" as const };
  const form = { ...EMPTY_CHECKOUT_FORM, name: "Ana", phone: "0991234567" };
  it("viaja solo en domicilio, en la web y en el panel", () => {
    const delivery = {
      ...initialDetails("domicilio", "2026-10-11T19:00"),
      location: pin,
    };
    expect(buildOrderPayload(delivery, form, "r", null, "v").location).toEqual(pin);
    const takeaway = { ...delivery, orderType: "para_llevar" as const };
    expect(buildOrderPayload(takeaway, form, "r", null, "v").location).toBeNull();
    expect(
      buildAdminOrderPayload(delivery, { name: "Ana", phone: "" }, "r", null).location
    ).toEqual(pin);
    expect(
      buildAdminOrderPayload(
        { ...delivery, location: null },
        { name: "Ana", phone: "" },
        "r",
        null
      ).location
    ).toBeNull();
  });
});
