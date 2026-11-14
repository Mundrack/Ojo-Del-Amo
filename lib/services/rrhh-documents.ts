import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { supabaseEnv } from "@/lib/env";
import type { Json } from "@/lib/database.types";
import type { ServiceResult } from "@/lib/services/settings";
import type { RpcResult } from "@/lib/types";

/**
 * Documentos del empleado (G10). El archivo nunca pasa por la API de la
 * base: la Edge Function `employee-documents` prepara una subida firmada,
 * revisa el archivo y firma la URL para abrirlo (60 s), siempre después de
 * que la base diga que sí con la sesión de quien lo pide.
 */
const NOT_FOUND = 404;

export interface DocumentReply {
  ok: boolean;
  error?: string;
  message?: string;
  status?: string;
}

async function invoke(body: Record<string, unknown>) {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.functions.invoke("employee-documents", { body });
  if (!error)
    return (data ?? { ok: false, error: "server_error" }) as Record<string, unknown>;
  const response = (error as { context?: Response }).context;
  if (response?.status === NOT_FOUND) return { ok: false, error: "not_deployed" };
  return (await response?.json().catch(() => null)) ?? { ok: false, error: "network" };
}

/** Sube un documento: prepara, sube a la URL firmada y lo manda a revisar. */
export async function uploadEmployeeDocument(
  input: Record<string, unknown> & { file: File }
): Promise<DocumentReply> {
  const { file, ...meta } = input;
  const prep = await invoke({
    action: "prepare",
    ...meta,
    file_name: file.name,
    mime: file.type,
    size: file.size,
  });
  if (!prep.ok) return prep as unknown as DocumentReply;
  const supabase = await loadBrowserClient();
  const up = await supabase.storage
    .from("employee-documents")
    .uploadToSignedUrl(String(prep.path), String(prep.token), file, {
      contentType: file.type,
    });
  if (up.error) return { ok: false, error: "storage" };
  return (await invoke({ action: "finalize", id: prep.id })) as unknown as DocumentReply;
}

/** Abre un documento liberado: con motivo, deja huella; la URL dura 60 s. */
export async function openEmployeeDocument(
  id: string,
  reason: string
): Promise<{ url: string | null; reply: DocumentReply }> {
  const r = await invoke({ action: "open", id, reason });
  const url =
    r.ok && r.signed_path ? `${supabaseEnv().url}${String(r.signed_path)}` : null;
  return { url, reply: r as unknown as DocumentReply };
}

async function call(fn: string, args: Record<string, Json>): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc(
    fn as "employee_document_release",
    args as never
  );
  return { result: (data as RpcResult | null) ?? null, error };
}

/** El dueño libera un documento revisado a mano (interino hasta DR37). */
export const releaseEmployeeDocument = (p: Json) =>
  call("employee_document_release", { p });
/** Retención legal: un reclamo o una inspección suspenden el borrado. */
export const holdEmployeeDocument = (p: Json) => call("employee_document_hold", { p });
/** Descarta un archivo subido por error (no si tiene retención legal). */
export const discardEmployeeDocument = (p: Json) =>
  call("employee_document_discard", { p });
/** Un tipo de documento nuevo del expediente («crear nueva opción»). */
export const saveDocumentType = (p: Json) => call("save_document_type", { p });
