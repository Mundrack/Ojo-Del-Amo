import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  FINAL_PUSH_EVENTS,
  PUSH_EVENTS,
  pushEventFor,
  pushPayload,
} from "@/supabase/functions/_shared/push-events";
import { b64url } from "@/supabase/functions/_shared/webpush";
import { SOUND_EVENTS, soundEventFor } from "@/lib/order-sounds-pure";
import { kitchenStatusKey } from "@/lib/order-tracking";
import {
  base64UrlToBytes,
  parsePushStatus,
  pushSupport,
  pushTexts,
  subscriptionFields,
} from "@/lib/push-pure";
import es from "@/messages/es.json";
import en from "@/messages/en.json";
import fr from "@/messages/fr.json";
import it_ from "@/messages/it.json";
import de from "@/messages/de.json";
import pt from "@/messages/pt.json";
import zh from "@/messages/zh.json";

/**
 * 6.9: los avisos con el teléfono bloqueado. Lo de la base lo prueba
 * scripts/sql/verificar-avisos-push.sql y el cifrado, webpush.test.ts; aquí,
 * que el servidor avise lo mismo que suena el seguimiento, que los textos
 * quepan en lo que acepta la base y lo que decide la web.
 */
const MIGRATION = readFileSync(
  "supabase/migrations/20261016200000_avisos_push.sql",
  "utf8"
);
const STATUSES = [
  "nueva",
  "pendiente",
  "preparando",
  "motorizado",
  "retirada",
  "entregado",
  "pagada",
  "cancelada",
];
const TYPES = ["restaurante", "para_llevar", "domicilio", "reserva"];
const ORDER = "6f8d2a10-0000-4000-8000-000000000001";
const change = (
  status: string,
  payment = "pendiente",
  previousPayment = "pendiente"
) => ({
  order_id: ORDER,
  status,
  previous_status: "otro",
  payment_status: payment,
  previous_payment_status: previousPayment,
});

describe("qué cambio avisa (una sola regla con el sonido, 6.7)", () => {
  it("los eventos son los del seguimiento, en su orden", () => {
    expect([...PUSH_EVENTS]).toEqual([...SOUND_EVENTS]);
    expect([...FINAL_PUSH_EVENTS]).toEqual(["delivered", "cancelled"]);
  });

  it("cada estado, en cada tipo de pedido, avisa lo mismo que suena", () => {
    for (const status of STATUSES)
      for (const type of TYPES)
        expect(pushEventFor(change(status)), `${status} · ${type}`).toBe(
          soundEventFor(kitchenStatusKey(status, type))
        );
  });

  it("el pago confirmado avisa; sin cambio de estado ni de pago, nada", () => {
    expect(
      pushEventFor({ ...change("preparando", "pagada"), previous_status: "preparando" })
    ).toBe("paid");
    expect(
      pushEventFor({
        ...change("preparando", "pagada", "pagada"),
        previous_status: "preparando",
      })
    ).toBeNull();
    // Si cambian los dos, avisa el estado (entregar y cobrar a la vez).
    expect(pushEventFor(change("entregado", "pagada"))).toBe("delivered");
  });

  it("la base acepta los textos de esos mismos eventos", () => {
    const list = PUSH_EVENTS.map((e) => `'${e}'`).join(", ");
    expect(MIGRATION).toContain(`e.key not in (${list})`);
  });

  it("el aviso lleva el título, el texto del evento y el seguimiento del pedido", () => {
    expect(pushPayload(ORDER, "paid", "El Ojo del Amo", { paid: "Pagado" })).toEqual({
      title: "El Ojo del Amo",
      body: "Pagado",
      url: `/pedido/${ORDER}`,
      tag: `pedido-${ORDER}`,
    });
    expect(pushPayload(ORDER, "paid", "El Ojo del Amo", { preparing: "x" })).toBeNull();
    expect(pushPayload(ORDER, "paid", "El Ojo del Amo", { paid: "  " })).toBeNull();
  });
});

describe("los textos del aviso", () => {
  const MAX_TEXT = 120;
  const LANGS = { es, en, fr, it: it_, de, pt, zh };

  it("son los del aviso con la página abierta; la reserva terminada es «completada»", () => {
    const labels = {
      status: (key: string) => es.tracking.status[key as keyof typeof es.tracking.status],
      notify: (label: string) => es.tracking.notif_status.replace("{label}", label),
      paid: es.tracking.notif_payment,
    };
    const forPickup = pushTexts("para_llevar", labels);
    expect(forPickup.ready_for_pickup).toBe(
      `Tu pedido: ${es.tracking.status.ready_for_pickup}`
    );
    expect(forPickup.delivered).toBe(`Tu pedido: ${es.tracking.status.delivered}`);
    expect(forPickup.paid).toBe(es.tracking.notif_payment);
    expect(pushTexts("reserva", labels).delivered).toBe(
      `Tu pedido: ${es.tracking.status.completed}`
    );
    expect(Object.keys(forPickup).sort()).toEqual([...SOUND_EVENTS].sort());
  });

  it(`en los 7 idiomas caben en los ${MAX_TEXT} caracteres de la base`, () => {
    for (const [lang, m] of Object.entries(LANGS)) {
      for (const type of TYPES) {
        const texts = pushTexts(type, {
          status: (key) => m.tracking.status[key as keyof typeof m.tracking.status],
          notify: (label) => m.tracking.notif_status.replace("{label}", label),
          paid: m.tracking.notif_payment,
        });
        for (const [event, text] of Object.entries(texts)) {
          expect(text.trim().length, `${lang} · ${type} · ${event}`).toBeGreaterThan(0);
          expect(text.length, `${lang} · ${type} · ${event}`).toBeLessThanOrEqual(
            MAX_TEXT
          );
        }
      }
      for (const key of [
        "push_enabled",
        "push_on",
        "push_install_ios",
        "push_failed",
      ] as const)
        expect(m.tracking[key], `${lang} · ${key}`).toBeTruthy();
    }
  });
});

describe("lo que decide la web", () => {
  const env = {
    serviceWorker: true,
    pushManager: true,
    notification: true,
    ios: false,
    standalone: false,
  };

  it("con service worker, push y notificaciones, se ofrece; en iPhone sin instalar, se explica", () => {
    expect(pushSupport(env)).toBe("supported");
    const iphone = { ...env, pushManager: false, notification: false, ios: true };
    expect(pushSupport(iphone)).toBe("ios_install");
    // Instalada y aun así sin push (iOS viejo): no se ofrece.
    expect(pushSupport({ ...iphone, standalone: true })).toBe("unsupported");
    expect(pushSupport({ ...env, pushManager: false })).toBe("unsupported");
  });

  it("la suscripción del navegador, completa o nada", () => {
    expect(
      subscriptionFields({ endpoint: "https://x", keys: { p256dh: "B1", auth: "a1" } })
    ).toEqual({ endpoint: "https://x", p256dh: "B1", auth: "a1" });
    expect(
      subscriptionFields({ endpoint: "https://x", keys: { p256dh: "B1" } })
    ).toBeNull();
    expect(subscriptionFields({})).toBeNull();
  });

  it("la clave pública en bytes, como la pide pushManager.subscribe", () => {
    const key =
      "BP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A8";
    const bytes = base64UrlToBytes(key);
    expect(bytes).toHaveLength(65);
    expect(b64url.encode(bytes)).toBe(key);
  });

  it("el estado del panel, o null si la base no lo dio", () => {
    expect(
      parsePushStatus({ ok: true, keys: true, contact: false, switched: false, live: 2 })
    ).toEqual({ keys: true, contact: false, switched: false, live: 2 });
    expect(parsePushStatus({ ok: false, error: "forbidden" })).toBeNull();
    expect(parsePushStatus(null)).toBeNull();
  });
});
