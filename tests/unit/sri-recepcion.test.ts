import { describe, expect, it } from "vitest";
import { receptionOutcome } from "@/supabase/functions/sri-invoices/soap";
import {
  invoiceEmailText,
  isSafeRecipient,
  sendInvoiceEmail,
} from "@/supabase/functions/sri-invoices/email";

/**
 * F-170 (docs/22 §3.8): qué hace el envío con cada respuesta de recepción
 * del SRI. Un error del emisor (RUC no activo, sin autorización,
 * establecimiento clausurado…) no es de la factura: no la deja devuelta, que
 * quemaría su número, sino que corta la tanda y la deja en la cola.
 */
describe("la respuesta de recepción del SRI", () => {
  const msg = (identificador: string) => ({
    identificador,
    mensaje: `error ${identificador}`,
  });

  it("recibida sigue a la autorización", () => {
    expect(receptionOutcome("RECIBIDA", [])).toBe("received");
  });

  it("43 o 70: ya entró, solo se consulta la autorización", () => {
    expect(receptionOutcome("DEVUELTA", [msg("43")])).toBe("already");
    expect(receptionOutcome("DEVUELTA", [msg("70")])).toBe("already");
  });

  it("un error del emisor corta la tanda y no deja la factura devuelta", () => {
    for (const code of ["2", "10", "28", "37", "56", "57", "63"])
      expect(receptionOutcome("DEVUELTA", [msg(code)]), code).toBe("issuer");
  });

  it("un error del contenido (35, 39, 52, 58) la deja devuelta", () => {
    for (const code of ["35", "39", "52", "58"])
      expect(receptionOutcome("DEVUELTA", [msg(code)]), code).toBe("returned");
  });
});

describe("el correo de un comprobante (F-171)", () => {
  const base = {
    name: "Factura",
    number: "001-002-000000123",
    issuerName: "El Ojo del Amo",
    accessKey: "1".repeat(49),
  };

  it("en producción dice que el SRI la autorizó", () => {
    const mail = invoiceEmailText({ ...base, environment: 2 });
    expect(mail.subject).toBe("Factura 001-002-000000123 de El Ojo del Amo");
    expect(mail.text).toContain("autorizada por el SRI.");
    expect(mail.text).not.toContain("PRUEBA");
  });

  it("en pruebas dice que es de prueba y sin validez tributaria", () => {
    const mail = invoiceEmailText({ ...base, environment: 1 });
    expect(mail.subject.startsWith("[PRUEBA] ")).toBe(true);
    expect(mail.text).toContain("no tiene validez tributaria");
    expect(mail.text).not.toContain("autorizada por el SRI.");
  });
});

/**
 * F-175: el correo de una factura sale solo a una dirección simple. Una
 * coma, comillas o `<>` podrían hacer que el proveedor lea otro nombre o un
 * segundo destinatario.
 */
describe("el destinatario del correo de una factura", () => {
  it("una dirección simple pasa; con caracteres raros, no", () => {
    expect(isSafeRecipient("cliente.final+factura@example.com")).toBe(true);
    for (const bad of [
      "a,b@example.com",
      '"x"<y@example.com>',
      "a;b@example.com",
      "a b@example.com",
      "a@example",
      "(x)a@example.com",
      `${"a".repeat(250)}@example.com`,
    ])
      expect(isSafeRecipient(bad), bad).toBe(false);
  });

  it("no se llama al proveedor si la dirección no es simple", async () => {
    let calls = 0;
    const result = await sendInvoiceEmail(
      {
        to: "a,b@example.com",
        from: "facturas@example.com",
        fromName: "Prueba",
        subject: "x",
        text: "x",
        xml: { filename: "f.xml", base64: "" },
        pdf: { filename: "f.pdf", base64: "" },
      },
      {
        kind: "smtp",
        send: async () => {
          calls += 1;
        },
      },
      async () => new Response(null)
    );
    expect(result.sent).toBe(false);
    expect(calls).toBe(0);
  });
});
