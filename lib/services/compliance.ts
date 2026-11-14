import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { supabaseEnv } from "@/lib/env";
import type { Json } from "@/lib/database.types";
import { callRpc } from "@/lib/services/rpc";
import type { GeneratedFileReply } from "@/lib/tax-filings-pure";

/**
 * Declaraciones y calendario (G14a). Cada acción es una RPC que valida en la
 * base el módulo, el permiso, el acuerdo de confidencialidad y los cuatro
 * ojos. El comprobante nunca pasa por la API de la base: la Edge Function
 * `compliance-files` firma la subida y la lectura (60 s) después de que la
 * base diga que sí con la sesión de quien lo pide (el camino de G10).
 */
const NOT_FOUND = 404;
const BUCKET = "compliance-receipts";

export interface ReceiptReply {
  ok: boolean;
  id?: string;
  error?: string;
  message?: string;
}

async function invoke(body: Record<string, unknown>) {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.functions.invoke("compliance-files", { body });
  if (!error)
    return (data ?? { ok: false, error: "server_error" }) as Record<string, unknown>;
  // Solo una respuesta HTTP trae cuerpo; si falló la red (o la función cayó
  // sin CORS), el contexto es el error de fetch (revisión de G14b, critic-7).
  const response = (error as { context?: unknown }).context;
  if (!(response instanceof Response)) return { ok: false, error: "network" };
  if (response.status === NOT_FOUND) return { ok: false, error: "not_deployed" };
  return (await response.json().catch(() => null)) ?? { ok: false, error: "network" };
}

/**
 * G14b: el archivo de una declaración aprobada (el anexo RDEP comprimido o
 * el CSV de Salarios en Línea). Lo arma la Edge Function con los datos
 * congelados; pide un motivo y deja huella.
 */
export async function generateFilingFile(id: string, reason: string) {
  return (await invoke({
    action: "generate",
    id,
    reason,
  })) as unknown as GeneratedFileReply;
}

/** Sube el comprobante de una obligación o de una declaración aprobada. */
export async function uploadComplianceReceipt(
  target: { obligation_id: string } | { filing_id: string },
  file: File
): Promise<ReceiptReply> {
  const prep = await invoke({
    action: "prepare",
    ...target,
    file_name: file.name,
    mime: file.type,
    size: file.size,
  });
  if (!prep.ok) return prep as unknown as ReceiptReply;
  const supabase = await loadBrowserClient();
  const up = await supabase.storage
    .from(BUCKET)
    .uploadToSignedUrl(String(prep.path), String(prep.token), file, {
      contentType: file.type,
    });
  if (up.error) return { ok: false, error: "storage" };
  const done = await invoke({ action: "finalize", id: prep.id });
  return { ...(done as unknown as ReceiptReply), id: String(prep.id) };
}

/** Abre un comprobante liberado: con motivo, deja huella; la URL dura 60 s. */
export async function openComplianceReceipt(
  id: string,
  reason: string
): Promise<{ url: string | null; reply: ReceiptReply }> {
  const r = await invoke({ action: "open", id, reason });
  const url =
    r.ok && r.signed_path ? `${supabaseEnv().url}${String(r.signed_path)}` : null;
  return { url, reply: r as unknown as ReceiptReply };
}

/** «Hecho» con fecha, referencia, nota y comprobante. */
export const markObligationDone = (p: Json) => callRpc("compliance_mark_done", { p });
/** «No aplica» o «reabrir», siempre con motivo. */
export const setObligationStatus = (p: Json) => callRpc("compliance_set_status", { p });
/** Desde cuándo se lleva el calendario y si salen los correos. */
export const saveComplianceSettings = (p: Json) =>
  callRpc("save_compliance_settings", { p });
/** El domicilio tributario de un RUC (feriados locales y Galápagos). */
export const saveComplianceEntity = (p: Json) => callRpc("save_compliance_entity", { p });
/** El dueño corrige la historia del régimen de un RUC (con motivo). */
export const saveEntityTaxHistory = (p: Json) =>
  callRpc("save_entity_tax_history", { p });
/** Calcula (o recalcula en borrador) el 103 o el cuadre del IESS de un periodo. */
export const calculateFiling = (p: Json) => callRpc("compliance_filing_calculate", { p });
/** Revisar, aprobar, presentar, cerrar o devolver una declaración. */
export const advanceFiling = (p: Json) => callRpc("compliance_filing_advance", { p });
/** Una corrección: otra versión de una presentada. */
export const correctFiling = (p: Json) => callRpc("compliance_filing_correct", { p });
/** El dueño libera un comprobante revisado a mano (interino hasta DR37). */
export const releaseComplianceReceipt = (p: Json) =>
  callRpc("compliance_receipt_release", { p });
/** Descarta un comprobante subido por error. */
export const discardComplianceReceipt = (p: Json) =>
  callRpc("compliance_receipt_discard", { p });
/** G14b: el encabezado del CSV de ejemplo de Salarios en Línea (contabilidad). */
export const saveComplianceTemplate = (p: Json) =>
  callRpc("save_compliance_template", { p });
/** G14b: el desglose del SRI-GP y lo de antes del sistema de una persona y un año. */
export const saveEmployeeTaxYear = (p: Json) => callRpc("save_employee_tax_year", { p });

/** G14b: los datos del IR de una persona en un año, para el formulario. */
export async function loadEmployeeTaxYear(
  employeeId: string,
  year: number
): Promise<{
  ok: boolean;
  message?: string;
  data?: Record<string, number | string>;
  /** El año en curso de la ficha: lo de otros empleadores se cambia allá (rdep-2). */
  otherFromFicha?: boolean;
}> {
  const r = await callRpc("employee_tax_year_detail", {
    p: { employee_id: employeeId, year },
  });
  const result = r.result as {
    ok?: boolean;
    message?: string;
    data?: Record<string, number | string>;
    other_from_ficha?: boolean;
  } | null;
  return {
    ok: !r.error && !!result?.ok,
    message: result?.message,
    data: result?.data ?? undefined,
    otherFromFicha: !!result?.other_from_ficha,
  };
}
