import * as PdfLib from "pdf-lib";
import { describe, expect, it } from "vitest";
import { pdfSafe, renderRide, rideModel } from "@/supabase/functions/sri-invoices/ride";
import {
  bytesToBase64,
  emailTransport,
  sendInvoiceEmail,
  type InvoiceEmail,
} from "@/supabase/functions/sri-invoices/email";
import type { InvoiceForXml } from "@/supabase/functions/sri-invoices/xml";

/** Una factura de ejemplo con datos inventados. */
const invoice: InvoiceForXml = {
  environment: 1,
  access_key: "1210202601179000000000110010020000000011234567811",
  establishment_code: "001",
  emission_point_code: "002",
  sequential: 1,
  issue_date: "2026-10-12",
  issuer: {
    ruc: "1790000000001",
    legal_name: "Restaurante de Prueba",
    trade_name: "Prueba",
    head_office_address: "Av. Siempre Viva 123",
    establishment_address: "Av. Siempre Viva 123",
    keeps_books: false,
    rimpe_legend: "CONTRIBUYENTE RÉGIMEN RIMPE",
    special_taxpayer: null,
    withholding_agent: null,
    provider_ruc: null,
  },
  buyer_id_type: "04",
  buyer_id: "1790000000001",
  buyer_name: "Empresa de Prueba",
  buyer_address: "Quito",
  buyer_email: "factura@ejemplo.ec",
  subtotal: 14.78,
  total_discount: 0,
  tip: 0,
  total: 17,
  payment_code: "20",
  totals_by_rate: [{ code: "4", rate: 15, base: 14.78, value: 2.22 }],
  lines: [
    {
      main_code: "HAMB",
      description: "Hamburguesa · Normal",
      quantity: 2,
      unit_price: 7.391304,
      discount: 0,
      subtotal: 14.78,
      tax_code: "2",
      rate_code: "4",
      rate: 15,
      tax_base: 14.78,
      tax_value: 2.22,
    },
  ],
};

describe("RIDE de la factura (H27)", () => {
  const model = rideModel(invoice, {
    number: invoice.access_key,
    date: "2026-10-12T10:00:00-05:00",
  });
  const all = JSON.stringify(model);

  it("trae los campos obligatorios del Anexo 2", () => {
    for (const field of [
      "R.U.C.",
      "FACTURA No.",
      "NÚMERO DE AUTORIZACIÓN",
      "FECHA Y HORA DE AUTORIZACIÓN",
      "AMBIENTE",
      "EMISIÓN",
      "CLAVE DE ACCESO",
      "RAZÓN SOCIAL",
      "DIRECCIÓN MATRIZ",
      "OBLIGADO A LLEVAR CONTABILIDAD",
      "IDENTIFICACIÓN",
      "FECHA DE EMISIÓN",
      "SUBTOTAL SIN IMPUESTOS",
      "PROPINA",
      "VALOR TOTAL",
    ]) {
      expect(all, field).toContain(field);
    }
    expect(all).toContain("001-002-000000001");
    expect(all).toContain("CONTRIBUYENTE RÉGIMEN RIMPE");
    expect(all).toContain("OTROS CON UTILIZACION DEL SISTEMA FINANCIERO");
    expect(model.totals).toContainEqual(["IVA 15%", "2.22"]);
    expect(model.extra).toContainEqual(["Email", "factura@ejemplo.ec"]);
  });

  it("la cuenta de una reserva con anticipo lleva una fila por forma de pago (6.1 B)", () => {
    const split = rideModel(
      {
        ...invoice,
        payments: [
          { code: "20", total: 10 },
          { code: "01", total: 7 },
        ],
      },
      { number: invoice.access_key, date: null }
    );
    expect(split.payment).toEqual([
      ["OTROS CON UTILIZACION DEL SISTEMA FINANCIERO", "10.00"],
      ["SIN UTILIZACION DEL SISTEMA FINANCIERO", "7.00"],
    ]);
  });

  it("lo que no aplica no sale (contribuyente especial, agente de retención)", () => {
    expect(all).not.toContain("CONTRIBUYENTE ESPECIAL");
    expect(all).not.toContain("AGENTE DE RETENCIÓN");
  });

  it("se dibuja como un PDF A4 con la fuente estándar", async () => {
    const pdf = await renderRide(model, PdfLib as never);
    expect(new TextDecoder().decode(pdf.slice(0, 5))).toBe("%PDF-");
    const doc = await PdfLib.PDFDocument.load(pdf);
    expect(doc.getPageCount()).toBe(1);
    expect(doc.getTitle()).toContain("001-002-000000001");
  });

  it("los caracteres que la fuente no tiene se reemplazan, no rompen el PDF", () => {
    expect(pdfSafe("Ñandú · café → 🍔")).toBe("Ñandú · café ? ?");
  });
});

describe("RIDE de la nota de crédito (H27)", () => {
  const model = rideModel(
    {
      ...invoice,
      doc_type: "04",
      sequential: 3,
      modified_number: "001-002-000000001",
      modified_issue_date: "2026-10-12",
      reason: "Pedido cancelado",
    },
    { number: invoice.access_key, date: null }
  );
  const all = JSON.stringify(model);

  it("dice NOTA DE CRÉDITO y trae la factura que modifica, su fecha y el motivo", () => {
    expect(model.title).toBe("NOTA DE CRÉDITO");
    expect(all).toContain("NOTA DE CRÉDITO No.");
    expect(model.modified).toEqual([
      ["COMPROBANTE QUE SE MODIFICA", "FACTURA 001-002-000000001"],
      ["FECHA DE EMISIÓN (COMPROBANTE A MODIFICAR)", "12/10/2026"],
      ["RAZÓN DE MODIFICACIÓN", "Pedido cancelado"],
    ]);
  });

  it("no lleva forma de pago ni propina, y se dibuja", async () => {
    expect(model.payment).toEqual([]);
    expect(all).not.toContain("PROPINA");
    const doc = await PdfLib.PDFDocument.load(await renderRide(model, PdfLib as never));
    expect(doc.getTitle()).toContain("001-002-000000003");
  });
});

describe("Correo de la factura (H27)", () => {
  const mail: InvoiceEmail = {
    to: "factura@ejemplo.ec",
    from: "facturas@ejemplo.ec",
    fromName: "Prueba",
    subject: "Factura 001-002-000000001",
    text: "Adjunta",
    xml: {
      filename: "f.xml",
      base64: bytesToBase64(new TextEncoder().encode("<factura/>")),
    },
    pdf: { filename: "f.pdf", base64: bytesToBase64(new Uint8Array([37, 80, 68, 70])) },
  };

  it("elige el transporte: proveedor si hay clave, Mailpit en local, nada en producción sin proveedor", () => {
    expect(emailTransport({ resendKey: "x", local: true }).kind).toBe("resend");
    expect(emailTransport({ local: true }).kind).toBe("mailpit");
    expect(emailTransport({ local: false })).toEqual({ kind: "none" });
  });

  it("manda el XML y el RIDE juntos; sin proveedor no envía y dice por qué", async () => {
    const captured: { body?: { Attachments: { Filename: string }[] } } = {};
    const ok = await sendInvoiceEmail(
      mail,
      { kind: "mailpit", url: "http://mail" },
      async (_u, init) => {
        captured.body = JSON.parse(String(init.body));
        return new Response("{}", { status: 200 });
      }
    );
    expect(ok).toEqual({ sent: true });
    expect(captured.body?.Attachments.map((a) => a.Filename)).toEqual(["f.xml", "f.pdf"]);
    expect(await sendInvoiceEmail(mail, { kind: "none" }, fetch)).toEqual({
      sent: false,
      reason: "sin proveedor de correo (DR25)",
    });
    const down = await sendInvoiceEmail(
      mail,
      { kind: "resend", apiKey: "k" },
      async () => new Response("", { status: 500 })
    );
    expect(down.sent).toBe(false);
  });

  it("un proveedor que no responde o se cae no rompe el envío: queda «no respondió» (revisión de 3.1)", async () => {
    const SHORT_MS = 20;
    const hanging = (_u: string, init: RequestInit) =>
      new Promise<Response>((_resolve, reject) => {
        init.signal?.addEventListener("abort", () => reject(init.signal?.reason));
      });
    const expected = { sent: false, reason: "el proveedor de correo no respondió" };
    expect(
      await sendInvoiceEmail(mail, { kind: "resend", apiKey: "k" }, hanging, SHORT_MS)
    ).toEqual(expected);
    expect(
      await sendInvoiceEmail(mail, { kind: "mailpit", url: "http://mail" }, async () => {
        throw new TypeError("fetch failed");
      })
    ).toEqual(expected);
  });

  it("D77: la copia oculta al restaurante va como Bcc en Mailpit (una lista de direcciones) y bcc en Resend; sin copia no hay clave; una copia rara se descarta y el correo del cliente sale igual", async () => {
    const bodies: Record<string, unknown>[] = [];
    const capture = async (_u: string, init: RequestInit) => {
      bodies.push(JSON.parse(String(init.body)) as Record<string, unknown>);
      return new Response("{}", { status: 200 });
    };
    const mailpit = { kind: "mailpit", url: "http://mail" } as const;
    const resend = { kind: "resend", apiKey: "k" } as const;
    const copy = "copia@ejemplo.ec";
    // Mailpit (v1.31 de la pila local) responde HTTP 400 si Bcc trae objetos.
    expect(await sendInvoiceEmail({ ...mail, bcc: copy }, mailpit, capture)).toEqual({
      sent: true,
      copied: true,
    });
    expect(bodies[0].Bcc).toEqual([copy]);
    expect(await sendInvoiceEmail({ ...mail, bcc: copy }, resend, capture)).toEqual({
      sent: true,
      copied: true,
    });
    expect(bodies[1].bcc).toEqual([copy]);
    // Sin copia, el cuerpo es el de siempre.
    expect(await sendInvoiceEmail({ ...mail, bcc: null }, mailpit, capture)).toEqual({
      sent: true,
    });
    expect(Object.keys(bodies[2])).toEqual([
      "From",
      "To",
      "Subject",
      "Text",
      "Attachments",
    ]);
    // Una copia que no es una dirección simple no sale, y la del cliente sí.
    expect(
      await sendInvoiceEmail(
        { ...mail, bcc: "a@ejemplo.ec,b@ejemplo.ec" },
        resend,
        capture
      )
    ).toEqual({ sent: true });
    expect(bodies[3]).not.toHaveProperty("bcc");
    expect(bodies[3].to).toEqual([mail.to]);
  });

  it("base64 de bytes grandes sin desbordar la pila", () => {
    const big = new Uint8Array(200_000).fill(65);
    expect(atob(bytesToBase64(big)).length).toBe(200_000);
  });
});
