import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { supabaseEnv } from "@/lib/env";
import type { Json } from "@/lib/database.types";
import { callRpc, type ServiceResult } from "@/lib/services/rpc";
import type { CustomerHit, CustomerRecord, ExportReply } from "@/lib/customers-pure";

/**
 * Gerencia → Clientes (G06). Cada acción es una RPC que valida en la base
 * el permiso (`customers.view` o `customers.export`) y, para decidir,
 * exportar y entregar, el segundo factor (aal2). El PDF del oficio nunca
 * pasa por la API de la base: la Edge Function `authority-requests` firma
 * la subida y la lectura (60 s) después de que la base diga que sí (el
 * camino de G10).
 */
const NOT_FOUND = 404;
const BUCKET = "authority-requests";

export interface FileReply {
  ok: boolean;
  error?: string;
  message?: string;
  status?: string;
}

async function invoke(body: Record<string, unknown>) {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.functions.invoke(BUCKET, { body });
  if (!error)
    return (data ?? { ok: false, error: "server_error" }) as Record<string, unknown>;
  const response = (error as { context?: unknown }).context;
  if (!(response instanceof Response)) return { ok: false, error: "network" };
  if (response.status === NOT_FOUND) return { ok: false, error: "not_deployed" };
  return (await response.json().catch(() => null)) ?? { ok: false, error: "network" };
}

/** Busca clientes registrados por nombre, correo, teléfono o cédula exacta. */
export async function searchCustomers(
  q: string
): Promise<{ hits: CustomerHit[]; reply: ServiceResult }> {
  const reply = await callRpc("customers_search", { p: { q } });
  const r = reply.result as { ok?: boolean; data?: CustomerHit[] } | null;
  return { hits: r?.ok ? (r.data ?? []) : [], reply };
}

/** Abre la ficha de un cliente: con motivo, deja huella en la bitácora. */
export async function openCustomerRecord(
  id: string,
  reason: string
): Promise<{ record: CustomerRecord | null; reply: ServiceResult }> {
  const reply = await callRpc("customer_record", { p: { id, reason } });
  const r = reply.result as ({ ok?: boolean } & CustomerRecord) | null;
  return { record: r?.ok ? r : null, reply };
}

/** Registra o corrige el oficio de una autoridad (solo mientras está registrado). */
export const saveAuthorityRequest = (p: Json) => callRpc("authority_request_save", { p });
/** Aprueba o rechaza (con MFA); un rechazo lleva su motivo. */
export const decideAuthorityRequest = (p: Json) =>
  callRpc("authority_request_decide", { p });
/** Registra a quién se entregó el archivo y por dónde, con su huella (con MFA). */
export const deliverAuthorityRequest = (p: Json) =>
  callRpc("authority_request_deliver", { p });
/** El dueño libera el oficio revisado a mano (interino hasta DR37). */
export const releaseAuthorityFile = (p: Json) => callRpc("authority_file_release", { p });

/** Genera el archivo (JSON) limitado a los titulares y al periodo pedidos (con MFA). */
export async function exportAuthorityRequest(id: string): Promise<ExportReply> {
  const reply = await callRpc("authority_request_export", { p: { id } });
  if (reply.error) return { ok: false, error: "network" };
  return (
    (reply.result as unknown as ExportReply | null) ?? {
      ok: false,
      error: "server_error",
    }
  );
}

/** Sube el PDF (o la foto) del oficio: prepara, sube a la URL firmada y lo manda a revisar. */
export async function uploadAuthorityFile(id: string, file: File): Promise<FileReply> {
  const prep = await invoke({
    action: "prepare",
    id,
    file_name: file.name,
    mime: file.type,
    size: file.size,
  });
  if (!prep.ok) return prep as unknown as FileReply;
  const supabase = await loadBrowserClient();
  const up = await supabase.storage
    .from(BUCKET)
    .uploadToSignedUrl(String(prep.path), String(prep.token), file, {
      contentType: file.type,
    });
  if (up.error) return { ok: false, error: "storage" };
  return (await invoke({ action: "finalize", id })) as unknown as FileReply;
}

/** Abre el oficio liberado: con motivo, deja huella; la URL dura 60 s. */
export async function openAuthorityFile(
  id: string,
  reason: string
): Promise<{ url: string | null; reply: FileReply }> {
  const r = await invoke({ action: "open", id, reason });
  const url =
    r.ok && r.signed_path ? `${supabaseEnv().url}${String(r.signed_path)}` : null;
  return { url, reply: r as unknown as FileReply };
}
