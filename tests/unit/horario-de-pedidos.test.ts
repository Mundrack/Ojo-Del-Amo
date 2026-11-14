import { describe, expect, it } from "vitest";
import type { CartLine } from "@/lib/cart-store";
import { stepError, type StepContext } from "@/lib/guided-order-pure";
import {
  blocksWebOrder,
  isClosed,
  MAX_REFRESH_MS,
  msUntilChange,
  openingDay,
  parseOrderHours,
  reservationNote,
  type OrderHours,
} from "@/lib/order-hours-pure";
import { initialDetails } from "@/lib/order-flow-pure";
import { EMPTY_CHECKOUT_FORM } from "@/lib/order-payload-pure";

/**
 * D123 (docs/09): la parte pura del horario de pedidos de la web. Lee lo que
 * da `order_hours_status` (regla S11), decide si la web deja seguir al pago y
 * arma los avisos. La regla vive en la base (`create_order` y
 * `create_reservation`, suite `verificar-horario-de-pedidos.sql`); esto es la
 * ayuda de la pantalla.
 */
const HOUR_MS = 3_600_000;
/** El respiro después del cambio con que se vuelve a leer (order-hours-pure). */
const AFTER_CHANGE_MS = 1000;
/** «Ahora»: miércoles 4-nov-2026 a las 22:10 de Quito (03:10 del jueves en UTC). */
const NOW = new Date("2026-11-04T22:10:00-05:00");
const RESERVATION = "2026-11-06T19:00";

function hours(partial: Partial<OrderHours> = {}): OrderHours {
  return {
    state: "closed",
    reason: "hours",
    closesAt: null,
    nextOpenAt: "2026-11-05T12:00:00-05:00",
    day: { opens: "12:00", closes: "22:00", closed: false, holiday: false },
    ...partial,
  };
}

describe("lo que da order_hours_status, leído con cuidado", () => {
  it("abierto: cuándo cierra y el horario del día", () => {
    const h = parseOrderHours({
      ok: true,
      state: "open",
      closes_at: "2026-11-04T22:00:00-05:00",
      day: { opens: "12:00", closes: "22:00", closed: false, holiday: false },
    });
    expect(h).toEqual({
      state: "open",
      reason: null,
      closesAt: "2026-11-04T22:00:00-05:00",
      nextOpenAt: null,
      day: { opens: "12:00", closes: "22:00", closed: false, holiday: false },
    });
  });

  it("cerrado por un feriado, con cuándo abre", () => {
    const h = parseOrderHours({
      ok: true,
      state: "closed",
      reason: "holiday",
      next_open_at: "2026-11-05T12:00:00-05:00",
      day: { opens: "12:00", closes: "22:00", closed: false, holiday: true },
    });
    expect(h?.reason).toBe("holiday");
    expect(h?.nextOpenAt).toBe("2026-11-05T12:00:00-05:00");
    expect(h?.day?.holiday).toBe(true);
  });

  it("sin horario cargado: no_hours, sin día", () => {
    expect(parseOrderHours({ ok: true, state: "no_hours" })).toEqual({
      state: "no_hours",
      reason: null,
      closesAt: null,
      nextOpenAt: null,
      day: null,
    });
  });

  it("lo que no se entiende es null (la web no avisa y la base decide)", () => {
    expect(parseOrderHours(null)).toBeNull();
    expect(parseOrderHours("closed")).toBeNull();
    expect(parseOrderHours({ ok: false, error: "invalid_input" })).toBeNull();
    expect(parseOrderHours({ ok: true, state: "abierto" })).toBeNull();
    expect(parseOrderHours({ state: "closed" })).toBeNull();
  });

  it("una fecha o una hora mal escrita se descarta, no se inventa", () => {
    const h = parseOrderHours({
      ok: true,
      state: "closed",
      reason: "otra",
      next_open_at: "mañana",
      day: { opens: "25:00", closes: "22:00", closed: "no", holiday: 1 },
    });
    expect(h?.reason).toBeNull();
    expect(h?.nextOpenAt).toBeNull();
    expect(h?.day).toEqual({
      opens: null,
      closes: "22:00",
      closed: false,
      holiday: false,
    });
  });
});

describe("cuándo la web no deja seguir al pago", () => {
  it("cerrado ahora frena un pedido para ahora, de cualquier tipo menos la reserva", () => {
    for (const type of ["restaurante", "para_llevar", "domicilio"] as const) {
      expect(blocksWebOrder(hours(), type)).toBe(true);
    }
    expect(blocksWebOrder(hours(), "reserva")).toBe(false);
  });

  it("abierto, sin horario o sin dato, no frena", () => {
    expect(blocksWebOrder(hours({ state: "open" }), "restaurante")).toBe(false);
    expect(blocksWebOrder(hours({ state: "no_hours" }), "restaurante")).toBe(false);
    expect(blocksWebOrder(null, "restaurante")).toBe(false);
    expect(isClosed(null)).toBe(false);
  });
});

describe("cuándo se vuelve a leer el horario", () => {
  it("abierto: al cerrar, con un respiro", () => {
    const open = hours({
      state: "open",
      closesAt: new Date(NOW.getTime() + 2 * HOUR_MS).toISOString(),
    });
    expect(msUntilChange(open, NOW)).toBe(2 * HOUR_MS + AFTER_CHANGE_MS);
  });

  it("cerrado: al abrir, con tope de seis horas", () => {
    const soon = hours({ nextOpenAt: new Date(NOW.getTime() + HOUR_MS).toISOString() });
    expect(msUntilChange(soon, NOW)).toBe(HOUR_MS + AFTER_CHANGE_MS);
    expect(msUntilChange(hours(), NOW)).toBe(MAX_REFRESH_MS);
    expect(msUntilChange(hours({ nextOpenAt: null }), NOW)).toBe(MAX_REFRESH_MS);
  });

  it("un cambio que ya pasó se vuelve a leer enseguida; sin horario, nunca", () => {
    const past = hours({ nextOpenAt: new Date(NOW.getTime() - HOUR_MS).toISOString() });
    expect(msUntilChange(past, NOW)).toBe(AFTER_CHANGE_MS);
    expect(msUntilChange(hours({ state: "no_hours" }), NOW)).toBeNull();
    expect(msUntilChange(null, NOW)).toBeNull();
  });
});

describe("«abrimos hoy, mañana o el día», en hora de Ecuador", () => {
  it("las 22:10 del miércoles: el jueves a las 12:00 es mañana", () => {
    expect(openingDay("2026-11-05T12:00:00-05:00", NOW)).toBe("tomorrow");
    expect(openingDay("2026-11-04T23:00:00-05:00", NOW)).toBe("today");
    expect(openingDay("2026-11-07T12:00:00-05:00", NOW)).toBe("date");
  });

  it("cuenta el día de Quito, no el de UTC", () => {
    // 18:00 de Quito son las 23:00 UTC; las 20:00 ya son el día siguiente en UTC.
    const evening = new Date("2026-11-04T18:00:00-05:00");
    expect(openingDay("2026-11-04T20:00:00-05:00", evening)).toBe("today");
  });
});

describe("el aviso bajo la hora de una reserva", () => {
  it("fuera de la hora de ese día: el horario del día", () => {
    expect(reservationNote(hours())).toEqual({
      key: "reservation_closed",
      opens: "12:00",
      closes: "22:00",
    });
  });

  it("un día cerrado o sin horario de ese día, y un feriado", () => {
    const closedDay = { opens: null, closes: null, closed: true, holiday: false };
    expect(reservationNote(hours({ day: closedDay }))).toEqual({
      key: "reservation_day_closed",
    });
    expect(reservationNote(hours({ day: null }))).toEqual({
      key: "reservation_day_closed",
    });
    const holiday = { opens: "12:00", closes: "22:00", closed: false, holiday: true };
    expect(reservationNote(hours({ reason: "holiday", day: holiday }))).toEqual({
      key: "reservation_holiday",
    });
  });

  it("si atiende, no hay horario o no hay dato, no hay aviso", () => {
    expect(reservationNote(hours({ state: "open" }))).toBeNull();
    expect(reservationNote(hours({ state: "no_hours" }))).toBeNull();
    expect(reservationNote(null)).toBeNull();
  });
});

describe("el pedido guiado fuera del horario (stepError)", () => {
  const line: CartLine = {
    id: "l1",
    menu_item_id: "11111111-1111-4111-8111-111111111111",
    name: "Oveja Negra",
    variant_label: "Normal",
    unit_price: 5.5,
    combo_extra_price: 2,
    quantity: 1,
    combo: false,
    notes: null,
    modifiers: [],
    addons: [],
    allergens: [],
  };
  const ctx = (partial: Partial<StepContext> = {}): StepContext => ({
    orderType: "restaurante",
    details: { ...initialDetails("restaurante", RESERVATION), tableNumber: 4 },
    form: {
      ...EMPTY_CHECKOUT_FORM,
      name: "Ana",
      phone: "0991234567",
      consentChecked: true,
    },
    cart: [line],
    degraded: false,
    overCap: false,
    needsConsent: false,
    now: NOW,
    ...partial,
  });

  it("cerrado ahora: se arma el pedido, pero no se sigue al pago ni se confirma", () => {
    expect(stepError("carta", ctx({ closedNow: true }))).toBeNull();
    expect(stepError("pedido", ctx({ closedNow: true }))).toBe("closed_now");
    expect(stepError("confirmar", ctx({ closedNow: true }))).toBe("closed_now");
    expect(stepError("pedido", ctx())).toBeNull();
    expect(stepError("confirmar", ctx())).toBeNull();
  });

  it("la reserva para una hora cerrada no sigue desde su paso ni al confirmar", () => {
    const reserva = {
      orderType: "reserva" as const,
      details: initialDetails("reserva", RESERVATION),
    };
    expect(stepError("reserva", ctx({ ...reserva, reservationClosed: true }))).toBe(
      "reservation_closed"
    );
    expect(stepError("confirmar", ctx({ ...reserva, reservationClosed: true }))).toBe(
      "reservation_closed"
    );
    expect(stepError("reserva", ctx(reserva))).toBeNull();
  });
});
