// Edge Function `sri-certificate` (H25, docs/22 §4.3): carga la firma
// electrónica (.p12) del SRI desde el panel. Igual que `staff-accounts`
// (regla S14), la clave secreta de Supabase solo vive aquí:
//   1. sri_certificate_authorize con el JWT de quien llama (solo el dueño);
//   2. se abre el .p12 con su clave y se leen el titular y el vencimiento;
//      si no abre o ya venció, no se guarda nada;
//   3. store_signing_certificate (solo service_role) lo guarda en Vault.
// El archivo y la clave nunca se devuelven ni se registran en ningún log.
import { createClient } from "jsr:@supabase/supabase-js@2.117.3";
import forge from "npm:node-forge@1.4.2";
import { certificateSummary, type CertificateSummary } from "./summary.ts";
import { findSigningPair, type ForgeLike, type SigningPair } from "../_shared/p12.ts";

const URL = Deno.env.get("SUPABASE_URL") ?? "";
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
/** Un .p12 real pesa unos pocos KB; esto deja margen (en base64). */
const MAX_P12_BASE64 = 200_000;

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function reply(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

const fail = (error: string, message: string, status = 200) =>
  reply({ ok: false, error, message }, status);

/** Abre el .p12 y resume su certificado; null si no abre. */
function openP12(base64: string, password: string): CertificateSummary | null {
  try {
    const asn1 = forge.asn1.fromDer(forge.util.decode64(base64));
    const p12 = forge.pkcs12.pkcs12FromAsn1(asn1, false, password);
    const certs = (
      p12.getBags({ bagType: forge.pki.oids.certBag })[forge.pki.oids.certBag] ?? []
    )
      .map((b) => b.cert)
      .filter((c): c is forge.pki.Certificate => !!c);
    const keys = p12.getBags({ bagType: forge.pki.oids.pkcs8ShroudedKeyBag })[
      forge.pki.oids.pkcs8ShroudedKeyBag
    ];
    if (certs.length === 0 || !keys?.length) return null;
    // El resumen sale del certificado con el que se va a firmar (el de la llave que sirve para
    // firmar, _shared/p12.ts); si no se reconoce, del primero que no es de una autoridad.
    let pair: SigningPair = { ok: false, reason: "no_signing_cert" };
    try {
      // Estricto, como la librería que firma; si este archivo solo abre en modo tolerante,
      // queda el criterio de siempre.
      pair = findSigningPair(forge as unknown as ForgeLike, base64, password);
    } catch {
      // sin par reconocible
    }
    const cert = pair.ok
      ? (pair.cert as unknown as forge.pki.Certificate)
      : (certs.find(
          (c) => !(c.getExtension("basicConstraints") as { cA?: boolean } | null)?.cA
        ) ?? certs[0]);
    const der = forge.asn1.toDer(forge.pki.certificateToAsn1(cert)).getBytes();
    return certificateSummary({
      subject: cert.subject.attributes
        .map((a) => `${a.shortName ?? a.name}=${a.value}`)
        .join(", "),
      issuer: cert.issuer.attributes
        .map((a) => `${a.shortName ?? a.name}=${a.value}`)
        .join(", "),
      serialHex: cert.serialNumber,
      notBefore: cert.validity.notBefore,
      notAfter: cert.validity.notAfter,
      fingerprint: forge.md.sha256.create().update(der).digest().toHex(),
      // El RUC puede venir en el titular o en una extensión propia de cada entidad.
      rawText: der,
    });
  } catch {
    return null;
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return fail("invalid_input", "Usa POST.", 405);
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return fail("forbidden", "Inicia sesión.", 401);

  let body: { legal_entity_id?: unknown; p12_base64?: unknown; password?: unknown };
  try {
    body = await req.json();
  } catch {
    return fail("invalid_input", "La petición no es válida.", 400);
  }
  const p12 =
    typeof body.p12_base64 === "string" ? body.p12_base64.replace(/\s/g, "") : "";
  const password = typeof body.password === "string" ? body.password : "";
  if (!p12 || p12.length > MAX_P12_BASE64 || !password) {
    return fail("invalid_input", "Elige el archivo .p12 y escribe su clave.");
  }

  // 1) Solo el dueño, según la base.
  const asCaller = createClient(URL, ANON_KEY, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data, error } = await asCaller.rpc("sri_certificate_authorize", {
    p_legal_entity:
      typeof body.legal_entity_id === "string" ? body.legal_entity_id : null,
  });
  if (error?.code === "42501") return fail("forbidden", "Inicia sesión.", 401);
  if (error) return fail("server_error", "No se pudo validar la petición.", 500);
  const allowed = data as {
    ok: boolean;
    legal_entity_id?: string;
    actor?: string;
    ruc?: string | null;
    error?: string;
    message?: string;
  };
  if (!allowed?.ok) return reply(allowed ?? { ok: false, error: "forbidden" });

  // 2) Abrirlo: si no abre o venció, no se guarda nada.
  const summary = openP12(p12, password);
  if (!summary) {
    return fail(
      "invalid_input",
      "No se pudo abrir la firma: revisa el archivo y la clave."
    );
  }
  if (summary.expiresOn < new Date().toISOString().slice(0, 10)) {
    return fail("invalid_input", `Esa firma venció el ${summary.expiresOn}.`);
  }

  // 3) A Vault, con la clave secreta.
  const admin = createClient(URL, SERVICE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const stored = await admin.rpc("store_signing_certificate", {
    p_legal_entity: allowed.legal_entity_id,
    p_p12_base64: p12,
    p_password: password,
    p_meta: {
      subject: summary.subject,
      issuer: summary.issuer,
      serial: summary.serialDecimal,
      fingerprint: summary.fingerprint,
      valid_from: summary.validFrom,
      expires_on: summary.expiresOn,
      ruc: summary.ruc,
    },
    p_actor: allowed.actor,
  });
  if (stored.error || !stored.data?.ok) {
    return fail("server_error", "No se pudo guardar la firma. No quedó nada guardado.");
  }
  return reply({
    ok: true,
    expires_on: summary.expiresOn,
    subject: summary.subject,
    // Aviso, no bloqueo: algunas entidades no ponen el RUC donde se busca.
    ruc_matches: summary.ruc && allowed.ruc ? summary.ruc === allowed.ruc : null,
  });
});
