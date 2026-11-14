// Edge Function `sri-invoices` (H26 y H27, docs/22 §3.2): arma el XML
// 1.1.0 de la factura o de la nota de crédito, lo firma con la firma de
// Vault, lo envía a recepción, consulta la autorización y, ya autorizado,
// arma el RIDE y manda el correo con el XML y el RIDE. Regla S14: la clave
// secreta de Supabase solo vive aquí.
//
// Acciones (fila 3.1: quien envía es el dueño o quien tiene «enviar
// facturas» sin cobrar ni caja; lo decide la base):
//   · send {invoice_id}: una factura, con el JWT (sri_send_authorize); la
//     reserva antes, y si otro proceso la tiene responde «en proceso»;
//   · resend {invoice_id}: vuelve a mandar el correo de una autorizada;
//   · process_queue: una tanda de la cola, con el token de Vault que manda
//     pg_net (el envío inmediato del cobro, origin = cobro con el id de su
//     factura, que va primero; o el reloj de respaldo de pg_cron) o con el
//     JWT (sri_queue_authorize);
//   · send_pending: «enviar todo lo pendiente», con el JWT: hasta unos 25 s,
//     sin esperar el próximo intento; devuelve {processed, remaining,
//     stalled}: remaining = las que se pueden enviar ahora; stalled = se
//     paró por un corte (quien repite la llamada corta ahí, o cuando
//     processed o remaining es 0).
// Cada factura se reserva en la base (sri_claim_invoices, for update skip
// locked) de una en una, justo antes de tocarla, y se vuelve a mirar su
// estado antes de firmar: dos corridas a la vez no la firman ni la mandan
// dos veces mientras la reserva esté vigente (2 minutos, renovada en cada
// paso; cada llamada al SRI corta a los SRI_TIMEOUT_MS). La firma y la clave
// nunca salen de la función ni se registran.
import { createClient } from "jsr:@supabase/supabase-js@2.117.3";
import { signCreditNoteXml, signInvoiceXml } from "npm:ec-sri-invoice-signer@1.8.2";
import forge from "npm:node-forge@1.4.2";
import { signingPkcs12, type ForgeLike } from "../_shared/p12.ts";
import * as PdfLib from "npm:pdf-lib@1.17.1";
import { buildDocumentXml, DOC_NAMES, type InvoiceForXml } from "./xml.ts";
import { renderRide, rideModel } from "./ride.ts";
import {
  bytesToBase64,
  emailTransport,
  invoiceEmailText,
  sendInvoiceEmail,
  type EmailTransport,
} from "./email.ts";
import { sendSmtp, smtpTransport } from "../_shared/smtp.ts";
import {
  cutOutcome,
  ISSUER_ERRORS,
  receptionOutcome,
  requestAuthorization,
  sendToReception,
  sriBaseUrl,
} from "./soap.ts";
import {
  attemptOrigin,
  canSend,
  dispatchIds,
  dispatchTrigger,
  fillTrigger,
  keepGoing,
  QUEUE_BATCH,
  QUEUE_BUDGET_MS,
  SEND_PENDING_BUDGET_MS,
  type AttemptOrigin,
  type SendContext,
} from "./queue.ts";

const URL = Deno.env.get("SUPABASE_URL") ?? "";
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
/** En la pila local (y la CI) la puerta es `kong`: se usa el SRI simulado. */
const LOCAL = (() => {
  try {
    return new globalThis.URL(URL).hostname === "kong";
  } catch {
    return false;
  }
})();
const BUCKET = "invoices";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const reply = (body: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
const fail = (error: string, message: string, status = 200) =>
  reply({ ok: false, error, message }, status);

const admin = createClient(URL, SERVICE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
});

/**
 * Solo cuenta en la pila local: el autor manda el ambiente 1 al SRI de
 * pruebas de verdad desde su PC (22-oct, docs/22 §3.2). Nunca abre el 2.
 */
const REAL_TEST_FROM_LOCAL = Deno.env.get("SRI_REAL_TEST_FROM_LOCAL") === "1";

/** La URL del SRI de cada ambiente (en local, el simulado; ver `sriBaseUrl`). */
function sriBase(environment: number): string {
  return sriBaseUrl({
    environment,
    local: LOCAL,
    realTestFromLocal: REAL_TEST_FROM_LOCAL,
    simulator: `${URL}/functions/v1/sri-simulado`,
  });
}

type Data = InvoiceForXml & {
  id: string;
  legal_entity_id: string;
  status: string;
  attempts: number;
  module_on: boolean;
  authorization_number: string | null;
  authorized_at: string | null;
  xml_path: string | null;
  ride_path: string | null;
  sender_email: string | null;
  /** D77: la copia oculta al restaurante (la de hoy en Configuración → Facturación). */
  copy_email: string | null;
};

/**
 * El correo de salida que el dueño configuró en Integraciones (Vault): su
 * correo por SMTP o su dominio en Resend. Si no hay, el de respaldo
 * (secreto de la función, o Mailpit en local).
 */
async function outgoingEmail(): Promise<{
  transport: EmailTransport;
  sender: string | null;
}> {
  const found = await admin.rpc("integration_for", { p_provider: "email" });
  const stored = found.data as {
    value?: string;
    config?: { mode?: string; sender?: string; host?: string; port?: number };
  } | null;
  const config = stored?.config ?? {};
  if (stored?.value && config.mode === "smtp") {
    const smtp = smtpTransport(
      { host: config.host ?? "", port: Number(config.port), sender: config.sender ?? "" },
      stored.value,
      LOCAL
    );
    return {
      sender: config.sender ?? null,
      transport: {
        kind: "smtp",
        send: (mail) =>
          sendSmtp(smtp, {
            from: mail.from,
            fromName: mail.fromName,
            to: mail.to,
            bcc: mail.bcc,
            subject: mail.subject,
            text: mail.text,
            attachments: [
              { ...mail.xml, contentType: "application/xml" },
              { ...mail.pdf, contentType: "application/pdf" },
            ],
          }),
      },
    };
  }
  if (stored?.value && config.mode === "resend") {
    return {
      sender: config.sender ?? null,
      transport: { kind: "resend", apiKey: stored.value },
    };
  }
  return {
    sender: null,
    transport: emailTransport({
      resendKey: Deno.env.get("RESEND_API_KEY"),
      local: LOCAL,
    }),
  };
}

/**
 * Ya autorizada: el RIDE (si falta) y el correo con el XML y el RIDE al
 * comprador, si dejó su correo. Lo que falle queda anotado; la factura ya
 * es válida aunque el correo no salga. Desde D77 el correo lleva una copia
 * oculta al restaurante si Configuración → Facturación tiene una; sin
 * correo del comprador (consumidor final) no sale nada, tampoco la copia.
 */
async function deliver(
  inv: Data,
  authorizedXml: string,
  stamp: Stamp
): Promise<string | undefined> {
  const pdfPath = `${inv.environment}/${inv.access_key}.pdf`;
  const pdf = await renderRide(
    rideModel(inv, {
      number: inv.authorization_number ?? inv.access_key,
      date: inv.authorized_at,
    }),
    PdfLib as never
  );
  await admin.storage
    .from(BUCKET)
    .upload(pdfPath, new Blob([pdf], { type: "application/pdf" }), {
      upsert: true,
      contentType: "application/pdf",
    });
  if (!inv.buyer_email) {
    await record(
      inv.id,
      {
        service: "correo",
        outcome: "sin correo del comprador",
        ride_path: pdfPath,
      },
      stamp
    );
    return "Sin correo del comprador.";
  }
  const number = `${inv.establishment_code}-${inv.emission_point_code}-${String(inv.sequential).padStart(9, "0")}`;
  const name = DOC_NAMES[inv.doc_type ?? "01"] ?? DOC_NAMES["01"];
  const out = await outgoingEmail();
  // F-171: en el ambiente de pruebas el correo dice que no tiene validez.
  const mail = invoiceEmailText({
    name,
    number,
    issuerName: inv.issuer.trade_name ?? inv.issuer.legal_name,
    accessKey: inv.access_key,
    environment: inv.environment,
  });
  const sent = await sendInvoiceEmail(
    {
      to: inv.buyer_email,
      bcc: inv.copy_email,
      from: out.sender ?? inv.sender_email ?? "facturas@localhost",
      fromName: inv.issuer.trade_name ?? inv.issuer.legal_name,
      subject: mail.subject,
      text: mail.text,
      xml: {
        filename: `${inv.access_key}.xml`,
        base64: bytesToBase64(new TextEncoder().encode(authorizedXml)),
      },
      pdf: { filename: `${inv.access_key}.pdf`, base64: bytesToBase64(pdf) },
    },
    out.transport,
    fetch
  );
  await record(
    inv.id,
    {
      service: "correo",
      outcome: sent.sent
        ? sent.copied
          ? "enviado · copia al restaurante"
          : "enviado"
        : (sent.reason ?? "no enviado"),
      ride_path: pdfPath,
      emailed: sent.sent,
      email_note: sent.sent ? null : (sent.reason ?? null),
    },
    stamp
  );
  return sent.sent ? undefined : sent.reason;
}

/** Reenviar el correo (y rehacer el RIDE) de una factura ya autorizada. */
async function resend(
  id: string,
  actor: string | null
): Promise<{ id: string; status: string; message?: string }> {
  const { data } = await admin.rpc("invoice_for_signing", { p_invoice: id });
  const inv = data as Data | null;
  if (!inv || inv.status !== "autorizada" || !inv.xml_path) {
    return {
      id,
      status: inv?.status ?? "not_found",
      message: "Solo se reenvía una factura autorizada.",
    };
  }
  const file = await admin.storage.from(BUCKET).download(inv.xml_path);
  if (!file.data)
    return { id, status: inv.status, message: "No se encontró el XML autorizado." };
  return {
    id,
    status: inv.status,
    message: await deliver(inv, await file.data.text(), { origin: "manual", actor }),
  };
}

/** De dónde vino el intento y quién lo pidió (electronic_invoice_attempts, 3.1). */
type Stamp = { origin: AttemptOrigin; actor: string | null };

/**
 * El resultado de un paso, con su origen. `release` (o un corte, o un
 * estado final) libera la reserva de la factura; si no, la base la extiende.
 * Si la base no lo guarda, queda en el registro de la función (solo el
 * código, sin datos): la reserva vence sola y la factura vuelve a la cola.
 */
async function record(id: string, p: Record<string, unknown>, stamp: Stamp) {
  const { error } = await admin.rpc("record_invoice_result", {
    p_invoice: id,
    p: { ...p, origin: stamp.origin, actor: stamp.actor },
  });
  if (error) console.error("record_invoice_result falló", error.code ?? "sin código");
}

/** La respuesta cuando la base no pudo reservar (antes se confundía con «se está enviando»). */
const CLAIM_FAILED = "No se pudo reservar la factura: inténtalo de nuevo en un momento.";

/**
 * Reserva facturas en la base (sri_claim_invoices): solo devuelve las que
 * nadie más tiene. `ids` = esas; null = la cola. `force` = sin esperar el
 * próximo intento (lo pide una persona). null = la base falló.
 */
async function claim(
  limit: number,
  ids: string[] | null,
  force: boolean
): Promise<string[] | null> {
  const { data, error } = await admin.rpc("sri_claim_invoices", {
    p_limit: limit,
    p_ids: ids,
    p_force: force,
  });
  if (error) {
    console.error("sri_claim_invoices falló", error.code ?? "sin código");
    return null;
  }
  return (data as string[] | null) ?? [];
}

/** Lo que deja cada factura en la respuesta; `cut` = chocó con un corte (para la tanda). */
type Step = { id: string; status: string; message?: string; cut?: boolean };

/** El `.p12` ya rearmado para firmar, por el `.p12` cargado (vive lo que dura una corrida). */
type SigningCache = Map<string, string>;

/**
 * El `.p12` con el par de firma primero (_shared/p12.ts). Rearmarlo cuesta
 * ~39 ms de CPU (medido el 20-oct, docs/22 §3.8): en una corrida se hace una
 * vez por certificado y no en cada factura.
 */
function signingP12(p12Base64: string, password: string, cache?: SigningCache): string {
  const hit = cache?.get(p12Base64);
  if (hit) return hit;
  const p12 = signingPkcs12(forge as unknown as ForgeLike, p12Base64, password);
  cache?.set(p12Base64, p12);
  return p12;
}

/**
 * Un paso completo de una factura ya reservada: firmar si hace falta, enviar
 * y consultar. `explicit` = una persona la pidió por su id («Enviar»), la
 * única forma de reenviar una devuelta o no autorizada.
 */
async function processInvoice(
  id: string,
  ctx: SendContext,
  explicit = false,
  cache?: SigningCache
): Promise<Step> {
  const { data } = await admin.rpc("invoice_for_signing", { p_invoice: id });
  const inv = data as Data | null;
  if (!inv) return { id, status: "not_found" };
  if (!inv.module_on)
    return { id, status: inv.status, message: "La facturación está apagada." };
  // Justo antes de firmar: una autorizada (o que otra corrida ya terminó) no
  // vuelve a salir. La reserva no se toca; vence sola.
  if (!canSend(inv.status, explicit))
    return { id, status: inv.status, message: "Esa factura ya no está por enviar." };
  const stamp: Stamp = {
    origin: attemptOrigin(ctx.trigger, inv.attempts ?? 0),
    actor: ctx.trigger === "manual" ? ctx.actor : null,
  };
  const base = sriBase(inv.environment);
  const signedPath = `${inv.environment}/${inv.access_key}-firmado.xml`;

  // 1) Firmar (o reusar el XML ya firmado: el reintento manda el mismo).
  let signed: string | null = null;
  if (inv.status === "firmada" || inv.status === "recibida") {
    const file = await admin.storage.from(BUCKET).download(signedPath);
    signed = file.data ? await file.data.text() : null;
  }
  if (!signed) {
    const cert = await admin.rpc("signing_certificate_for", {
      p_legal_entity: inv.legal_entity_id,
    });
    const c = cert.data as {
      p12_base64?: string;
      password?: string;
      expires_on?: string;
    } | null;
    if (
      !c?.p12_base64 ||
      !c.expires_on ||
      c.expires_on < new Date().toISOString().slice(0, 10)
    ) {
      await record(
        id,
        {
          service: "firma",
          outcome: "sin firma vigente",
          transient: true,
          messages: [
            {
              identificador: "FIRMA",
              mensaje:
                "No hay una firma vigente: carga una en Configuración → Facturación.",
            },
          ],
        },
        stamp
      );
      return { id, status: inv.status, message: "No hay una firma vigente.", cut: true };
    }
    try {
      const sign = inv.doc_type === "04" ? signCreditNoteXml : signInvoiceXml;
      // La librería firma con el primer certificado del .p12: va primero el de firma (_shared/p12.ts).
      const password = c.password ?? "";
      const p12 = signingP12(c.p12_base64, password, cache);
      signed = sign(buildDocumentXml(inv), p12, { pkcs12Password: password });
    } catch {
      // 3.1: también vuelve a la cola con espera creciente (antes quedaba
      // lista para el reloj, que ahora pasa cada minuto).
      await record(
        id,
        {
          service: "firma",
          outcome: "no se pudo firmar",
          transient: true,
          messages: [
            {
              identificador: "FIRMA",
              mensaje: "No se pudo firmar con la firma cargada.",
            },
          ],
        },
        stamp
      );
      return { id, status: inv.status, message: "No se pudo firmar.", cut: true };
    }
    await admin.storage
      .from(BUCKET)
      .upload(signedPath, new Blob([signed], { type: "application/xml" }), {
        upsert: true,
        contentType: "application/xml",
      });
    await record(id, { service: "firma", outcome: "firmada", status: "firmada" }, stamp);
  }

  // 2) Recepción (si todavía no entró).
  if (inv.status !== "recibida") {
    try {
      const received = await sendToReception(signed, base, fetch);
      const outcome = receptionOutcome(received.state, received.messages);
      // F-170 (docs/22 §3.8): un error del emisor (RUC no activo, sin
      // autorización, establecimiento clausurado…) no es de esta factura: no
      // la deja devuelta (se quemaría su número); queda en la cola con el
      // mensaje y la tanda se corta, como un corte del SRI.
      if (outcome === "issuer") {
        const issuer = received.messages.find((m) => ISSUER_ERRORS.has(m.identificador));
        await record(
          id,
          {
            service: "recepcion",
            outcome: "DEVUELTA (emisor)",
            transient: true,
            messages: received.messages,
          },
          stamp
        );
        return { id, status: inv.status, message: issuer?.mensaje, cut: true };
      }
      if (outcome === "returned") {
        await record(
          id,
          {
            service: "recepcion",
            outcome: "DEVUELTA",
            status: "devuelta",
            messages: received.messages,
          },
          stamp
        );
        return { id, status: "devuelta", message: received.messages[0]?.mensaje };
      }
      await record(
        id,
        {
          service: "recepcion",
          outcome: received.state,
          status: "recibida",
          messages: received.messages,
        },
        stamp
      );
    } catch (e) {
      // Un corte o el tiempo límite (SRI_TIMEOUT_MS): vuelve a la cola con
      // espera creciente y la reserva libre.
      await record(
        id,
        {
          service: "recepcion",
          outcome: cutOutcome(e),
          transient: true,
        },
        stamp
      );
      return {
        id,
        status: "firmada",
        message: "El SRI no respondió: queda en la cola.",
        cut: true,
      };
    }
  }

  // 3) Autorización.
  try {
    const auth = await requestAuthorization(inv.access_key, base, fetch);
    if (auth.state === "EN PROCESO") {
      // Vuelve a la cola (la base deja el próximo intento) y se libera la reserva.
      await record(
        id,
        {
          service: "autorizacion",
          outcome: "EN PROCESO",
          status: "recibida",
          release: true,
        },
        stamp
      );
      return { id, status: "recibida", message: "En proceso: se vuelve a consultar." };
    }
    if (auth.state === "NO AUTORIZADO") {
      await record(
        id,
        {
          service: "autorizacion",
          outcome: "NO AUTORIZADO",
          status: "no_autorizada",
          messages: auth.messages,
        },
        stamp
      );
      return { id, status: "no_autorizada", message: auth.messages[0]?.mensaje };
    }
    const xmlPath = `${inv.environment}/${inv.access_key}.xml`;
    const authorizedXml = auth.xml ?? signed;
    await admin.storage
      .from(BUCKET)
      .upload(xmlPath, new Blob([authorizedXml], { type: "application/xml" }), {
        upsert: true,
        contentType: "application/xml",
      });
    await record(
      id,
      {
        service: "autorizacion",
        outcome: "AUTORIZADO",
        status: "autorizada",
        messages: auth.messages,
        authorization_number: auth.number ?? inv.access_key,
        authorized_at: auth.date,
        xml_path: xmlPath,
      },
      stamp
    );
    // Ya autorizada: si el RIDE o el correo fallan, no es un corte del SRI ni
    // para la tanda (antes caía en el catch de abajo); queda anotado y se
    // puede reenviar.
    let note: string | undefined;
    try {
      note = await deliver(
        {
          ...inv,
          authorization_number: auth.number ?? inv.access_key,
          authorized_at: auth.date,
        },
        authorizedXml,
        stamp
      );
    } catch {
      note = "No se pudo armar el RIDE o mandar el correo: usa «Reenviar».";
      await record(id, { service: "correo", outcome: note, email_note: note }, stamp);
    }
    return { id, status: "autorizada", message: note };
  } catch (e) {
    await record(
      id,
      {
        service: "autorizacion",
        outcome: cutOutcome(e),
        status: "recibida",
        transient: true,
      },
      stamp
    );
    return {
      id,
      status: "recibida",
      message: "El SRI no respondió: queda en la cola.",
      cut: true,
    };
  }
}

/** Cómo terminó una corrida: lo hecho, si se paró por un corte y si la base no pudo reservar. */
type Run = { results: Step[]; stalled: boolean; failed: boolean };

/** Lo que reserva cada vuelta: la factura y con qué contexto va, «skip» (nada esta vez) o «done». */
type NextClaim = { id: string; ctx: SendContext } | "skip" | "done";

/**
 * El bucle de toda corrida: reserva una factura por vuelta (`next`), la
 * procesa y sigue mientras quepa en el tope y en el tiempo y no haya un
 * corte (keepGoing de queue.ts). `next` devuelve null si la base falló.
 */
async function runClaimed(
  next: () => Promise<NextClaim | null>,
  max: number,
  budgetMs: number
): Promise<Run> {
  const started = Date.now();
  const results: Step[] = [];
  const cache: SigningCache = new Map();
  let cut = false;
  while (
    keepGoing({
      done: results.length,
      max,
      elapsedMs: Date.now() - started,
      budgetMs,
      cut,
    })
  ) {
    const got = await next();
    if (got === null) return { results, stalled: cut, failed: true };
    if (got === "done") break;
    if (got === "skip") continue;
    const step = await processInvoice(got.id, got.ctx, false, cache);
    results.push(step);
    cut = step.cut === true;
  }
  return { results, stalled: cut, failed: false };
}

/**
 * Una tanda de la cola: primero las facturas que despertaron la corrida (el
 * cobro, con su origen «cobro»), después lo que toca enviar ahora y nadie
 * más tiene reservado (como la cola de respaldo).
 */
async function processQueue(ctx: SendContext, first: readonly string[] = []) {
  const own = [...first];
  const fill: SendContext = { ...ctx, trigger: fillTrigger(ctx.trigger) };
  const run = await runClaimed(
    async () => {
      const id = own.shift();
      const got = await claim(1, id ? [id] : null, false);
      if (got === null) return null;
      if (got.length === 0) return id ? "skip" : "done";
      return { id: got[0], ctx: id ? ctx : fill };
    },
    QUEUE_BATCH,
    QUEUE_BUDGET_MS
  );
  if (run.failed) return { ok: false, error: "server_error", message: CLAIM_FAILED };
  return {
    ok: true,
    processed: run.results.length,
    stalled: run.stalled,
    results: run.results,
  };
}

/**
 * «Enviar todo lo pendiente» (lo pide una persona): las que la base listó
 * (primero las que se pueden enviar ahora), de una en una y sin esperar su
 * próximo intento, hasta unos 25 segundos y una tanda (`QUEUE_BATCH`, por el
 * tope de CPU; quien llama repite mientras quede algo). Cada factura va una sola vez por
 * llamada; lo que no alcanzó nunca se reservó, así otra llamada (o el reloj)
 * la toma enseguida. Un corte para todo (`stalled`): sin SRI o sin firma, las
 * demás fallarían igual. `remaining` = cuántas se pueden enviar ahora al
 * terminar (lo que acaba de fallar espera su próximo intento y no cuenta).
 */
async function sendPending(
  ids: string[],
  ctx: SendContext,
  queueStatus: () => Promise<QueueAllowed | null>
) {
  const left = [...ids];
  const run = await runClaimed(
    async () => {
      const id = left.shift();
      if (!id) return "done";
      const got = await claim(1, [id], true);
      if (got === null) return null;
      return got.includes(id) ? { id, ctx } : "skip";
    },
    Math.min(ids.length, QUEUE_BATCH),
    SEND_PENDING_BUDGET_MS
  );
  if (run.failed) return { ok: false, error: "server_error", message: CLAIM_FAILED };
  const after = await queueStatus();
  return {
    ok: true,
    processed: run.results.length,
    remaining: after?.due ?? null,
    stalled: run.stalled,
    results: run.results,
  };
}

/** Lo que responde sri_send_authorize. */
type SendAllowed = { ok: boolean; error?: string; message?: string; actor?: string };
/**
 * Lo que responde sri_queue_authorize: cuántas faltan (`pending`), cuántas
 * se pueden enviar ahora (`due`) y las libres, primero las que no esperan.
 */
type QueueAllowed = SendAllowed & { pending?: number; due?: number; ids?: string[] };

/** Si la base no dijo nada: nunca se envía. */
const FORBIDDEN = {
  ok: false,
  error: "forbidden",
  message: "No se pudo confirmar que puedas enviar facturas al SRI.",
};

/** El resultado de una corrida; si la base no pudo reservar, 500. */
const replyRun = (body: { ok: boolean }) => reply(body, body.ok ? 200 : 500);

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return fail("invalid_input", "Usa POST.", 405);
  let body: {
    action?: unknown;
    invoice_id?: unknown;
    origin?: unknown;
    invoice_ids?: unknown;
  };
  try {
    body = await req.json();
  } catch {
    return fail("invalid_input", "La petición no es válida.", 400);
  }

  // El despertador (jobs_dispatch del reloj o sri_dispatch_now del cobro,
  // por pg_net): token de Vault, comparado en la base. Solo procesa la cola.
  const token = req.headers.get("x-dispatch-token");
  if (token) {
    const ok = await admin.rpc("jobs_token_ok", { p_token: token });
    if (ok.data !== true) return fail("forbidden", "Token no válido.", 401);
    if (body.action !== "process_queue")
      return fail("invalid_input", "Acción no válida.", 400);
    return replyRun(
      await processQueue(
        { trigger: dispatchTrigger(body.origin), actor: null },
        dispatchIds(body.invoice_ids)
      )
    );
  }

  // Una persona, con su JWT: la base decide si puede enviar.
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return fail("forbidden", "Inicia sesión.", 401);
  const asCaller = createClient(URL, ANON_KEY, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  if (body.action === "send" || body.action === "resend") {
    const invoiceId = typeof body.invoice_id === "string" ? body.invoice_id : null;
    if (!invoiceId) return fail("invalid_input", "Falta la factura.", 400);
    const { data, error } = await asCaller.rpc("sri_send_authorize", {
      p_invoice: invoiceId,
    });
    if (error?.code === "42501") return fail("forbidden", "Inicia sesión.", 401);
    if (error) return fail("server_error", "No se pudo validar la petición.", 500);
    const allowed = data as SendAllowed | null;
    if (body.action === "send") {
      if (!allowed?.ok) return reply(allowed ?? FORBIDDEN);
      // Reservada aquí: si el envío inmediato o el reloj la tienen, no se repite.
      const got = await claim(1, [invoiceId], true);
      if (got === null) return fail("server_error", CLAIM_FAILED, 500);
      if (!got.includes(invoiceId))
        return fail(
          "in_progress",
          "Esa factura se está enviando en este momento: revisa su estado en unos segundos."
        );
      return reply({
        ok: true,
        result: await processInvoice(
          invoiceId,
          { trigger: "manual", actor: allowed.actor ?? null },
          true
        ),
      });
    }
    // Reenviar el correo: una autorizada responde invalid_state (y con el
    // módulo apagado, module_disabled); basta con que pueda enviar y que la
    // factura exista.
    if (!allowed || allowed.error === "forbidden" || allowed.error === "not_found")
      return reply(allowed ?? FORBIDDEN);
    return reply({ ok: true, result: await resend(invoiceId, allowed.actor ?? null) });
  }

  if (body.action === "process_queue" || body.action === "send_pending") {
    const { data, error } = await asCaller.rpc("sri_queue_authorize");
    if (error?.code === "42501") return fail("forbidden", "Inicia sesión.", 401);
    if (error) return fail("server_error", "No se pudo validar la petición.", 500);
    const queue = data as QueueAllowed | null;
    if (!queue?.ok) return reply(queue ?? FORBIDDEN);
    const ctx: SendContext = { trigger: "manual", actor: queue.actor ?? null };
    if (body.action === "process_queue") return replyRun(await processQueue(ctx));
    return replyRun(
      await sendPending(queue.ids ?? [], ctx, async () => {
        const after = await asCaller.rpc("sri_queue_authorize");
        return after.error ? null : (after.data as QueueAllowed | null);
      })
    );
  }

  return fail("invalid_input", "Acción no válida.", 400);
});
