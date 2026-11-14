import { businessError } from "@/lib/errors";
import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { receiptExtensionFor } from "@/lib/receipts-pure";

/**
 * La captura de la transferencia desde el navegador (H13a; 6.4): subirla al
 * bucket `payment-receipts`, encolarla para borrar si no se usó y ligarla a
 * un pedido ya creado. Salió de `lib/services/orders.ts` con 6.4 (regla de
 * tamaño, docs/00). Los componentes y los hooks no tocan `supabase`.
 */
const RECEIPTS_BUCKET = "payment-receipts";
const RECEIPT_CACHE_SECONDS = "3600";

export type UploadReceiptResult =
  | { ok: true; url: string; path: string }
  | { ok: false; reason: "format" | "upload"; error?: unknown };

/** Lo que responde `reserve_receipt_upload`. */
type ReceiptSlot = { ok: boolean; path?: string; message?: string };

/**
 * Sube el comprobante (F-174): primero la base da la ruta y la reserva
 * (`reserve_receipt_upload`, con su tope por conexión; la extensión sale del
 * tipo MIME, no del nombre del archivo) y después se sube ahí: la policy del
 * bucket solo acepta una ruta reservada. Si la base dice que no, su mensaje
 * llega tal cual.
 */
export async function uploadReceipt(file: File): Promise<UploadReceiptResult> {
  if (!receiptExtensionFor(file.type)) return { ok: false, reason: "format" };
  const supabase = await loadBrowserClient();
  const reserved = await supabase.rpc("reserve_receipt_upload", { p_mime: file.type });
  const slot = reserved.data as ReceiptSlot | null;
  if (reserved.error || !slot)
    return { ok: false, reason: "upload", error: reserved.error };
  if (!slot.ok || !slot.path)
    return {
      ok: false,
      reason: "upload",
      error: slot.message ? businessError(slot.message) : undefined,
    };
  const path = slot.path;
  const { error } = await supabase.storage.from(RECEIPTS_BUCKET).upload(path, file, {
    cacheControl: RECEIPT_CACHE_SECONDS,
    upsert: false,
    contentType: file.type,
  });
  if (error) return { ok: false, reason: "upload", error };
  const { data } = supabase.storage.from(RECEIPTS_BUCKET).getPublicUrl(path);
  return { ok: true, url: data.publicUrl, path };
}

/** Un comprobante cuyo pedido fue rechazado se encola para borrarlo (docs/03). */
export async function discardReceipt(path: string): Promise<void> {
  const supabase = await loadBrowserClient();
  await supabase.rpc("discard_receipt", { p_path: path });
}

export type AttachReceiptResult =
  { ok: true; duplicate?: boolean } | { ok: false; error: string; message: string };

/**
 * 6.4 (B6.1): liga la captura subida después (`attach_order_receipt`). La
 * llave es el id del pedido, como en el seguimiento; en la cuenta de una
 * reserva la captura es la del anticipo. Devuelve el error de red aparte del
 * rechazo de negocio (regla 5).
 */
export async function attachOrderReceipt(
  orderId: string,
  receiptUrl: string
): Promise<{ result: AttachReceiptResult | null; error: unknown }> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("attach_order_receipt", {
    p: { order_id: orderId, receipt_url: receiptUrl },
  });
  return { result: (data as AttachReceiptResult | null) ?? null, error };
}
