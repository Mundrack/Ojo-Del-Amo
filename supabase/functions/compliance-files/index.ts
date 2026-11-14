// Edge Function `compliance-files` (G14, docs/21 G14):
//   · G14a: sube y abre los comprobantes de las obligaciones y las
//     declaraciones (la planilla pagada del IESS, el 103 presentado, el
//     registro en el SUT…). El mismo camino de G10 (`_shared/private-files.ts`):
//     la base decide con el JWT de quien llama (permiso de nómina, módulos,
//     confidencialidad y motivo) y recién entonces la función firma la subida
//     o la lectura.
//   · G14b: generate {id, reason} arma el archivo de una declaración aprobada
//     (el anexo RDEP comprimido o el CSV de Salarios en Línea) con los datos
//     congelados que entrega la base (`compliance_filing_export`, con motivo
//     y huella), guarda su huella SHA-256 (solo service_role) y lo devuelve
//     para descargarlo.
import { servePrivateFiles } from "../_shared/private-files.ts";
import { generateFilingFile, storedFilingFile, type FilingExport } from "./generate.ts";

/** Bytes a base64 por tramos (un archivo grande no cabe en un solo apply). */
function toBase64(bytes: Uint8Array): string {
  const CHUNK = 0x8000;
  let binary = "";
  for (let i = 0; i < bytes.length; i += CHUNK)
    binary += String.fromCharCode(...bytes.subarray(i, i + CHUNK));
  return btoa(binary);
}

servePrivateFiles({
  bucket: "compliance-receipts",
  noun: "el comprobante",
  rpc: {
    prepare: "compliance_receipt_prepare",
    authorize: "compliance_receipt_finalize_authorize",
    finalize: "compliance_receipt_finalize",
    open: "compliance_receipt_open",
  },
  async extra(action, body, { asCaller, admin, reply, fail }) {
    if (action !== "generate") return null;
    const { data, error } = await asCaller.rpc("compliance_filing_export", {
      p: { id: body.id, reason: body.reason },
    });
    if (error) return fail("server_error", "No se pudo leer la declaración.", 500);
    const exp = data as ({ ok?: boolean } & FilingExport) | null;
    if (!exp?.ok) return reply(exp ?? { ok: false, error: "server_error" });
    // Presentada: el archivo guardado tal cual; si no, se arma y se guarda.
    const presented = typeof exp.stored_content === "string";
    const file = presented ? await storedFilingFile(exp) : await generateFilingFile(exp);
    if (!file.ok) return reply(file);
    if (!presented) {
      const stored = await admin.rpc("compliance_filing_store_file", {
        p_id: exp.id,
        p: { sha256: file.sha256, content: file.content },
      });
      const s = stored.data as { ok?: boolean } | null;
      if (!s?.ok) return reply(s ?? { ok: false, error: "server_error" });
    }
    return reply({
      ok: true,
      name: file.name,
      mime: file.mime,
      sha256: file.sha256,
      base64: toBase64(file.bytes),
    });
  },
});
