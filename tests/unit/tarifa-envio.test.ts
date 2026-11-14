import { describe, expect, it } from "vitest";
import {
  adminDeliveryFee,
  beyondFromSetting,
  deliveryFeeFor,
  deliveryFeeNote,
  deliveryRejected,
  orderTotal,
  parseManualFee,
  quoteFromZone,
  tiersError,
  tiersFromSetting,
  tiersToSetting,
  type FeeTier,
} from "@/lib/delivery-fee-pure";
import { initialDetails } from "@/lib/order-flow-pure";
import { quoteForDistance } from "./oraculos-pedido";

/** Los tramos que pidió el dueño el 2026-10-12 (DR22). */
const OWNER: FeeTier[] = [
  { upToM: 100, fee: 0 },
  { upToM: 300, fee: 1 },
  { upToM: 400, fee: 2 },
];
const PIN = { lat: -0.1855, lng: -78.4853, source: "pin" as const };

describe("Tarifa de envío por distancia (DR22)", () => {
  it("cobra lo mismo que la base en cada tramo, con el límite incluido", () => {
    const fee = (m: number) => {
      const q = quoteForDistance(m, OWNER, "whatsapp");
      return q.status === "quoted" ? q.fee : q.status;
    };
    expect([fee(50), fee(100), fee(101), fee(250), fee(300), fee(380), fee(400)]).toEqual(
      [0, 0, 1, 1, 1, 2, 2]
    );
    expect(quoteForDistance(600, OWNER, "reject")).toEqual({
      status: "beyond",
      mode: "reject",
      distanceM: 600,
    });
    expect(quoteForDistance(50, [], "whatsapp")).toEqual({ status: "off" });
  });

  it("valida los tramos con las mismas reglas que delivery_fee_tiers_error", () => {
    expect(tiersError(OWNER)).toBeNull();
    expect(tiersError([])).toBeNull();
    expect(
      tiersError([
        { upToM: 300, fee: 1 },
        { upToM: 100, fee: 0 },
      ])
    ).toBe("order");
    expect(
      tiersError([
        { upToM: 100, fee: 1 },
        { upToM: 100, fee: 2 },
      ])
    ).toBe("order");
    expect(tiersError([{ upToM: 100.5, fee: 1 }])).toBe("meters");
    expect(tiersError([{ upToM: 0, fee: 1 }])).toBe("meters");
    expect(tiersError([{ upToM: 50_001, fee: 1 }])).toBe("meters");
    expect(tiersError([{ upToM: 100, fee: 1.555 }])).toBe("fee");
    expect(tiersError([{ upToM: 100, fee: -1 }])).toBe("fee");
    expect(tiersError([{ upToM: 100, fee: Number.NaN }])).toBe("fee");
    expect(
      tiersError(Array.from({ length: 21 }, (_, i) => ({ upToM: i + 1, fee: 0 })))
    ).toBe("too_many");
  });

  it("lee y escribe los tramos de app_settings sin inventar valores", () => {
    const stored = [
      { up_to_m: 100, fee: 0 },
      { up_to_m: 300, fee: 1 },
    ];
    expect(tiersFromSetting(stored)).toEqual(OWNER.slice(0, 2));
    expect(tiersToSetting(tiersFromSetting(stored))).toEqual(stored);
    expect(tiersFromSetting(null)).toEqual([]);
    expect(tiersFromSetting([{ up_to_m: "x" }])).toEqual([]);
    expect(beyondFromSetting("reject")).toBe("reject");
    expect(beyondFromSetting(null)).toBe("whatsapp");
  });

  it("entiende la respuesta de delivery_zone_for", () => {
    expect(quoteFromZone({ fee_status: "quoted", fee: 1, distance_km: 0.25 })).toEqual({
      status: "quoted",
      fee: 1,
      distanceM: 250,
    });
    expect(
      quoteFromZone({ fee_status: "beyond", fee_mode: "reject", distance_km: 0.6 })
    ).toEqual({ status: "beyond", mode: "reject", distanceM: 600 });
    expect(quoteFromZone({ fee_status: "no_distance" })).toEqual({ status: "off" });
    expect(quoteFromZone({})).toBeNull();
    expect(quoteFromZone({ fee_status: "quoted", fee: -3 })).toBeNull();
  });

  it("el total suma el envío solo a domicilio, con pin y tarifa", () => {
    const quote = { status: "quoted" as const, fee: 1, distanceM: 250 };
    const d = { ...initialDetails("domicilio", ""), location: PIN, deliveryQuote: quote };
    expect(deliveryFeeFor(d)).toBe(1);
    expect(orderTotal(12.5, deliveryFeeFor(d))).toBe(13.5);
    expect(deliveryFeeFor({ ...d, location: null })).toBeNull();
    expect(deliveryFeeFor({ ...d, orderType: "para_llevar" })).toBeNull();
    expect(orderTotal(12.5, null)).toBe(12.5);
  });

  it("fuera de zona con «no se entrega» la web no deja continuar", () => {
    const d = {
      ...initialDetails("domicilio", ""),
      address: "Av. 1",
      location: PIN,
      deliveryQuote: {
        status: "beyond" as const,
        mode: "reject" as const,
        distanceM: 600,
      },
    };
    expect(deliveryRejected(d)).toBe(true);
  });

  it("el paso «Dirección» dice lo que va a pasar con el envío (F-337)", () => {
    const quoted = { status: "quoted" as const, fee: 1, distanceM: 250 };
    const beyond = (mode: "whatsapp" | "reject") => ({
      status: "beyond" as const,
      mode,
      distanceM: 600,
    });
    // Con el mapa apagado create_order no cobra envío: se acuerda por WhatsApp,
    // aunque quedara una cotización de antes.
    expect(deliveryFeeNote(false, null)).toBe("whatsapp");
    expect(deliveryFeeNote(false, quoted)).toBe("whatsapp");
    // Con el mapa, la tarifa cuando llega; antes, que se calcula y se suma.
    expect(deliveryFeeNote(true, null)).toBe("pending");
    expect(deliveryFeeNote(true, quoted)).toBe("quoted");
    // Sin tramos o más allá del último en modo WhatsApp, tampoco se cobra.
    expect(deliveryFeeNote(true, { status: "off" })).toBe("whatsapp");
    expect(deliveryFeeNote(true, beyond("whatsapp"))).toBe("whatsapp");
    // «No se entrega»: lo dice el mapa y el paso no deja seguir.
    expect(deliveryFeeNote(true, beyond("reject"))).toBeNull();
  });

  it("el admin puede escribir la tarifa a mano, validada", () => {
    expect(parseManualFee("")).toBeNull();
    expect(parseManualFee("2,50")).toBe(2.5);
    expect(parseManualFee("150")).toBe("invalid");
    expect(parseManualFee("1.234")).toBe("invalid");
    expect(parseManualFee("abc")).toBe("invalid");
    const d = {
      ...initialDetails("domicilio", ""),
      address: "Av. 1",
      manualDeliveryFee: "3",
    };
    expect(adminDeliveryFee(d)).toBe(3);
  });
});
