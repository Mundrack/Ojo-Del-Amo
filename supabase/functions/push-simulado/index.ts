// Edge Function `push-simulado` (6.9): el servicio de push de la pila local
// y la CI. Hace lo que hacen FCM, Mozilla o Apple con un aviso: comprueba la
// firma VAPID (para su origen y vigente) y, como el navegador, descifra el
// cuerpo con las claves que la prueba puso en la dirección:
//   POST /push-simulado/<d>.<p256dh>.<auth>?b=<sha256 del texto esperado>
// Responde 201 solo si la firma vale, el cuerpo se descifra en un aviso con
// título, texto y pedido, y (con `b`) el texto es el esperado; si no, 400 con
// el porqué. Así `verify:schema` prueba la cadena entera sin red. Fuera de la
// pila local responde 404.
import { b64url, decryptPayload, verifyVapid } from "../_shared/webpush.ts";

const URL = Deno.env.get("SUPABASE_URL") ?? "";
/** Solo existe en la pila local (puerta `kong`). */
const LOCAL = (() => {
  try {
    return new globalThis.URL(URL).hostname === "kong";
  } catch {
    return false;
  }
})();
/** El origen con que la Edge Function `push-order` llega hasta aquí. */
const AUDIENCE = "http://kong:8000";
const HTTP_CREATED = 201;
const HTTP_BAD = 400;

const answer = (status: number, reason: string) =>
  new Response(JSON.stringify({ reason }), {
    status,
    headers: { "Content-Type": "application/json" },
  });

async function sha256(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return b64url.encode(new Uint8Array(digest));
}

Deno.serve(async (req) => {
  if (!LOCAL) return new Response("Not found", { status: 404 });
  if (req.method !== "POST") return answer(405, "Usa POST.");
  const url = new globalThis.URL(req.url);
  const [d, p256dh, auth] = (url.pathname.split("/").pop() ?? "").split(".");
  if (!d || !p256dh || !auth) return answer(HTTP_BAD, "Faltan las claves de prueba.");
  if (req.headers.get("Content-Encoding") !== "aes128gcm" || !req.headers.get("TTL"))
    return answer(HTTP_BAD, "Faltan Content-Encoding aes128gcm o TTL.");
  const signedBy = await verifyVapid(req.headers.get("Authorization") ?? "", AUDIENCE);
  if (!signedBy) return answer(HTTP_BAD, "La firma VAPID no vale.");
  let payload: { title?: unknown; body?: unknown; url?: unknown; tag?: unknown };
  try {
    const plain = await decryptPayload(new Uint8Array(await req.arrayBuffer()), {
      privateKey: d,
      p256dh,
      auth,
    });
    payload = JSON.parse(new TextDecoder().decode(plain));
  } catch (e) {
    return answer(
      HTTP_BAD,
      `No se pudo descifrar: ${e instanceof Error ? e.message : e}`
    );
  }
  if (
    typeof payload.title !== "string" ||
    typeof payload.body !== "string" ||
    typeof payload.url !== "string" ||
    !payload.url.startsWith("/pedido/")
  )
    return answer(HTTP_BAD, "El aviso no tiene título, texto y pedido.");
  const expected = url.searchParams.get("b");
  if (expected && (await sha256(payload.body)) !== expected)
    return answer(HTTP_BAD, "El texto no es el esperado.");
  return answer(HTTP_CREATED, "Entregado.");
});
