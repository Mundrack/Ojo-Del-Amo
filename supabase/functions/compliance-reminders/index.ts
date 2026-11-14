// Edge Function `compliance-reminders` (G14a, docs/21 G14): manda por
// correo lo que vence en 7, 3 o 1 días, una sola vez por umbral y sin datos
// personales (D37). La despierta pg_cron cada mañana (compliance_daily →
// jobs_dispatch, con el token de Vault) solo si hay algo que avisar; el
// dueño también puede llamarla con su sesión.
import { createClient } from "jsr:@supabase/supabase-js@2.117.3";
import { sendTextMail } from "../_shared/text-mail.ts";
import { reminderText, type ReminderItem } from "./text.ts";

const URL = Deno.env.get("SUPABASE_URL") ?? "";
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
/** En la pila local (y la CI) la puerta es `kong`: el correo va a Mailpit. */
const LOCAL = (() => {
  try {
    return new globalThis.URL(URL).hostname === "kong";
  } catch {
    return false;
  }
})();
const MAX_ITEMS = 200;

const reply = (body: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
  });

const admin = createClient(URL, SERVICE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
});

Deno.serve(async (req) => {
  if (req.method !== "POST")
    return reply({ ok: false, error: "invalid_input", message: "Usa POST." }, 405);

  // El token del despertador o la sesión del dueño; nadie más.
  const token = req.headers.get("x-dispatch-token");
  if (token) {
    const ok = await admin.rpc("jobs_token_ok", { p_token: token });
    if (ok.data !== true)
      return reply({ ok: false, error: "forbidden", message: "Token no válido." }, 401);
  } else {
    const auth = req.headers.get("Authorization") ?? "";
    if (!auth.startsWith("Bearer "))
      return reply({ ok: false, error: "forbidden", message: "Inicia sesión." }, 401);
    const asCaller = createClient(URL, ANON_KEY, {
      global: { headers: { Authorization: auth } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data } = await asCaller.rpc("is_admin");
    if (data !== true)
      return reply({ ok: false, error: "forbidden", message: "Solo el dueño." }, 403);
  }

  const due = await admin.rpc("compliance_reminders_due", { p_limit: MAX_ITEMS });
  const data = due.data as {
    business?: string;
    recipients?: string[];
    items?: ReminderItem[];
  } | null;
  const items = data?.items ?? [];
  const recipients = data?.recipients ?? [];
  if (items.length === 0 || recipients.length === 0)
    return reply({ ok: true, sent: 0, items: items.length });

  const business = data?.business || "El negocio";
  const { subject, text } = reminderText(business, items);
  const out = await sendTextMail(
    admin,
    { to: recipients, subject, text, fromName: business },
    LOCAL
  );
  // El resultado queda en la base (la pantalla lo muestra), sin direcciones.
  await admin.rpc("compliance_reminders_record", {
    p: {
      ok: out.sent > 0 && out.failed === 0,
      note:
        out.failed > 0
          ? `Salieron ${out.sent} de ${recipients.length}: ${out.reason ?? "no salió"}.`
          : `Salieron ${out.sent}.`,
    },
  });
  if (out.sent === 0)
    return reply({
      ok: false,
      error: "email",
      message: out.reason ?? "No salió el correo.",
    });
  // Con que haya salido a alguien, el aviso queda mandado: así nadie lo
  // recibe dos veces (ui-2).
  const marked = await admin.rpc("compliance_reminders_mark_sent", { p_items: items });
  return reply({
    ok: true,
    sent: Number(marked.data ?? 0),
    recipients: out.sent,
    failed: out.failed,
  });
});
