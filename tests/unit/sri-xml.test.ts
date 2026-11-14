import { readFileSync } from "node:fs";
import { join } from "node:path";
import forge from "node-forge";
import { signCreditNoteXml, signInvoiceXml } from "ec-sri-invoice-signer";
import { SignedXml } from "xml-crypto";
import { DOMParser } from "@xmldom/xmldom";
import { validateXML } from "xmllint-wasm";
import { describe, expect, it } from "vitest";
import {
  buildCreditNoteXml,
  buildDocumentXml,
  buildInvoiceXml,
  escapeXml,
  sriDate,
  type InvoiceForXml,
} from "@/supabase/functions/sri-invoices/xml";
import {
  cutOutcome,
  parseMessages,
  requestAuthorization,
  RETRY_MAX_MINUTES,
  retryDelayMinutes,
  sendToReception,
  SRI_BASE,
  SRI_TIMEOUT_MS,
  sriBaseUrl,
  unwrapComprobante,
  type FetchLike,
} from "@/supabase/functions/sri-invoices/soap";
import {
  ATTEMPT_ORIGINS,
  attemptOrigin,
  canSend,
  dispatchIds,
  dispatchTrigger,
  fillTrigger,
  keepGoing,
  QUEUE_BATCH,
  QUEUE_BUDGET_MS,
  SEND_PENDING_BUDGET_MS,
} from "@/supabase/functions/sri-invoices/queue";
import { EMAIL_TIMEOUT_MS } from "@/supabase/functions/sri-invoices/email";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

const XSD_DIR = join(process.cwd(), "supabase/functions/sri-invoices/xsd");

/** Una factura de ejemplo: datos inventados, con el 15 % y un `&` en el nombre. */
const invoice: InvoiceForXml = {
  environment: 1,
  access_key: "1210202601179000000000110010020000000011234567811",
  establishment_code: "001",
  emission_point_code: "002",
  sequential: 1,
  issue_date: "2026-10-12",
  issuer: {
    ruc: "1790000000001",
    legal_name: "Restaurante de Prueba & Cía",
    trade_name: "Prueba",
    head_office_address: "Av. Siempre Viva 123",
    establishment_address: "Av. Siempre Viva 123",
    keeps_books: false,
    rimpe_legend: "CONTRIBUYENTE RÉGIMEN RIMPE",
    special_taxpayer: null,
    withholding_agent: null,
    provider_ruc: null,
  },
  buyer_id_type: "07",
  buyer_id: "9999999999999",
  buyer_name: "CONSUMIDOR FINAL",
  buyer_address: null,
  buyer_email: null,
  subtotal: 14.78,
  total_discount: 0,
  tip: 0,
  total: 17,
  payment_code: "01",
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

async function validate(xml: string, xsd = "factura_V1.1.0.xsd") {
  return validateXML({
    xml: [{ fileName: "comprobante.xml", contents: xml }],
    schema: [
      {
        fileName: xsd,
        contents: readFileSync(join(XSD_DIR, xsd), "utf8"),
      },
    ],
    preload: [
      {
        fileName: "xmldsig-core-schema.xsd",
        contents: readFileSync(join(XSD_DIR, "xmldsig-core-schema.xsd"), "utf8"),
      },
    ],
  });
}

/** Un .p12 de prueba hecho aquí mismo: nunca se guarda en el repo. */
function testP12(password: string): { base64: string; certPem: string } {
  const keys = forge.pki.rsa.generateKeyPair(2048);
  const cert = forge.pki.createCertificate();
  cert.publicKey = keys.publicKey;
  cert.serialNumber = "0a1b2c";
  cert.validity.notBefore = new Date();
  cert.validity.notAfter = new Date(Date.now() + 365 * 86_400_000);
  const attrs = [{ name: "commonName", value: "FIRMA DE PRUEBA" }];
  cert.setSubject(attrs);
  cert.setIssuer(attrs);
  cert.sign(keys.privateKey, forge.md.sha256.create());
  const p12 = forge.pkcs12.toPkcs12Asn1(keys.privateKey, [cert], password, {
    algorithm: "3des",
  });
  return {
    base64: forge.util.encode64(forge.asn1.toDer(p12).getBytes()),
    certPem: forge.pki.certificateToPem(cert),
  };
}

describe("XML de la factura 1.1.0 (H26)", () => {
  it("valida contra el XSD oficial del SRI", async () => {
    const result = await validate(buildInvoiceXml(invoice));
    expect(result.errors, JSON.stringify(result.errors)).toEqual([]);
    expect(result.valid).toBe(true);
  });

  it("con comprador, correo y RUC del proveedor también valida", async () => {
    const xml = buildInvoiceXml({
      ...invoice,
      buyer_id_type: "04",
      buyer_id: "1790000000001",
      buyer_name: "Empresa <Prueba>",
      buyer_address: "Quito",
      buyer_email: "factura@ejemplo.ec",
      issuer: { ...invoice.issuer, provider_ruc: "1790000000001", keeps_books: true },
      payment_code: "20",
    });
    expect(xml).toContain(
      '<campoAdicional nombre="RUC Proveedor">1790000000001</campoAdicional>'
    );
    expect(xml).toContain("<obligadoContabilidad>SI</obligadoContabilidad>");
    expect((await validate(xml)).valid).toBe(true);
  });

  it("la cuenta de una reserva lleva dos formas de pago y también valida (6.1 B)", async () => {
    const xml = buildInvoiceXml({
      ...invoice,
      payments: [
        { code: "20", total: 8.5 },
        { code: "01", total: 8.5 },
      ],
    });
    expect(xml).toContain(
      "<pagos><pago><formaPago>20</formaPago><total>8.50</total></pago>" +
        "<pago><formaPago>01</formaPago><total>8.50</total></pago></pagos>"
    );
    expect((await validate(xml)).valid).toBe(true);
    // Sin la lista, una sola por el total, como siempre.
    expect(buildInvoiceXml({ ...invoice, payments: null })).toContain(
      "<pagos><pago><formaPago>01</formaPago><total>17.00</total></pago></pagos>"
    );
  });

  it("escapa el & y los signos que rompen el XML, y la fecha va dd/mm/aaaa", () => {
    expect(escapeXml("A & B <c>")).toBe("A &amp; B &lt;c&gt;");
    expect(buildInvoiceXml(invoice)).toContain("Restaurante de Prueba &amp; Cía");
    expect(sriDate("2026-10-12")).toBe("12/10/2026");
  });

  it("firmada con un certificado de prueba, la firma se verifica y sigue validando", async () => {
    const { base64, certPem } = testP12("clave-de-prueba");
    const signed = signInvoiceXml(buildInvoiceXml(invoice), base64, {
      pkcs12Password: "clave-de-prueba",
    });
    expect(signed).toContain("<ds:Signature");
    expect(signed).toContain("xades:SignedProperties");
    const doc = new DOMParser().parseFromString(signed, "text/xml");
    const signature = doc.getElementsByTagNameNS(
      "http://www.w3.org/2000/09/xmldsig#",
      "Signature"
    )[0];
    const verifier = new SignedXml({ publicCert: certPem });
    verifier.loadSignature(signature as unknown as Node);
    expect(verifier.checkSignature(signed)).toBe(true);
    // Tocar el comprobante después de firmar rompe la firma.
    const tampered = signed.replace(
      "<importeTotal>17.00</importeTotal>",
      "<importeTotal>1.00</importeTotal>"
    );
    const again = new SignedXml({ publicCert: certPem });
    again.loadSignature(signature as unknown as Node);
    // xml-crypto rechaza con false o con un error, según el caso.
    let tamperedOk: boolean;
    try {
      tamperedOk = again.checkSignature(tampered);
    } catch {
      tamperedOk = false;
    }
    expect(tamperedOk).toBe(false);
    expect((await validate(signed)).valid).toBe(true);
  }, 30_000);
});

/** La nota de crédito de esa factura, a nombre de una empresa (no a consumidor final). */
const creditNote: InvoiceForXml = {
  ...invoice,
  doc_type: "04",
  access_key: "1310202604179000000000110010020000000011234567819",
  issue_date: "2026-10-13",
  buyer_id_type: "04",
  buyer_id: "1790000000001",
  buyer_name: "Empresa de Prueba",
  buyer_email: "factura@ejemplo.ec",
  total: 17,
  modified_number: "001-002-000000001",
  modified_issue_date: "2026-10-12",
  reason: "Pedido cancelado por el cliente",
};
const NC_XSD = "notaCredito_V1.1.0.xsd";

describe("XML de la nota de crédito 1.1.0 (H27)", () => {
  it("valida contra el XSD oficial del SRI y modifica la factura con su número y fecha", async () => {
    const xml = buildCreditNoteXml(creditNote);
    const result = await validate(xml, NC_XSD);
    expect(result.errors, JSON.stringify(result.errors)).toEqual([]);
    expect(xml).toContain("<codDoc>04</codDoc>");
    expect(xml).toContain("<codDocModificado>01</codDocModificado>");
    expect(xml).toContain("<numDocModificado>001-002-000000001</numDocModificado>");
    expect(xml).toContain(
      "<fechaEmisionDocSustento>12/10/2026</fechaEmisionDocSustento>"
    );
    expect(xml).toContain("<valorModificacion>17.00</valorModificacion>");
    expect(xml).toContain("<codigoInterno>HAMB</codigoInterno>");
    // Sin propina ni forma de pago: el esquema de la nota de crédito no los tiene.
    expect(xml).not.toContain("<propina>");
    expect(xml).not.toContain("<pagos>");
  });

  it("buildDocumentXml elige el esquema por el tipo de comprobante", () => {
    expect(buildDocumentXml(creditNote)).toContain("<notaCredito ");
    expect(buildDocumentXml(invoice)).toContain("<factura ");
  });

  it("sin la factura que modifica o sin motivo no se arma", () => {
    expect(() => buildCreditNoteXml({ ...creditNote, reason: null })).toThrow();
    expect(() => buildCreditNoteXml({ ...creditNote, modified_number: null })).toThrow();
  });

  it("parcial (P6b): una sola unidad de la línea, con sus totales, valida contra el XSD", async () => {
    // De 2 hamburguesas (14,78 + 2,22) se acredita una: 7,39 + 1,11 = 8,50.
    const partial: InvoiceForXml = {
      ...creditNote,
      subtotal: 7.39,
      total: 8.5,
      totals_by_rate: [{ code: "4", rate: 15, base: 7.39, value: 1.11 }],
      lines: [
        {
          ...invoice.lines[0],
          quantity: 1,
          subtotal: 7.39,
          tax_base: 7.39,
          tax_value: 1.11,
        },
      ],
      reason: "Devolución de un plato quitado del pedido",
    };
    const xml = buildCreditNoteXml(partial);
    const result = await validate(xml, NC_XSD);
    expect(result.errors, JSON.stringify(result.errors)).toEqual([]);
    expect(xml).toContain("<valorModificacion>8.50</valorModificacion>");
    expect(xml).toContain("<totalSinImpuestos>7.39</totalSinImpuestos>");
    expect(xml).toContain("<cantidad>1.000000</cantidad>");
  });

  it("firmada, sigue validando contra el XSD", async () => {
    const { base64 } = testP12("clave-de-prueba");
    const signed = signCreditNoteXml(buildCreditNoteXml(creditNote), base64, {
      pkcs12Password: "clave-de-prueba",
    });
    expect(signed).toContain("<ds:Signature");
    expect((await validate(signed, NC_XSD)).valid).toBe(true);
  }, 30_000);
});

describe("Servicios del SRI (H26)", () => {
  const respond =
    (text: string, status = 200): FetchLike =>
    async () =>
      new Response(text, { status });

  it("a qué SRI va: el simulado en local, salvo el de pruebas pedido desde la PC (22-oct)", () => {
    const simulator = "http://kong:8000/functions/v1/sri-simulado";
    const base = (environment: number, local: boolean, realTestFromLocal: boolean) =>
      sriBaseUrl({ environment, local, realTestFromLocal, simulator });
    expect(base(1, false, false)).toBe(SRI_BASE[1]);
    expect(base(2, false, false)).toBe(SRI_BASE[2]);
    // Fuera de la pila local la variable no cambia nada.
    expect(base(2, false, true)).toBe(SRI_BASE[2]);
    expect(base(1, true, false)).toBe(simulator);
    expect(base(2, true, false)).toBe(simulator);
    expect(base(1, true, true)).toBe(SRI_BASE[1]);
    // El SRI de producción nunca recibe nada desde local.
    expect(base(2, true, true)).toBe(simulator);
  });

  it("recepción: RECIBIDA o DEVUELTA con sus mensajes", async () => {
    const ok = await sendToReception(
      "<factura/>",
      "http://sri",
      respond("<ns2:respuesta><estado>RECIBIDA</estado></ns2:respuesta>")
    );
    expect(ok).toEqual({ state: "RECIBIDA", messages: [] });
    const back = await sendToReception(
      "<factura/>",
      "http://sri",
      respond(
        "<estado>DEVUELTA</estado><mensajes><mensaje><identificador>43</identificador>" +
          "<mensaje>CLAVE ACCESO REGISTRADA</mensaje><tipo>ERROR</tipo></mensaje></mensajes>"
      )
    );
    expect(back.state).toBe("DEVUELTA");
    expect(back.messages).toEqual([
      {
        identificador: "43",
        mensaje: "CLAVE ACCESO REGISTRADA",
        informacionAdicional: undefined,
        tipo: "ERROR",
      },
    ]);
  });

  it("un SRI caído es un error que va a la cola, no una respuesta", async () => {
    await expect(
      sendToReception("<factura/>", "http://sri", respond("", 503))
    ).rejects.toThrow(/503/);
  });

  // Revisión de 3.1 (P1-04): un SRI que acepta la conexión y no responde.
  const hanging: FetchLike = (_url, init) =>
    new Promise((_resolve, reject) => {
      init.signal?.addEventListener("abort", () => reject(init.signal?.reason));
    });

  it("cada llamada al SRI lleva tiempo límite: colgado, se corta y se anota como un corte", async () => {
    const SHORT_MS = 20;
    const reception = await sendToReception(
      "<factura/>",
      "http://sri",
      hanging,
      SHORT_MS
    ).catch((e: unknown) => e);
    const authorization = await requestAuthorization(
      "1".repeat(49),
      "http://sri",
      hanging,
      SHORT_MS
    ).catch((e: unknown) => e);
    expect((reception as Error).name).toBe("TimeoutError");
    expect((authorization as Error).name).toBe("TimeoutError");
    expect(cutOutcome(reception)).toBe(
      `El SRI no respondió en ${SRI_TIMEOUT_MS / 1000} s`
    );
    expect(cutOutcome(new Error("Recepción respondió HTTP 503"))).toBe(
      "Error: Recepción respondió HTTP 503"
    );
    expect(cutOutcome(new Error("x".repeat(500))).length).toBe(200);
  });

  it("sin pasar un tiempo, usa SRI_TIMEOUT_MS (la señal llega a fetch)", async () => {
    let signal: AbortSignal | null | undefined;
    await sendToReception("<factura/>", "http://sri", async (_u, init) => {
      signal = init.signal;
      return new Response("<estado>RECIBIDA</estado>", { status: 200 });
    });
    expect(signal).toBeInstanceOf(AbortSignal);
    expect(signal?.aborted).toBe(false);
  });

  it("autorización: AUTORIZADO con el XML; RECHAZADO cuenta como NO AUTORIZADO; vacío, en proceso", async () => {
    const ok = await requestAuthorization(
      "1".repeat(49),
      "http://sri",
      respond(
        "<autorizacion><estado>AUTORIZADO</estado><numeroAutorizacion>111</numeroAutorizacion>" +
          "<fechaAutorizacion>2026-10-12T10:00:00-05:00</fechaAutorizacion>" +
          '<comprobante><![CDATA[<factura id="comprobante"/>]]></comprobante></autorizacion>'
      )
    );
    expect(ok).toMatchObject({
      state: "AUTORIZADO",
      number: "111",
      xml: '<factura id="comprobante"/>',
    });
    const no = await requestAuthorization(
      "1".repeat(49),
      "http://sri",
      respond("<estado>RECHAZADO</estado>")
    );
    expect(no.state).toBe("NO AUTORIZADO");
    const wait = await requestAuthorization(
      "1".repeat(49),
      "http://sri",
      respond("<autorizaciones/>")
    );
    expect(wait.state).toBe("EN PROCESO");
  });

  it("el comprobante escapado se recupera y los mensajes con información adicional se leen", () => {
    expect(unwrapComprobante("&lt;factura&gt;&amp;&lt;/factura&gt;")).toBe(
      "<factura>&</factura>"
    );
    expect(
      parseMessages(
        "<mensaje><identificador>60</identificador><mensaje>AMBIENTE</mensaje>" +
          "<informacionAdicional>pruebas</informacionAdicional><tipo>ADVERTENCIA</tipo></mensaje>"
      )
    ).toEqual([
      {
        identificador: "60",
        mensaje: "AMBIENTE",
        informacionAdicional: "pruebas",
        tipo: "ADVERTENCIA",
      },
    ]);
  });

  it("la espera entre intentos crece y tiene tope de 15 minutos (3.1)", () => {
    expect([1, 2, 3, 4, 5, 6].map(retryDelayMinutes)).toEqual([1, 2, 4, 8, 15, 15]);
    expect(retryDelayMinutes(30)).toBe(15);
    expect(retryDelayMinutes(0)).toBe(1);
  });
});

describe("la cola del SRI: gemelas de la base (3.1)", () => {
  it("el tope de la espera es el mismo en la Edge Function y en sri_retry_delay", () => {
    const sql = latestFunctionBody("sri_retry_delay");
    const max = /c_max_minutes\s+constant int := (\d+);/.exec(sql);
    expect(Number(max?.[1])).toBe(RETRY_MAX_MINUTES);
    // La misma forma: 2^(n-1) acotado por el tope.
    expect(sql).toMatch(/power\(2, least\(greatest\(coalesce\(p_attempt, 1\) - 1, 0\)/);
  });

  it("los orígenes de un intento son los del CHECK y los de record_invoice_result", () => {
    const check = migrationFiles
      .map((f) => migrationText(f))
      .map(
        (sql) =>
          /electronic_invoice_attempts_origin_check\s+check \(origin is null or origin in \(([^)]+)\)\)/.exec(
            sql
          )?.[1]
      )
      .filter(Boolean)
      .pop();
    const list = (text: string | undefined) =>
      [...(text ?? "").matchAll(/'([a-z]+)'/g)].map((m) => m[1]).sort();
    expect(list(check)).toEqual([...ATTEMPT_ORIGINS].sort());
    const record = /v_origin not in \(([^)]+)\)/.exec(
      latestFunctionBody("record_invoice_result")
    )?.[1];
    expect(list(record)).toEqual([...ATTEMPT_ORIGINS].sort());
  });

  it("el envío inmediato manda origin = cobro y el reloj nada", () => {
    const now = latestFunctionBody("sri_dispatch_now");
    expect(now).toMatch(/'origin', 'cobro'/);
    expect(dispatchTrigger("cobro")).toBe("cobro");
    expect(dispatchTrigger(undefined)).toBe("reloj");
    expect(dispatchTrigger("manual")).toBe("reloj");
  });

  it("el envío inmediato lleva la factura del cobro: va primero y solo ella sale como «cobro» (P1-05)", () => {
    expect(latestFunctionBody("sri_dispatch_now")).toMatch(
      /'invoice_ids', case when p_invoice is null/
    );
    expect(latestFunctionBody("orders_auto_invoice")).toMatch(
      /sri_dispatch_now\(public\.try_uuid\(v_result->>'invoice_id'\)\)/
    );
    const a = "0f8b1c2d-3e4f-4a5b-8c6d-7e8f9a0b1c2d";
    const b = "1f8b1c2d-3e4f-4a5b-8c6d-7e8f9a0b1c2d";
    expect(dispatchIds([a, a, b])).toEqual([a, b]);
    expect(dispatchIds(["no-es-uuid", 7, null, a])).toEqual([a]);
    expect(dispatchIds("abc")).toEqual([]);
    expect(dispatchIds(undefined)).toEqual([]);
    const many = Array.from(
      { length: QUEUE_BATCH + 5 },
      (_, i) => `0f8b1c2d-3e4f-4a5b-8c6d-${String(i).padStart(12, "0")}`
    );
    expect(dispatchIds(many)).toHaveLength(QUEUE_BATCH);
    // El resto de la tanda sale como la cola de respaldo.
    expect(fillTrigger("cobro")).toBe("reloj");
    expect(fillTrigger("reloj")).toBe("reloj");
    expect(fillTrigger("manual")).toBe("manual");
  });

  it("antes de firmar se mira el estado: una autorizada o anulada nunca sale; una devuelta solo si una persona la pide (P1-03)", () => {
    for (const s of ["pendiente", "firmada", "recibida"]) {
      expect(canSend(s, false)).toBe(true);
      expect(canSend(s, true)).toBe(true);
    }
    for (const s of ["devuelta", "no_autorizada"]) {
      expect(canSend(s, false)).toBe(false);
      expect(canSend(s, true)).toBe(true);
    }
    for (const s of ["autorizada", "anulada"]) {
      expect(canSend(s, false)).toBe(false);
      expect(canSend(s, true)).toBe(false);
    }
  });

  it("un paso de una factura cabe en su reserva: dos llamadas al SRI con su tiempo límite (P1-03 y P1-04)", () => {
    const minutes = (name: string) =>
      Number(
        /c_claim\s+constant interval := interval '(\d+) minutes'/.exec(
          latestFunctionBody(name)
        )?.[1]
      );
    const claimMs = minutes("sri_claim_invoices") * 60_000;
    expect(minutes("record_invoice_result")).toBe(minutes("sri_claim_invoices"));
    // Recepción y autorización, cada una con su tiempo límite, con margen.
    expect(2 * SRI_TIMEOUT_MS).toBeLessThan(claimMs / 2);
  });

  it("una corrida cabe en el límite de la Edge Function (150 s), con su última factura", () => {
    const EDGE_FUNCTION_LIMIT_MS = 150_000;
    const lastInvoiceMs = 2 * SRI_TIMEOUT_MS + EMAIL_TIMEOUT_MS;
    expect(QUEUE_BUDGET_MS + lastInvoiceMs).toBeLessThan(EDGE_FUNCTION_LIMIT_MS);
    expect(SEND_PENDING_BUDGET_MS + lastInvoiceMs).toBeLessThan(EDGE_FUNCTION_LIMIT_MS);
  });

  it("una tanda cabe en el tope de CPU de la Edge Function (2 s), con varias a la vez (docs/22 §3.8)", () => {
    const CPU_LIMIT_MS = 2_000;
    // Firma ~61 ms y RIDE ~12 ms (medido el 20-oct con RSA de 2048 bits), redondeado.
    const CPU_PER_INVOICE_MS = 80;
    const CONCURRENT_RUNS = 4; // el reloj, dos cobros y una persona
    expect(QUEUE_BATCH * CPU_PER_INVOICE_MS * CONCURRENT_RUNS).toBeLessThan(CPU_LIMIT_MS);
  });

  it("la cola deja de empezar facturas antes de que pg_net deje de esperar (jobs_post)", () => {
    const pgNetWaitMs = Number(
      /c_timeout_ms constant int := (\d+);/.exec(latestFunctionBody("jobs_post"))?.[1]
    );
    expect(pgNetWaitMs).toBeGreaterThan(0);
    expect(QUEUE_BUDGET_MS).toBeLessThan(pgNetWaitMs);
  });

  it("una corrida se para tras un corte, en el tope o pasado su tiempo (P1-06)", () => {
    const base = { done: 0, max: 10, elapsedMs: 0, budgetMs: 1000, cut: false };
    expect(keepGoing(base)).toBe(true);
    expect(keepGoing({ ...base, cut: true })).toBe(false);
    expect(keepGoing({ ...base, done: 10 })).toBe(false);
    expect(keepGoing({ ...base, elapsedMs: 1000 })).toBe(false);
    expect(keepGoing({ ...base, done: 9, elapsedMs: 999 })).toBe(true);
  });

  it("«enviar todo lo pendiente» cuenta como remaining solo lo que se puede enviar ahora (P1-06)", () => {
    const sql = latestFunctionBody("sri_queue_authorize");
    expect(sql).toMatch(/'due', v_due/);
    expect(sql).toMatch(
      /count\(\*\) filter \(where \(claimed_until is null or claimed_until <= now\(\)\)\s+and \(next_attempt_at is null or next_attempt_at <= now\(\)\)\)/
    );
  });

  it("una persona es «manual»; lo automático sobre una factura con intentos es «reintento»", () => {
    expect(attemptOrigin("manual", 0)).toBe("manual");
    expect(attemptOrigin("manual", 3)).toBe("manual");
    expect(attemptOrigin("cobro", 0)).toBe("cobro");
    expect(attemptOrigin("reloj", 0)).toBe("reloj");
    expect(attemptOrigin("cobro", 2)).toBe("reintento");
    expect(attemptOrigin("reloj", 1)).toBe("reintento");
  });
});
