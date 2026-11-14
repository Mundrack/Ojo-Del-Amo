import { describe, expect, it } from "vitest";
import {
  b64url,
  decryptPayload,
  encryptPayload,
  generateVapidKeys,
  importServerKey,
  MAX_PAYLOAD_BYTES,
  sendPush,
  vapidAuthorization,
  verifyVapid,
} from "@/supabase/functions/_shared/webpush";

/**
 * 6.9: el cifrado de los avisos (RFC 8291) y la firma del servidor (VAPID,
 * RFC 8292), sin dependencias. El ejemplo es el del RFC 8291 (sección 5 y
 * apéndice A): si el cálculo se aparta en un solo byte, esta prueba falla.
 */
const RFC = {
  plaintext: "When I grow up, I want to be a watermelon",
  serverPublic:
    "BP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A8",
  serverPrivate: "yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw",
  uaPublic:
    "BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4",
  uaPrivate: "q1dXpw3UpT5VOmu_cf_v6ih07Aems3njxI-JWgLcM94",
  salt: "DGv6ra1nlYgDCS1FRnbzlw",
  auth: "BTBZMqHH6r4Tts7J_aSIgg",
  body: "DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN",
};
const encoder = new TextEncoder();
const decoder = new TextDecoder();

/** Un «navegador» de prueba: su par ECDH y su secreto, como lo guarda una suscripción. */
async function browser() {
  const pair = await crypto.subtle.generateKey(
    { name: "ECDH", namedCurve: "P-256" },
    true,
    ["deriveBits"]
  );
  const jwk = await crypto.subtle.exportKey("jwk", pair.privateKey);
  return {
    privateKey: jwk.d as string,
    p256dh: b64url.encode(
      new Uint8Array(await crypto.subtle.exportKey("raw", pair.publicKey))
    ),
    auth: b64url.encode(crypto.getRandomValues(new Uint8Array(16))),
  };
}

describe("el cifrado del aviso (RFC 8291)", () => {
  it("da exactamente el cuerpo del ejemplo del RFC", async () => {
    const body = await encryptPayload(
      encoder.encode(RFC.plaintext),
      { p256dh: RFC.uaPublic, auth: RFC.auth },
      {
        salt: b64url.decode(RFC.salt),
        serverKey: await importServerKey(RFC.serverPrivate, RFC.serverPublic),
      }
    );
    expect(b64url.encode(body)).toBe(RFC.body);
  });

  it("el navegador del ejemplo lo descifra", async () => {
    const plain = await decryptPayload(b64url.decode(RFC.body), {
      privateKey: RFC.uaPrivate,
      p256dh: RFC.uaPublic,
      auth: RFC.auth,
    });
    expect(decoder.decode(plain)).toBe(RFC.plaintext);
  });

  it("con claves y sal nuevas cada vez, ida y vuelta", async () => {
    const ua = await browser();
    const text = JSON.stringify({
      title: "El Ojo del Amo",
      body: "Tu pedido está listo",
    });
    const first = await encryptPayload(encoder.encode(text), ua);
    const second = await encryptPayload(encoder.encode(text), ua);
    expect(b64url.encode(first)).not.toBe(b64url.encode(second));
    expect(decoder.decode(await decryptPayload(first, ua))).toBe(text);
  });

  it("rechaza un aviso demasiado largo y una suscripción sin claves válidas", async () => {
    const ua = await browser();
    await expect(
      encryptPayload(new Uint8Array(MAX_PAYLOAD_BYTES + 1), ua)
    ).rejects.toThrow(/demasiado largo/);
    await expect(
      encryptPayload(encoder.encode("hola"), { p256dh: ua.p256dh, auth: "corto" })
    ).rejects.toThrow(/claves válidas/);
  });
});

describe("la firma del servidor (VAPID, RFC 8292)", () => {
  const endpoint = "https://fcm.googleapis.com/fcm/send/abc";
  const now = 1_760_000_000;

  it("un par nuevo: la pública sin comprimir (65 bytes) y la privada de 32", async () => {
    const keys = await generateVapidKeys();
    expect(b64url.decode(keys.publicKey)).toHaveLength(65);
    expect(b64url.decode(keys.publicKey)[0]).toBe(4);
    expect(b64url.decode(keys.privateKey)).toHaveLength(32);
  });

  it("el servicio de push la verifica para su origen, vigente y con contacto", async () => {
    const keys = await generateVapidKeys();
    const header = await vapidAuthorization(
      endpoint,
      keys,
      "mailto:avisos@example.com",
      now
    );
    expect(header).toMatch(/^vapid t=[\w-]+\.[\w-]+\.[\w-]+, k=[\w-]+$/);
    expect(await verifyVapid(header, "https://fcm.googleapis.com", now)).toBe(
      keys.publicKey
    );
    // Otro origen, vencida o alterada: no.
    expect(await verifyVapid(header, "https://web.push.apple.com", now)).toBeNull();
    expect(
      await verifyVapid(header, "https://fcm.googleapis.com", now + 13 * 3600)
    ).toBeNull();
    const tampered = header.replace(
      /\.([\w-])/,
      (_, c: string) => `.${c === "A" ? "B" : "A"}`
    );
    expect(await verifyVapid(tampered, "https://fcm.googleapis.com", now)).toBeNull();
    expect(await verifyVapid("Bearer x", "https://fcm.googleapis.com", now)).toBeNull();
  });
});

describe("mandar un aviso", () => {
  it("POST cifrado y firmado, con TTL y urgencia; devuelve el estado del servicio", async () => {
    const ua = await browser();
    const keys = await generateVapidKeys();
    const endpoint = "https://updates.push.services.mozilla.com/wpush/v2/abc";
    let seen: { url: string; init: RequestInit } | null = null;
    const status = await sendPush(
      { endpoint, ...ua },
      { title: "El Ojo del Amo", body: "Tu pedido va en camino" },
      keys,
      {
        subject: "mailto:avisos@example.com",
        ttlSeconds: 3600,
        fetchImpl: async (url, init) => {
          seen = { url, init: init ?? {} };
          return new Response(null, { status: 201 });
        },
      }
    );
    expect(status).toBe(201);
    const got = seen as unknown as { url: string; init: RequestInit };
    expect(got.url).toBe(endpoint);
    const headers = got.init.headers as Record<string, string>;
    expect(headers["Content-Encoding"]).toBe("aes128gcm");
    expect(headers.TTL).toBe("3600");
    expect(headers.Urgency).toBe("high");
    expect(await verifyVapid(headers.Authorization, new URL(endpoint).origin)).toBe(
      keys.publicKey
    );
    const plain = await decryptPayload(got.init.body as Uint8Array<ArrayBuffer>, ua);
    expect(JSON.parse(decoder.decode(plain))).toEqual({
      title: "El Ojo del Amo",
      body: "Tu pedido va en camino",
    });
  });
});
