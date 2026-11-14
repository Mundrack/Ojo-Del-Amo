/**
 * Un correo de texto (sin adjuntos) por lo que el dueño configuró en
 * Integraciones: su correo propio por SMTP o un dominio en Resend (DR25).
 * Sin nada configurado: Mailpit en la pila local y la CI; en producción no
 * sale y se dice por qué. Lo usan los recordatorios del calendario (G14a).
 *
 * Sale un mensaje por destinatario con cualquier proveedor: nadie ve el
 * correo de los demás (D37), y se cuenta cuántos salieron para no repetir
 * el aviso a quien ya lo recibió.
 */
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2.117.3";
import { sendSmtp, smtpTransport } from "./smtp.ts";

export interface TextMail {
  to: string[];
  subject: string;
  text: string;
  fromName: string;
}

/** Cuántos salieron, cuántos no y el motivo de la última falla (nunca la clave). */
export interface MailResult {
  sent: number;
  failed: number;
  reason?: string;
}

const MAILPIT_URL = "http://inbucket:8025/api/v1/send";
/** El envío por lotes de Resend: un mensaje por persona en una sola llamada. */
const RESEND_BATCH_URL = "https://api.resend.com/emails/batch";
const LOCAL_SENDER = "avisos@localhost";

type Stored = {
  value?: string;
  config?: { mode?: string; sender?: string; host?: string; port?: number };
} | null;

/** Manda a cada persona por separado y cuenta. */
async function oneByOne(
  to: string[],
  send: (address: string) => Promise<string | null>
): Promise<MailResult> {
  let sent = 0;
  let reason: string | undefined;
  for (const address of to) {
    try {
      const failure = await send(address);
      if (failure) reason = failure;
      else sent += 1;
    } catch (e) {
      const code = (e as { code?: string }).code;
      reason = `el correo no salió${code ? ` (${code})` : ""}`;
    }
  }
  return { sent, failed: to.length - sent, reason };
}

/** Envía el correo, uno por destinatario. */
export async function sendTextMail(
  admin: SupabaseClient,
  mail: TextMail,
  local: boolean
): Promise<MailResult> {
  const found = await admin.rpc("integration_for", { p_provider: "email" });
  const stored = found.data as Stored;
  const config = stored?.config ?? {};
  const from = config.sender;
  if (stored?.value && config.mode === "smtp") {
    const smtp = smtpTransport(
      { host: config.host ?? "", port: Number(config.port), sender: from ?? "" },
      stored.value,
      local
    );
    return oneByOne(mail.to, async (to) => {
      await sendSmtp(smtp, { ...mail, from: from ?? "", to, attachments: [] });
      return null;
    });
  }
  if (stored?.value && config.mode === "resend") {
    // Resend no acepta un remitente inventado: el del negocio, o no sale.
    if (!from)
      return {
        sent: 0,
        failed: mail.to.length,
        reason: "falta el remitente en Integraciones → Correo",
      };
    try {
      const res = await fetch(RESEND_BATCH_URL, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${stored.value}`,
        },
        body: JSON.stringify(
          mail.to.map((to) => ({
            from: `${mail.fromName} <${from}>`,
            to: [to],
            subject: mail.subject,
            text: mail.text,
          }))
        ),
      });
      return res.ok
        ? { sent: mail.to.length, failed: 0 }
        : { sent: 0, failed: mail.to.length, reason: `HTTP ${res.status}` };
    } catch {
      return { sent: 0, failed: mail.to.length, reason: "el correo no salió" };
    }
  }
  if (local) {
    return oneByOne(mail.to, async (to) => {
      const res = await fetch(MAILPIT_URL, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          From: { Email: from ?? LOCAL_SENDER, Name: mail.fromName },
          To: [{ Email: to }],
          Subject: mail.subject,
          Text: mail.text,
        }),
      });
      return res.ok ? null : `HTTP ${res.status}`;
    });
  }
  return {
    sent: 0,
    failed: mail.to.length,
    reason: "sin proveedor de correo (Integraciones → Correo, DR25)",
  };
}
