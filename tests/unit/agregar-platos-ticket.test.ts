import { describe, expect, it } from "vitest";
import {
  addedAfterCreation,
  appendedTotal,
  appendFailure,
} from "@/components/admin/order-card/append-items-pure";
import { friendlyError } from "@/lib/errors";
import type { OrderItem } from "@/lib/types";

/**
 * «Agregar platos» a un ticket sin cobrar (F-247, 28-oct): la marca
 * «Agregado» de la tarjeta para la cocina, cómo se avisa un rechazo de la
 * base y el total nuevo del aviso. Si la orden admite platos lo decide la
 * base (`order_accepts_items`); eso lo prueba la suite de SQL.
 */
const CREATED = "2026-10-28T19:00:00.000Z";
const TEXTS = {
  failed: "No se pudieron agregar los platos. Intenta de nuevo.",
  unknown:
    "No sabemos si se agregaron los platos: revisa la orden antes de volver a intentarlo.",
};
const GENERIC = TEXTS.failed;

function line(partial: Partial<OrderItem> & { created_at?: string | null } = {}) {
  return {
    id: "l1",
    menu_item_id: "m1",
    name: "Plato de prueba",
    variant_label: null,
    quantity: 1,
    unit_price: 10,
    subtotal: 10,
    combo: false,
    notes: null,
    line_kind: "normal" as const,
    ...partial,
  };
}

describe("la marca «Agregado» de la tarjeta (F-247)", () => {
  const ticket = {
    created_at: CREATED,
    order_type: "restaurante" as const,
    status: "preparando" as const,
  };

  it("marca un plato que llegó pasado un minuto de crear la orden", () => {
    expect(addedAfterCreation(ticket, line({ created_at: "2026-10-28T19:05:00Z" }))).toBe(
      true
    );
    expect(
      addedAfterCreation(
        { created_at: CREATED, order_type: "para_llevar", status: "nueva" },
        line({ created_at: "2026-10-28T19:01:01Z" })
      )
    ).toBe(true);
  });

  it("solo mientras la cocina la prepara: servida o cerrada, ya no", () => {
    const late = line({ created_at: "2026-10-28T19:05:00Z" });
    for (const status of ["entregado", "retirada", "cancelada"] as const) {
      expect(addedAfterCreation({ ...ticket, status }, late), status).toBe(false);
    }
  });

  it("no marca lo que se pidió al crearla ni lo de su primer minuto", () => {
    expect(addedAfterCreation(ticket, line({ created_at: CREATED }))).toBe(false);
    expect(addedAfterCreation(ticket, line({ created_at: "2026-10-28T19:01:00Z" }))).toBe(
      false
    );
  });

  it("sin una hora válida, en una cortesía o en una reserva, no marca", () => {
    const later = "2026-10-28T19:30:00Z";
    expect(addedAfterCreation(ticket, line())).toBe(false);
    expect(addedAfterCreation(ticket, line({ created_at: null }))).toBe(false);
    expect(addedAfterCreation(ticket, line({ created_at: "ayer" }))).toBe(false);
    expect(
      addedAfterCreation(ticket, line({ created_at: later, line_kind: "cortesia" }))
    ).toBe(false);
    // En una reserva, pasar porciones a otra cuenta también crea una línea.
    expect(
      addedAfterCreation(
        { ...ticket, order_type: "reserva" },
        line({ created_at: later })
      )
    ).toBe(false);
  });
});

describe("el aviso de «Agregar a la orden» (F-247)", () => {
  it("sin problema, null; el rechazo de la base va con su message tal cual", () => {
    expect(appendFailure({ result: { ok: true }, error: null }, TEXTS)).toBeNull();
    const message = "Esta orden ya está cobrada: lo nuevo va en otra orden.";
    expect(
      appendFailure(
        { result: { ok: false, error: "invalid_state", message }, error: null },
        TEXTS
      )
    ).toEqual({ message, outOfStock: false, stale: true });
    expect(
      appendFailure(
        {
          result: { ok: false, error: "not_found", message: "Esa orden no existe." },
          error: null,
        },
        TEXTS
      )?.stale
    ).toBe(true);
  });

  it("lo agotado dura más y no recarga la lista", () => {
    const message = "Se nos acabó Limonada.";
    expect(
      appendFailure(
        { result: { ok: false, error: "out_of_stock", message }, error: null },
        TEXTS
      )
    ).toEqual({ message, outOfStock: true, stale: false });
  });

  // Revisión de F-247 (28-oct): agregar no tiene clave de idempotencia. Si la
  // respuesta se pierde, los platos pudieron entrar: el aviso ya no invita a
  // reintentar a ciegas (antes decía «Intenta de nuevo» y no recargaba).
  it("si no se sabe si se agregaron, pide revisar la orden y recarga la lista", () => {
    const unknown = { message: TEXTS.unknown, outOfStock: false, stale: true };
    const raw = { code: "PGRST202", message: "Could not find the function" };
    expect(appendFailure({ result: null, error: raw }, TEXTS)).toEqual(unknown);
    const offline = new TypeError("Failed to fetch");
    expect(appendFailure({ result: null, error: offline }, TEXTS)).toEqual(unknown);
    expect(appendFailure({ result: null, error: null }, TEXTS)).toEqual(unknown);
  });

  it("un error técnico que no agregó nada nunca muestra el texto del servidor", () => {
    const expired = { code: "PGRST301", message: "JWT expired" };
    expect(appendFailure({ result: null, error: expired }, TEXTS)).toEqual({
      message: friendlyError(expired, GENERIC),
      outOfStock: false,
      stale: false,
    });
    expect(appendFailure({ result: null, error: expired }, TEXTS)?.message).not.toContain(
      "JWT"
    );
    // Un rechazo sin texto (no debería pasar) cae en el genérico.
    expect(
      appendFailure(
        { result: { ok: false, error: "invalid_input", message: "" }, error: null },
        TEXTS
      )?.message
    ).toBe(GENERIC);
  });

  it("el total nuevo sale de la respuesta de la base; si no vino, null", () => {
    expect(appendedTotal({ ok: true, order_id: "o1", total: 42.5, added: 12 })).toBe(
      42.5
    );
    expect(appendedTotal({ ok: true, total: "42.5" })).toBeNull();
    expect(appendedTotal({ ok: true, total: Number.NaN })).toBeNull();
    expect(appendedTotal({ ok: false, error: "forbidden", message: "No." })).toBeNull();
    expect(appendedTotal(null)).toBeNull();
  });
});
