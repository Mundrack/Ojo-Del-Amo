import { readFileSync } from "node:fs";
import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  allowedPayments,
  clampPeople,
  MAX_PEOPLE,
  MIN_PEOPLE,
  paymentFor,
  type FlowPayment,
} from "@/lib/order-flow-pure";
import { paymentUnavailable } from "@/lib/guided-order-pure";
import {
  DEFAULT_PAYMENT_OPTIONS,
  onSiteNoteKey,
  parsePaymentOptions,
  PAYMENT_OPTION_KEYS,
} from "@/lib/payment-options-pure";
import type { OrderType, PaymentOptions } from "@/lib/types";

/**
 * Formas de pago por tipo de pedido (1.7): la web ofrece solo lo que
 * `create_order` acepta del público. La regla de verdad vive en la base
 * (migración 20261015050000, sección 1b-quater); aquí se prueba el espejo,
 * el tope de personas y los servicios que leen y guardan las opciones.
 */
const rpc = vi.hoisted(() => vi.fn());
vi.mock("@/lib/supabase/client", () => ({ createClient: () => ({ rpc }) }));
const { fetchPaymentOptions } = await import("@/lib/services/orders");
const { updatePaymentOptions } = await import("@/lib/services/settings");

beforeEach(() => rpc.mockReset());

const TYPES: OrderType[] = ["restaurante", "para_llevar", "domicilio", "reserva"];
/** Las 8 combinaciones de los tres interruptores. */
const ALL_OPTIONS: PaymentOptions[] = [false, true].flatMap((card_on_site) =>
  [false, true].flatMap((cash_on_pickup) =>
    [false, true].map((cash_on_delivery) => ({
      card_on_site,
      cash_on_pickup,
      cash_on_delivery,
    }))
  )
);
const ORDER: FlowPayment[] = ["efectivo", "transferencia", "tarjeta"];

describe("allowedPayments: tipo × opciones", () => {
  it("con las opciones de fábrica: mesa con las tres, para llevar sin efectivo, domicilio y reserva solo transferencia", () => {
    const d = DEFAULT_PAYMENT_OPTIONS;
    expect(allowedPayments("restaurante", d)).toEqual([
      "efectivo",
      "transferencia",
      "tarjeta",
    ]);
    expect(allowedPayments("para_llevar", d)).toEqual(["transferencia", "tarjeta"]);
    expect(allowedPayments("domicilio", d)).toEqual(["transferencia"]);
    expect(allowedPayments("reserva", d)).toEqual(["transferencia"]);
  });

  it("todo apagado y todo encendido", () => {
    const off = { card_on_site: false, cash_on_pickup: false, cash_on_delivery: false };
    const on = { card_on_site: true, cash_on_pickup: true, cash_on_delivery: true };
    expect(allowedPayments("restaurante", off)).toEqual(["efectivo", "transferencia"]);
    expect(allowedPayments("para_llevar", off)).toEqual(["transferencia"]);
    expect(allowedPayments("domicilio", off)).toEqual(["transferencia"]);
    expect(allowedPayments("reserva", off)).toEqual(["transferencia"]);
    expect(allowedPayments("restaurante", on)).toEqual(ORDER);
    expect(allowedPayments("para_llevar", on)).toEqual(ORDER);
    expect(allowedPayments("domicilio", on)).toEqual(["efectivo", "transferencia"]);
    expect(allowedPayments("reserva", on)).toEqual(["transferencia"]);
  });

  it("en las 32 combinaciones cada interruptor abre solo lo suyo", () => {
    for (const options of ALL_OPTIONS) {
      for (const type of TYPES) {
        const offered = allowedPayments(type, options);
        const label = `${type} ${JSON.stringify(options)}`;
        // La transferencia vale siempre; el orden es siempre el mismo.
        expect(offered, label).toContain("transferencia");
        expect(offered, label).toEqual(ORDER.filter((p) => offered.includes(p)));
        // La tarjeta: solo en el local (mesa o para llevar) y con su interruptor.
        expect(offered.includes("tarjeta"), label).toBe(
          (type === "restaurante" || type === "para_llevar") && options.card_on_site
        );
        // El efectivo: siempre en la mesa; al retirar y contra entrega, con el suyo.
        const cash =
          type === "restaurante" ||
          (type === "para_llevar" && options.cash_on_pickup) ||
          (type === "domicilio" && options.cash_on_delivery);
        expect(offered.includes("efectivo"), label).toBe(cash);
        if (type === "reserva") expect(offered, label).toEqual(["transferencia"]);
      }
    }
  });
});

describe("paymentFor", () => {
  it("conserva lo elegido si se ofrece; si no, transferencia", () => {
    const off = { card_on_site: false, cash_on_pickup: false, cash_on_delivery: false };
    expect(paymentFor("restaurante", "tarjeta", off)).toBe("transferencia");
    expect(paymentFor("restaurante", "efectivo", off)).toBe("efectivo");
    expect(paymentFor("domicilio", "efectivo", { ...off, cash_on_delivery: true })).toBe(
      "efectivo"
    );
    expect(paymentFor("para_llevar", "efectivo", off)).toBe("transferencia");
  });

  it("nunca devuelve una forma que la web no ofrece, en ninguna combinación", () => {
    for (const options of ALL_OPTIONS)
      for (const type of TYPES)
        for (const payment of ORDER)
          expect(allowedPayments(type, options)).toContain(
            paymentFor(type, payment, options)
          );
  });
});

describe("D82 (F-349): sin cuenta guardada no hay transferencia", () => {
  const noAccount = { ...DEFAULT_PAYMENT_OPTIONS, transfer: false };

  it("la transferencia se ofrece solo con la cuenta; sin la clave (una base anterior), vale", () => {
    expect(DEFAULT_PAYMENT_OPTIONS.transfer).toBe(true);
    expect(allowedPayments("restaurante", noAccount)).toEqual(["efectivo", "tarjeta"]);
    expect(allowedPayments("para_llevar", noAccount)).toEqual(["tarjeta"]);
    expect(allowedPayments("domicilio", noAccount)).toEqual([]);
    expect(allowedPayments("reserva", noAccount)).toEqual([]);
    expect(
      allowedPayments("domicilio", { ...noAccount, cash_on_delivery: true })
    ).toEqual(["efectivo"]);
    expect(allowedPayments("domicilio", { ...noAccount, card_online: true })).toEqual([
      "tarjeta_en_linea",
    ]);
    for (const type of TYPES)
      expect(allowedPayments(type, { ...noAccount, transfer: true })).toEqual(
        allowedPayments(type, DEFAULT_PAYMENT_OPTIONS)
      );
  });

  it("paymentUnavailable: solo cuando no se ofrece ninguna forma", () => {
    expect(paymentUnavailable("domicilio", noAccount)).toBe(true);
    expect(paymentUnavailable("reserva", noAccount)).toBe(true);
    expect(paymentUnavailable("restaurante", noAccount)).toBe(false);
    expect(paymentUnavailable("para_llevar", noAccount)).toBe(false);
    expect(paymentUnavailable("para_llevar", { ...noAccount, card_on_site: false })).toBe(
      true
    );
    for (const type of TYPES)
      expect(paymentUnavailable(type, DEFAULT_PAYMENT_OPTIONS), type).toBe(false);
  });

  it("paymentFor cae a la primera ofrecida; sin ninguna, transferencia (el paso no deja seguir)", () => {
    expect(paymentFor("restaurante", "transferencia", noAccount)).toBe("efectivo");
    expect(paymentFor("para_llevar", "transferencia", noAccount)).toBe("tarjeta");
    expect(
      paymentFor("domicilio", "transferencia", { ...noAccount, cash_on_delivery: true })
    ).toBe("efectivo");
    expect(paymentFor("domicilio", "transferencia", noAccount)).toBe("transferencia");
    // Con algo ofrecido, nunca devuelve lo que no se ofrece, en ninguna combinación.
    for (const options of ALL_OPTIONS.map((o) => ({ ...o, transfer: false })))
      for (const type of TYPES)
        for (const payment of ORDER) {
          const offered = allowedPayments(type, options);
          if (offered.length > 0)
            expect(offered).toContain(paymentFor(type, payment, options));
        }
  });

  it("parsePaymentOptions lee transfer solo si llega como booleano", () => {
    const base = { card_on_site: true, cash_on_pickup: false, cash_on_delivery: false };
    expect(parsePaymentOptions({ ...base, transfer: false })?.transfer).toBe(false);
    expect(parsePaymentOptions({ ...base, transfer: true })?.transfer).toBe(true);
    const old = parsePaymentOptions(base);
    expect(old && "transfer" in old).toBe(false);
    expect(allowedPayments("domicilio", old!)).toEqual(["transferencia"]);
    expect(parsePaymentOptions({ ...base, transfer: "no" })?.transfer).toBeUndefined();
  });
});

describe("aviso de cómo se paga en el local", () => {
  it("efectivo y tarjeta dicen cuándo (en la mesa, al retirar o al recibir); la transferencia no", () => {
    expect(onSiteNoteKey("restaurante", "efectivo")).toBe("cash_note");
    expect(onSiteNoteKey("para_llevar", "efectivo")).toBe("cash_note_pickup");
    expect(onSiteNoteKey("domicilio", "efectivo")).toBe("cash_note_delivery");
    expect(onSiteNoteKey("restaurante", "tarjeta")).toBe("card_note_table");
    expect(onSiteNoteKey("para_llevar", "tarjeta")).toBe("card_note_pickup");
    for (const type of TYPES) expect(onSiteNoteKey(type, "transferencia")).toBeNull();
  });
});

describe("parsePaymentOptions", () => {
  it("acepta las tres claves booleanas (también con el ok de update_payment_options)", () => {
    // Una base anterior a 3b no manda card_online: queda apagada.
    expect(
      parsePaymentOptions({
        card_on_site: false,
        cash_on_pickup: true,
        cash_on_delivery: false,
      })
    ).toEqual({
      card_on_site: false,
      cash_on_pickup: true,
      cash_on_delivery: false,
      card_online: false,
    });
    expect(
      parsePaymentOptions({
        ok: true,
        card_on_site: true,
        cash_on_pickup: false,
        cash_on_delivery: true,
        card_online: true,
      })
    ).toEqual({
      card_on_site: true,
      cash_on_pickup: false,
      cash_on_delivery: true,
      card_online: true,
    });
  });

  it("rechaza lo que no tiene la forma esperada", () => {
    expect(parsePaymentOptions(null)).toBeNull();
    expect(parsePaymentOptions("true")).toBeNull();
    expect(parsePaymentOptions([true, false, true])).toBeNull();
    expect(parsePaymentOptions({ card_on_site: true, cash_on_pickup: false })).toBeNull();
    expect(
      parsePaymentOptions({
        card_on_site: "true",
        cash_on_pickup: false,
        cash_on_delivery: false,
      })
    ).toBeNull();
    expect(PAYMENT_OPTION_KEYS).toEqual([
      "card_on_site",
      "cash_on_pickup",
      "cash_on_delivery",
      "card_online",
    ]);
  });
});

describe("tope de personas de la reserva", () => {
  it("el + y el − no salen de 1 a MAX_PEOPLE", () => {
    expect(clampPeople(MIN_PEOPLE - 1)).toBe(MIN_PEOPLE);
    expect(clampPeople(MIN_PEOPLE)).toBe(MIN_PEOPLE);
    expect(clampPeople(MAX_PEOPLE)).toBe(MAX_PEOPLE);
    expect(clampPeople(MAX_PEOPLE + 1)).toBe(MAX_PEOPLE);
  });
});

describe("la pantalla y la base dicen lo mismo", () => {
  const migration = readFileSync(
    "supabase/migrations/20261015050000_pagos_por_tipo_y_reservas.sql",
    "utf8"
  );
  /** 3b: la tarjeta en línea y la versión vigente de la bitácora y del guardado. */
  const online = readFileSync(
    "supabase/migrations/20261016160000_tarjeta_en_linea.sql",
    "utf8"
  );
  const migrationOf = (key: (typeof PAYMENT_OPTION_KEYS)[number]) =>
    key === "card_online" ? online : migration;
  it("MAX_PEOPLE es el tope de create_order y del constraint orders_people_range", () => {
    const tables = readFileSync("supabase/migrations/20261007100100_tablas.sql", "utf8");
    expect(tables).toMatch(
      new RegExp(`people_count between ${MIN_PEOPLE} and ${MAX_PEOPLE}\\)`)
    );
    expect(migration).toContain(
      `try_int(p_order->>'people_count') not between ${MIN_PEOPLE} and ${MAX_PEOPLE}`
    );
  });
  it("la bitácora es por fila y nombra la forma de pago (revisión aud-1)", () => {
    expect(migration).toContain(
      "for each row execute function public.audit_payment_settings()"
    );
    expect(migration).toContain(
      "'config.payment_option_switched', 'payment_option', v_key"
    );
    expect(migration).toContain(
      "revoke all on function public.audit_payment_settings() from public, anon, authenticated"
    );
    // La bitácora y el guardado vigentes (3b) recorren las mismas claves, en el mismo orden.
    const keys = `array[${PAYMENT_OPTION_KEYS.map((k) => `'${k}'`).join(", ")}]`;
    expect(online).toContain(`c_switches constant text[] := ${keys};`);
    expect(online).toContain(`v_keys constant text[] := ${keys};`);
    expect(online).toContain(
      "revoke all on function public.audit_payment_settings() from public, anon, authenticated"
    );
  });
  it("DEFAULT_PAYMENT_OPTIONS son los valores por defecto de las columnas", () => {
    for (const key of PAYMENT_OPTION_KEYS) {
      expect(migrationOf(key)).toContain(
        `add column if not exists ${key} boolean not null default ${DEFAULT_PAYMENT_OPTIONS[key]}`
      );
    }
  });
});

describe("servicios de las formas de pago", () => {
  it("fetchPaymentOptions lee get_payment_options y descarta lo que no tiene forma", async () => {
    rpc.mockResolvedValueOnce({
      data: { card_on_site: true, cash_on_pickup: false, cash_on_delivery: true },
      error: null,
    });
    expect(await fetchPaymentOptions()).toEqual({
      card_on_site: true,
      cash_on_pickup: false,
      cash_on_delivery: true,
      card_online: false,
    });
    expect(rpc).toHaveBeenCalledWith("get_payment_options");
    rpc.mockResolvedValueOnce({ data: null, error: { message: "sin red" } });
    expect(await fetchPaymentOptions()).toBeNull();
    rpc.mockResolvedValueOnce({ data: { card_on_site: "sí" }, error: null });
    expect(await fetchPaymentOptions()).toBeNull();
  });

  it("updatePaymentOptions manda solo la clave que cambia y devuelve el rechazo tal cual", async () => {
    rpc.mockResolvedValueOnce({
      data: { ok: false, error: "not_configured", message: "Primero guarda la cuenta." },
      error: null,
    });
    const res = await updatePaymentOptions({ cash_on_pickup: true });
    expect(rpc).toHaveBeenCalledWith("update_payment_options", {
      p: { cash_on_pickup: true },
    });
    expect(res.result).toEqual({
      ok: false,
      error: "not_configured",
      message: "Primero guarda la cuenta.",
    });
  });
});
