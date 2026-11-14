// Edge Function `receipt-cleanup` (H26 y H27): la limpieza diaria de
// archivos que SQL no puede borrar de Storage.
//   · H26 (lo pendiente de H08): los comprobantes de pago que esperan en
//     receipt_cleanup_queue (los dejaron delete_my_account y la
//     conservación). El botón de Datos personales sigue existiendo.
//   · H27: las facturas de producción que cumplieron sus 7 años: primero
//     sus archivos (XML y RIDE) y después la fila (purge_invoice).
//   · F-182: los archivos de facturas de prueba que ya no existen.
//   · G10: los documentos del empleado descartados o vencidos (los plazos
//     son parámetros legales de G07), salvo los que tienen retención legal.
//   · G14a: los comprobantes de las obligaciones que se descartaron.
//   · G06: los oficios de autoridad descartados o a medio subir.
//   · B8.6: las imágenes con IA (marketing-media): lo descartado a los 7 días
//     y lo demás a los 90; la fila queda con file_removed_at (R6).
// La despierta pg_cron una vez al día con el token de Vault
// (jobs_dispatch); el dueño también puede llamarla.
import { createClient } from "jsr:@supabase/supabase-js@2.117.3";

const URL = Deno.env.get("SUPABASE_URL") ?? "";
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const BUCKET = "payment-receipts";
const INVOICES = "invoices";
const DOCUMENTS = "employee-documents";
const COMPLIANCE = "compliance-receipts";
const ASSETS = "asset-documents";
const AUTHORITY = "authority-requests";
const MEDIA = "marketing-media";
/** Tandas de Storage (lo mismo que hace el botón del panel). */
const BATCH = 50;
const MAX_PER_RUN = 200;

const reply = (body: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
  });

const admin = createClient(URL, SERVICE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
});

type Removable = { id: string; path: string };

/** Borra de un bucket lo que entrega `listRpc` y lo marca con `markRpc`. */
async function removeListed(bucket: string, listRpc: string, markRpc: string) {
  const res = await admin.rpc(listRpc, { p_limit: MAX_PER_RUN });
  const list = (res.data as Removable[] | null) ?? [];
  let done = 0;
  for (let i = 0; i < list.length; i += BATCH) {
    const batch = list.slice(i, i + BATCH);
    const { error } = await admin.storage.from(bucket).remove(batch.map((d) => d.path));
    if (error) break;
    const marked = await admin.rpc(markRpc, { p_ids: batch.map((d) => d.id) });
    done += Number(marked.data ?? 0);
  }
  return done;
}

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

  const pending = await admin.rpc("receipts_pending", { p_limit: MAX_PER_RUN });
  const queue = (pending.data as { id: number; path: string }[] | null) ?? [];
  let removed = 0;
  for (let i = 0; i < queue.length; i += BATCH) {
    const batch = queue.slice(i, i + BATCH);
    const { error } = await admin.storage.from(BUCKET).remove(batch.map((q) => q.path));
    if (error)
      return reply({
        ok: false,
        error: "storage",
        message: "Storage no respondió.",
        removed,
      });
    const marked = await admin.rpc("receipts_mark_removed", {
      p_ids: batch.map((q) => q.id),
    });
    removed += Number(marked.data ?? 0);
  }
  // Facturas vencidas: sin sus archivos no queda nada que conservar.
  const expired = await admin.rpc("invoices_expired", { p_limit: MAX_PER_RUN });
  let purged = 0;
  for (const inv of (expired.data as { id: string; paths: string[] }[] | null) ?? []) {
    const { error } = await admin.storage.from(INVOICES).remove(inv.paths);
    if (error) break;
    const done = await admin.rpc("purge_invoice", { p_invoice: inv.id });
    if (done.data === true) purged += 1;
  }
  // F-182: los archivos de facturas de prueba que ya no existen (borradas por
  // el dueño o por una prueba): nadie los ve y llevan los datos del comprador.
  const orphans = await admin.rpc("invoice_orphan_files", { p_limit: MAX_PER_RUN });
  const orphanPaths = (orphans.data as string[] | null) ?? [];
  let invoiceOrphans = 0;
  for (let i = 0; i < orphanPaths.length; i += BATCH) {
    const batch = orphanPaths.slice(i, i + BATCH);
    const { error } = await admin.storage.from(INVOICES).remove(batch);
    if (error) break;
    invoiceOrphans += batch.length;
  }
  // G10: documentos del empleado descartados o vencidos.
  const documents = await removeListed(
    DOCUMENTS,
    "employee_documents_to_remove",
    "employee_documents_mark_removed"
  );
  // G14a: comprobantes de las obligaciones descartados.
  const receipts = await removeListed(
    COMPLIANCE,
    "compliance_receipts_to_remove",
    "compliance_receipts_mark_removed"
  );
  // G15b: documentos de los activos descartados o vencidos (7 años tras la deducción).
  const assets = await removeListed(
    ASSETS,
    "asset_documents_to_remove",
    "asset_documents_mark_removed"
  );
  // G06: oficios de autoridad descartados o a medio subir desde hace un día.
  const authority = await removeListed(
    AUTHORITY,
    "authority_files_to_remove",
    "authority_files_mark_removed"
  );
  // B8.6: imágenes con IA descartadas hace 7 días o generadas hace 90.
  const media = await removeListed(MEDIA, "ai_media_to_remove", "ai_media_mark_removed");
  return reply({
    ok: true,
    removed,
    pending: queue.length - removed,
    purged,
    invoiceOrphans,
    documents,
    receipts,
    assets,
    authority,
    media,
  });
});
