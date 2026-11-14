/**
 * Correo por SMTP con el correo propio del dueño (Configuración →
 * Integraciones), por ejemplo Gmail con una contraseña de aplicación.
 * Supabase no deja salir por los puertos 25 ni 587: se usa el 465 (SSL).
 * Si la plataforma tampoco deja salir por ese, «Probar conexión» lo dice
 * al guardar y el dueño puede pasar a un dominio propio (Resend).
 */
// F-175: la 10.2.1 (la 6.9 tenía avisos altos; la API de SMTP es la misma).
import nodemailer from "npm:nodemailer@10.2.1";

export interface SmtpConfig {
  host: string;
  port: number;
  sender: string;
}

/** Un mensaje con adjuntos en base64. */
export interface SmtpMail {
  from: string;
  fromName: string;
  to: string;
  /** D77: una copia oculta (la del restaurante en la factura), si la hay. */
  bcc?: string | null;
  subject: string;
  text: string;
  attachments: { filename: string; base64: string; contentType: string }[];
}

const TIMEOUT_MS = 10_000;

/**
 * El transporte. En la pila local Mailpit (`inbucket:1025`) no pide usuario
 * ni TLS; en cualquier otro servidor se entra con el correo y su clave.
 */
export function smtpTransport(config: SmtpConfig, password: string, local: boolean) {
  const plain = local && config.host === "inbucket";
  return nodemailer.createTransport({
    host: config.host,
    port: config.port,
    secure: config.port === 465,
    auth: plain ? undefined : { user: config.sender, pass: password },
    connectionTimeout: TIMEOUT_MS,
    greetingTimeout: TIMEOUT_MS,
    socketTimeout: TIMEOUT_MS * 2,
  });
}

/** Envía un mensaje; lanza el error del servidor si no sale. */
export async function sendSmtp(
  transport: ReturnType<typeof smtpTransport>,
  mail: SmtpMail
): Promise<void> {
  await transport.sendMail({
    from: { name: mail.fromName, address: mail.from },
    to: mail.to,
    ...(mail.bcc ? { bcc: mail.bcc } : {}),
    subject: mail.subject,
    text: mail.text,
    attachments: mail.attachments.map((a) => ({
      filename: a.filename,
      content: a.base64,
      encoding: "base64",
      contentType: a.contentType,
    })),
  });
}
