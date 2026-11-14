/**
 * Correo de la factura (H27, docs/22 §2.8): el XML autorizado y el RIDE,
 * juntos; sin los dos no cuenta como entregado. Sale por lo que el dueño
 * configuró en Integraciones:
 *   · su correo propio por SMTP (puerto 465; Supabase no deja salir por el
 *     25 ni el 587), con el envío que llega por parámetro;
 *   · un dominio propio por la API HTTP de Resend (DR25).
 * Mientras no haya nada configurado:
 *   · en la pila local y la CI va a Mailpit (su API de envío);
 *   · en producción no se envía y queda anotado «sin proveedor».
 * Puro salvo `fetch` y el envío SMTP, que llegan por parámetro.
 */
import type { FetchLike } from "./soap.ts";

/**
 * Tiempo límite del correo por HTTP (Mailpit o Resend; el SMTP trae los
 * suyos en _shared/smtp.ts). Revisión de 3.1: un proveedor colgado ya no
 * frena la cola, y su error ya no sale de aquí (antes llegaba al paso de la
 * autorización y se anotaba como un corte del SRI).
 */
export const EMAIL_TIMEOUT_MS = 20_000;

export interface InvoiceEmail {
  to: string;
  /**
   * D77: la copia oculta al correo del restaurante (Configuración →
   * Facturación), si la hay. Viaja en el mismo envío que la del comprador.
   */
  bcc?: string | null;
  from: string;
  fromName: string;
  subject: string;
  text: string;
  xml: { filename: string; base64: string };
  pdf: { filename: string; base64: string };
}

/** Ambiente de pruebas del SRI (sin validez tributaria). */
const TEST_ENVIRONMENT = 1;

/**
 * El asunto y el texto del correo de un comprobante (F-171). En el ambiente
 * de pruebas dicen que es de prueba y que no tiene validez tributaria: antes
 * decían «autorizada por el SRI» también a un comprador real.
 */
export function invoiceEmailText(c: {
  name: string;
  number: string;
  issuerName: string;
  accessKey: string;
  environment: number;
}): { subject: string; text: string } {
  const test = c.environment === TEST_ENVIRONMENT;
  return {
    subject: `${test ? "[PRUEBA] " : ""}${c.name} ${c.number} de ${c.issuerName}`,
    text: [
      ...(test
        ? [
            "Este comprobante es de PRUEBA (ambiente de pruebas del SRI): no tiene validez tributaria.",
          ]
        : []),
      test
        ? `Adjuntamos su ${c.name.toLowerCase()} electrónica ${c.number}, autorizada en el ambiente de pruebas del SRI.`
        : `Adjuntamos su ${c.name.toLowerCase()} electrónica ${c.number}, autorizada por el SRI.`,
      `Clave de acceso: ${c.accessKey}`,
      "Conserve el XML: es el comprobante válido; el PDF es su representación impresa.",
    ].join("\n"),
  };
}

export type EmailTransport =
  | { kind: "mailpit"; url: string }
  | { kind: "resend"; apiKey: string }
  | { kind: "smtp"; send: (mail: InvoiceEmail) => Promise<void> }
  | { kind: "none" };

/** El transporte según el entorno: Resend si hay clave, Mailpit en local. */
export function emailTransport(env: {
  resendKey?: string | null;
  local: boolean;
}): EmailTransport {
  if (env.resendKey) return { kind: "resend", apiKey: env.resendKey };
  if (env.local) return { kind: "mailpit", url: "http://inbucket:8025/api/v1/send" };
  return { kind: "none" };
}

/** Lo que el analizador de direcciones del proveedor podría leer aparte. */
const SAFE_RECIPIENT =
  /^[^@\s<>"(),;:[\]\\]+@[^@\s<>"(),;:[\]\\]+\.[^@\s<>"(),;:[\]\\]+$/;
const MAX_EMAIL_LENGTH = 254;

/**
 * F-175: el correo del comprador sale solo si es una dirección simple: sin
 * espacios ni `< > " ( ) , ; : [ ] \`, que el proveedor podría leer como un
 * nombre o un segundo destinatario. La base ya exige una sola @ y nada de
 * espacios.
 */
export function isSafeRecipient(to: string): boolean {
  return to.length <= MAX_EMAIL_LENGTH && SAFE_RECIPIENT.test(to);
}

/**
 * Envía el correo; devuelve si salió y, si no, por qué. Con la copia oculta
 * al restaurante (D77), `copied` dice que fue con ella: Mailpit la recibe
 * como `Bcc` (una lista de direcciones: con objetos responde HTTP 400),
 * Resend como `bcc` y el SMTP en el mensaje. Una copia que no es una
 * dirección simple se descarta y el correo del comprador sale igual (F-175).
 * Sin copia, el cuerpo es el de siempre.
 */
export async function sendInvoiceEmail(
  mail: InvoiceEmail,
  transport: EmailTransport,
  fetchImpl: FetchLike,
  timeoutMs = EMAIL_TIMEOUT_MS
): Promise<{ sent: boolean; reason?: string; copied?: boolean }> {
  if (transport.kind === "none")
    return { sent: false, reason: "sin proveedor de correo (DR25)" };
  if (!isSafeRecipient(mail.to))
    return { sent: false, reason: "el correo del comprador no es una dirección simple" };
  const bcc = mail.bcc && isSafeRecipient(mail.bcc) ? mail.bcc : null;
  const copied = bcc ? { copied: true } : {};
  if (transport.kind === "smtp") {
    try {
      await transport.send({ ...mail, bcc });
      return { sent: true, ...copied };
    } catch (e) {
      const code = (e as { code?: string }).code;
      return { sent: false, reason: `el correo no salió${code ? ` (${code})` : ""}` };
    }
  }
  const signal = AbortSignal.timeout(timeoutMs);
  let res: Response;
  try {
    res = await (transport.kind === "mailpit"
      ? fetchImpl(transport.url, {
          method: "POST",
          signal,
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            From: { Email: mail.from, Name: mail.fromName },
            To: [{ Email: mail.to }],
            ...(bcc ? { Bcc: [bcc] } : {}),
            Subject: mail.subject,
            Text: mail.text,
            Attachments: [
              {
                Filename: mail.xml.filename,
                Content: mail.xml.base64,
                ContentType: "application/xml",
              },
              {
                Filename: mail.pdf.filename,
                Content: mail.pdf.base64,
                ContentType: "application/pdf",
              },
            ],
          }),
        })
      : fetchImpl("https://api.resend.com/emails", {
          method: "POST",
          signal,
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${transport.apiKey}`,
          },
          body: JSON.stringify({
            from: `${mail.fromName} <${mail.from}>`,
            to: [mail.to],
            ...(bcc ? { bcc: [bcc] } : {}),
            subject: mail.subject,
            text: mail.text,
            attachments: [
              { filename: mail.xml.filename, content: mail.xml.base64 },
              { filename: mail.pdf.filename, content: mail.pdf.base64 },
            ],
          }),
        }));
  } catch {
    return { sent: false, reason: "el proveedor de correo no respondió" };
  }
  return res.ok
    ? { sent: true, ...copied }
    : { sent: false, reason: `el proveedor respondió HTTP ${res.status}` };
}

/** Bytes a base64 (Deno y Node). */
export function bytesToBase64(bytes: Uint8Array): string {
  let binary = "";
  const CHUNK = 0x8000;
  for (let i = 0; i < bytes.length; i += CHUNK) {
    binary += String.fromCharCode(...bytes.subarray(i, i + CHUNK));
  }
  return btoa(binary);
}
