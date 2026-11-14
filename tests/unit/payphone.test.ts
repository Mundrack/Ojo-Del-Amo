import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import { BRAND } from "@/lib/brand";
import {
  allowedReturnOrigin,
  callerIp,
  payphoneApi,
  prepareAmounts,
  siteOrigins,
} from "@/supabase/functions/_shared/payphone";
import { checkPayphone } from "@/supabase/functions/integrations/check";

/** Un fetch falso que responde siempre lo mismo y anota la URL. */
function fakeFetch(status: number, body: unknown) {
  const calls: string[] = [];
  const impl = async (url: string) => {
    calls.push(url);
    return new Response(JSON.stringify(body), { status });
  };
  return { impl, calls };
}

describe("PayPhone (3b)", () => {
  it("la API es la de PayPhone, o la simulada en la pila local", () => {
    expect(payphoneApi(false, "http://kong:8000")).toBe(
      "https://pay.payphonetodoesposible.com"
    );
    expect(payphoneApi(true, "http://kong:8000")).toBe(
      "http://kong:8000/functions/v1/payphone-simulado"
    );
  });

  it("los montos de Prepare suman el total y no mandan partes en cero", () => {
    // 2 × 8,50 con IVA: base 14,78 e IVA 2,22.
    const withVat = prepareAmounts({
      amount: 1700,
      amount_with_tax: 1478,
      tax: 222,
      amount_without_tax: 0,
    });
    expect(withVat).toEqual({ amount: 1700, amountWithTax: 1478, tax: 222 });
    // Con envío sin IVA: lo demás va sin IVA.
    const withFee = prepareAmounts({
      amount: 1250,
      amount_with_tax: 1000,
      tax: 150,
      amount_without_tax: 100,
    });
    expect(withFee.amountWithoutTax! + withFee.amountWithTax! + withFee.tax!).toBe(1250);
    // Sin desglose, todo va sin IVA (PayPhone pide al menos una parte).
    expect(
      prepareAmounts({ amount: 500, amount_with_tax: 0, tax: 0, amount_without_tax: 0 })
    ).toEqual({ amount: 500, amountWithoutTax: 500 });
  });

  it("la prueba del token: 401 lo rechaza; «no existe» (errorCode 20) lo acepta", async () => {
    const bad = fakeFetch(401, { message: "Unauthorized" });
    const badResult = await checkPayphone("x".repeat(60), "https://api.test", bad.impl);
    expect(badResult).toMatchObject({ ok: false, rejected: true });
    expect(bad.calls[0]).toBe("https://api.test/api/button/V2/Confirm");

    const good = fakeFetch(400, { message: "La transacción no existe.", errorCode: 20 });
    expect(
      await checkPayphone("x".repeat(60), "https://api.test", good.impl)
    ).toMatchObject({
      ok: true,
      rejected: false,
    });

    const down = fakeFetch(503, {});
    expect(
      await checkPayphone("x".repeat(60), "https://api.test", down.impl)
    ).toMatchObject({
      ok: false,
      rejected: false,
    });
  });
});

/**
 * F-185: PayPhone vuelve solo a los sitios permitidos (antes, a cualquier
 * https con dominio que mandara el navegador) y la IP del tope de
 * confirmaciones sale en el mismo orden que client_ip() en la base.
 */
describe("a qué sitio vuelve el pago (F-185)", () => {
  const published = "https://ojo-del-amo.vercel.app";

  it("sin SITE_ORIGINS, solo el publicado; con él, la lista", () => {
    expect([...siteOrigins(undefined, published)]).toEqual([published]);
    expect([...siteOrigins(" https://a.ec/ , https://b.ec ", published)]).toEqual([
      "https://a.ec",
      "https://b.ec",
    ]);
  });

  it("un origen de otro sitio no vale; en la pila local, la propia máquina sí", () => {
    const allowed = siteOrigins(undefined, published);
    expect(allowedReturnOrigin(published, allowed, false)).toBe(published);
    expect(
      allowedReturnOrigin("https://malicioso.example.com", allowed, false)
    ).toBeNull();
    expect(allowedReturnOrigin("http://localhost:3000", allowed, false)).toBeNull();
    expect(allowedReturnOrigin("http://localhost:3000", allowed, true)).toBe(
      "http://localhost:3000"
    );
    expect(allowedReturnOrigin(null, allowed, true)).toBeNull();
  });

  it("el publicado de la función es el de la marca", () => {
    const source = readFileSync("supabase/functions/payphone/index.ts", "utf8");
    expect(source).toContain(`const PUBLISHED_ORIGIN = "${BRAND.publishedUrl}";`);
  });

  it("la IP: Cloudflare, luego el proxy, luego el último x-forwarded-for", () => {
    expect(
      callerIp(new Headers({ "cf-connecting-ip": "1.1.1.1", "x-real-ip": "2.2.2.2" }))
    ).toBe("1.1.1.1");
    expect(callerIp(new Headers({ "x-real-ip": "2.2.2.2" }))).toBe("2.2.2.2");
    expect(callerIp(new Headers({ "x-forwarded-for": "9.9.9.9, 3.3.3.3" }))).toBe(
      "3.3.3.3"
    );
    expect(callerIp(new Headers())).toBe("unknown");
  });
});
