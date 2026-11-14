import { describe, expect, it } from "vitest";
import {
  checkAnthropic,
  checkGoogleAi,
  checkMeta,
  checkPayphone,
  checkResend,
  checkSmtp,
  checkYoutube,
} from "@/supabase/functions/integrations/check";
import {
  sendInvoiceEmail,
  type InvoiceEmail,
} from "@/supabase/functions/sri-invoices/email";

/** Un fetch falso que responde siempre lo mismo y anota la URL. */
function fakeFetch(status: number, body: unknown = {}) {
  const calls: string[] = [];
  const impl = async (url: string) => {
    calls.push(url);
    return new Response(JSON.stringify(body), { status });
  };
  return { impl, calls };
}
const offline = async () => {
  throw new Error("sin red");
};

describe("Integraciones · prueba de conexión de la IA (Anthropic)", () => {
  it("conectada si lista los modelos; rechazada con 401 o 403", async () => {
    const ok = fakeFetch(200);
    expect(await checkAnthropic("sk-ant-x", ok.impl)).toMatchObject({
      ok: true,
      rejected: false,
    });
    expect(ok.calls[0]).toContain("api.anthropic.com/v1/models");
    for (const status of [401, 403]) {
      expect(await checkAnthropic("sk-ant-x", fakeFetch(status).impl)).toMatchObject({
        ok: false,
        rejected: true,
      });
    }
  });

  it("un error del proveedor o sin red no rechaza la clave: se guarda y se anota", async () => {
    expect(await checkAnthropic("sk-ant-x", fakeFetch(500).impl)).toMatchObject({
      ok: false,
      rejected: false,
    });
    expect(await checkAnthropic("sk-ant-x", offline)).toMatchObject({
      ok: false,
      rejected: false,
    });
  });
});

describe("Integraciones · prueba de conexión de Google AI (Gemini, B8.5)", () => {
  it("conectada si lista los modelos, con la clave en la cabecera y no en la dirección", async () => {
    const seen: { url: string; key: string | null }[] = [];
    const impl = async (url: string, init?: RequestInit) => {
      seen.push({ url, key: new Headers(init?.headers).get("x-goog-api-key") });
      return new Response("{}", { status: 200 });
    };
    expect(await checkGoogleAi("AQ.clave-de-prueba", impl)).toEqual({
      ok: true,
      rejected: false,
      note: "Conectada con Google AI.",
    });
    expect(seen[0].url).toBe(
      "https://generativelanguage.googleapis.com/v1beta/models?pageSize=1"
    );
    expect(seen[0].url).not.toContain("AQ.clave");
    expect(seen[0].key).toBe("AQ.clave-de-prueba");
  });

  it("rechazada con 400 (clave inválida) o 403 (sin la API); un 500 o la red no rechazan", async () => {
    for (const status of [400, 401, 403])
      expect(await checkGoogleAi("x", fakeFetch(status).impl)).toMatchObject({
        ok: false,
        rejected: true,
      });
    expect(await checkGoogleAi("x", fakeFetch(500).impl)).toEqual({
      ok: false,
      rejected: false,
      note: "Google respondió 500.",
    });
    expect(await checkGoogleAi("x", offline)).toEqual({
      ok: false,
      rejected: false,
      note: "No se pudo llegar a Google.",
    });
  });
});

describe("Integraciones · las fuentes y la tarjeta (YouTube, Meta y PayPhone)", () => {
  it("YouTube: conectada; 400 o 403 rechazan, salvo la cuota agotada (la clave sirve)", async () => {
    expect(await checkYoutube("k", fakeFetch(200).impl)).toMatchObject({ ok: true });
    expect(await checkYoutube("k", fakeFetch(400).impl)).toMatchObject({
      rejected: true,
    });
    expect(await checkYoutube("k", fakeFetch(403).impl)).toMatchObject({
      rejected: true,
    });
    expect(
      await checkYoutube(
        "k",
        fakeFetch(403, {
          error: {
            message:
              "The request cannot be completed because you have exceeded your quota.",
          },
        }).impl
      )
    ).toMatchObject({ ok: false, rejected: false });
    expect(await checkYoutube("k", offline)).toMatchObject({
      ok: false,
      rejected: false,
    });
  });

  it("Meta: conectada con el usuario de la cuenta; 400 o 401 rechazan", async () => {
    expect(
      await checkMeta("t", "178414", fakeFetch(200, { username: "ojodelamo" }).impl)
    ).toEqual({
      ok: true,
      rejected: false,
      note: "Conectada con Instagram (@ojodelamo).",
    });
    expect(await checkMeta("t", "178414", fakeFetch(400).impl)).toMatchObject({
      rejected: true,
    });
    expect(await checkMeta("t", "178414", fakeFetch(401).impl)).toMatchObject({
      rejected: true,
    });
    expect(await checkMeta("t", "178414", offline)).toMatchObject({ rejected: false });
  });

  it("PayPhone: la transacción que no existe prueba el token; 401 rechaza y un 5xx no", async () => {
    const api = "https://pay.example";
    const ok = fakeFetch(400, { errorCode: 20 });
    expect(await checkPayphone("t", api, ok.impl)).toMatchObject({ ok: true });
    expect(ok.calls[0]).toBe(`${api}/api/button/V2/Confirm`);
    expect(await checkPayphone("t", api, fakeFetch(401).impl)).toMatchObject({
      rejected: true,
    });
    expect(await checkPayphone("t", api, fakeFetch(503).impl)).toMatchObject({
      ok: false,
      rejected: false,
    });
    expect(await checkPayphone("t", api, offline)).toMatchObject({ rejected: false });
  });
});

describe("Integraciones · prueba de conexión del correo (Resend)", () => {
  const domains = (status: string) => ({
    data: [{ name: "turestaurante.com", status }],
  });

  it("conectada solo con el dominio del remitente verificado", async () => {
    const verified = await checkResend(
      "re_x",
      "facturas@turestaurante.com",
      fakeFetch(200, domains("verified")).impl
    );
    expect(verified).toMatchObject({ ok: true, rejected: false });
    const pending = await checkResend(
      "re_x",
      "facturas@turestaurante.com",
      fakeFetch(200, domains("pending")).impl
    );
    expect(pending.ok).toBe(false);
    expect(pending.note).toContain("todavía no está verificado");
    const missing = await checkResend(
      "re_x",
      "facturas@otro.com",
      fakeFetch(200, domains("verified")).impl
    );
    expect(missing.note).toContain("Agrega y verifica el dominio otro.com");
  });

  it("una clave «solo envío» sirve; una inválida se rechaza", async () => {
    expect(
      await checkResend(
        "re_x",
        "a@b.com",
        fakeFetch(401, { name: "restricted_api_key" }).impl
      )
    ).toMatchObject({ ok: true, rejected: false });
    expect(
      await checkResend(
        "re_x",
        "a@b.com",
        fakeFetch(401, { name: "validation_error" }).impl
      )
    ).toMatchObject({ ok: false, rejected: true });
  });
});

describe("Integraciones · prueba de conexión del correo propio (SMTP)", () => {
  it("conectada si el servidor acepta; usuario o clave mala se rechaza; sin red no", async () => {
    expect(await checkSmtp(async () => true, "smtp.gmail.com")).toMatchObject({
      ok: true,
    });
    const auth = Object.assign(new Error("535"), { code: "EAUTH" });
    expect(
      await checkSmtp(async () => {
        throw auth;
      }, "smtp.gmail.com")
    ).toMatchObject({ ok: false, rejected: true });
    const down = Object.assign(new Error("timeout"), { code: "ETIMEDOUT" });
    const result = await checkSmtp(async () => {
      throw down;
    }, "smtp.gmail.com");
    expect(result).toMatchObject({ ok: false, rejected: false });
    expect(result.note).toContain("smtp.gmail.com");
  });

  it("la factura sale por el envío SMTP que llega por parámetro, con sus dos adjuntos", async () => {
    const mail: InvoiceEmail = {
      to: "cliente@ejemplo.ec",
      from: "dueno@gmail.com",
      fromName: "Prueba",
      subject: "Factura 001-002-000000001",
      text: "Adjunta",
      xml: { filename: "f.xml", base64: "PGYvPg==" },
      pdf: { filename: "f.pdf", base64: "JVBERg==" },
    };
    const sent: InvoiceEmail[] = [];
    const noFetch = async () => new Response(null, { status: 500 });
    expect(
      await sendInvoiceEmail(
        mail,
        { kind: "smtp", send: async (m) => void sent.push(m) },
        noFetch
      )
    ).toEqual({ sent: true });
    expect(sent[0].xml.filename).toBe("f.xml");
    const failed = await sendInvoiceEmail(
      mail,
      {
        kind: "smtp",
        send: async () => {
          throw Object.assign(new Error("x"), { code: "EAUTH" });
        },
      },
      noFetch
    );
    expect(failed).toEqual({ sent: false, reason: "el correo no salió (EAUTH)" });
  });

  it("D77: la copia oculta al restaurante llega al envío SMTP; sin copia (o una rara), el envío no lleva ninguna", async () => {
    const mail: InvoiceEmail = {
      to: "cliente@ejemplo.ec",
      from: "dueno@gmail.com",
      fromName: "Prueba",
      subject: "Factura 001-002-000000001",
      text: "Adjunta",
      xml: { filename: "f.xml", base64: "PGYvPg==" },
      pdf: { filename: "f.pdf", base64: "JVBERg==" },
    };
    const sent: InvoiceEmail[] = [];
    const smtp = {
      kind: "smtp",
      send: async (m: InvoiceEmail) => void sent.push(m),
    } as const;
    const noFetch = async () => new Response(null, { status: 500 });
    expect(
      await sendInvoiceEmail({ ...mail, bcc: "copia@ejemplo.ec" }, smtp, noFetch)
    ).toEqual({ sent: true, copied: true });
    expect(await sendInvoiceEmail(mail, smtp, noFetch)).toEqual({ sent: true });
    expect(
      await sendInvoiceEmail(
        { ...mail, bcc: "Restaurante <copia@ejemplo.ec>" },
        smtp,
        noFetch
      )
    ).toEqual({ sent: true });
    expect(sent.map((m) => m.bcc)).toEqual(["copia@ejemplo.ec", null, null]);
    expect(sent.every((m) => m.to === "cliente@ejemplo.ec")).toBe(true);
  });
});
