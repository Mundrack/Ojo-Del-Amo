// SRI simulado (H26): SOLO para la pila local y la CI, donde la puerta es
// `kong`. En cualquier otro lugar responde 404 y no hace nada. Imita los
// servicios offline de recepción y autorización para probar el flujo sin
// tocar el SRI:
//   · un comprador con «SRI CAIDO» en el nombre: el primer intento de esa
//     factura responde 503 (el SRI caído) y los siguientes, normal;
//   · un comprador con «SRI DEVUELVE»: DEVUELTA con el error 35;
//   · el resto: RECIBIDA y después AUTORIZADO, con el XML firmado.
import { createClient } from "jsr:@supabase/supabase-js@2.117.3";

const URL = Deno.env.get("SUPABASE_URL") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const LOCAL = (() => {
  try {
    return new globalThis.URL(URL).hostname === "kong";
  } catch {
    return false;
  }
})();
const admin = createClient(URL, SERVICE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
});

const soap = (inner: string) =>
  new Response(
    `<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/"><soap:Body>${inner}</soap:Body></soap:Envelope>`,
    { headers: { "Content-Type": "text/xml; charset=utf-8" } }
  );

const between = (text: string, name: string) =>
  text.match(new RegExp(`<${name}>([\\s\\S]*?)</${name}>`))?.[1] ?? null;

function decode(base64: string): string {
  const binary = atob(base64);
  return new TextDecoder().decode(Uint8Array.from(binary, (c) => c.charCodeAt(0)));
}

Deno.serve(async (req) => {
  if (!LOCAL) return new Response("Not found", { status: 404 });
  const path = new globalThis.URL(req.url).pathname;
  const text = await req.text();

  if (path.endsWith("/RecepcionComprobantesOffline")) {
    const xml = decode(between(text, "xml") ?? "");
    const key = between(xml, "claveAcceso") ?? "";
    const buyer = between(xml, "razonSocialComprador") ?? "";
    if (buyer.includes("SRI CAIDO")) {
      const { data } = await admin
        .from("electronic_invoices")
        .select("attempts")
        .eq("access_key", key)
        .maybeSingle();
      // Firmar ya cuenta un intento: el primero que llega a recepción es el 2.
      if ((data?.attempts ?? 0) <= 1)
        return new Response("Service Unavailable", { status: 503 });
    }
    if (buyer.includes("SRI DEVUELVE")) {
      return soap(
        `<ns2:validarComprobanteResponse xmlns:ns2="http://ec.gob.sri.ws.recepcion"><RespuestaRecepcionComprobante>` +
          `<estado>DEVUELTA</estado><comprobantes><comprobante><claveAcceso>${key}</claveAcceso><mensajes><mensaje>` +
          `<identificador>35</identificador><mensaje>ARCHIVO NO CUMPLE ESTRUCTURA XML</mensaje>` +
          `<informacionAdicional>Simulado</informacionAdicional><tipo>ERROR</tipo></mensaje></mensajes>` +
          `</comprobante></comprobantes></RespuestaRecepcionComprobante></ns2:validarComprobanteResponse>`
      );
    }
    return soap(
      `<ns2:validarComprobanteResponse xmlns:ns2="http://ec.gob.sri.ws.recepcion"><RespuestaRecepcionComprobante>` +
        `<estado>RECIBIDA</estado><comprobantes/></RespuestaRecepcionComprobante></ns2:validarComprobanteResponse>`
    );
  }

  if (path.endsWith("/AutorizacionComprobantesOffline")) {
    const key = between(text, "claveAccesoComprobante") ?? "";
    const env = key.charAt(23) || "1";
    const file = await admin.storage
      .from("invoices")
      .download(`${env}/${key}-firmado.xml`);
    const signed = file.data ? await file.data.text() : "";
    return soap(
      `<ns2:autorizacionComprobanteResponse xmlns:ns2="http://ec.gob.sri.ws.autorizacion"><RespuestaAutorizacionComprobante>` +
        `<claveAccesoConsultada>${key}</claveAccesoConsultada><numeroComprobantes>1</numeroComprobantes><autorizaciones>` +
        `<autorizacion><estado>AUTORIZADO</estado><numeroAutorizacion>${key}</numeroAutorizacion>` +
        `<fechaAutorizacion>${new Date().toISOString()}</fechaAutorizacion><ambiente>PRUEBAS</ambiente>` +
        `<comprobante><![CDATA[${signed}]]></comprobante><mensajes/></autorizacion></autorizaciones>` +
        `</RespuestaAutorizacionComprobante></ns2:autorizacionComprobanteResponse>`
    );
  }
  return new Response("Not found", { status: 404 });
});
