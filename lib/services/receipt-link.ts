import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { receiptPathFromUrl } from "@/lib/receipts-pure";

/**
 * Ver un comprobante desde el panel (H14, D17), aparte de
 * `lib/services/orders.ts`: Órdenes lo usa en cada tarjeta y no necesita el
 * resto de los servicios del pedido en su carga inicial (presupuesto de
 * JavaScript de H33, `rendimiento.spec`).
 */
const RECEIPTS_BUCKET = "payment-receipts";
/** Vida de la URL firmada con la que el admin abre un comprobante (H14). */
const SIGNED_URL_SECONDS = 300;

/**
 * URL firmada de vida corta para ver un comprobante: el bucket es privado y
 * solo lo leen el dueño (`receipts_select_admin`) y quien confirma los cobros
 * en la sucursal del pedido o la reserva (`receipts_select_staff`, F-160).
 * Devuelve null si la referencia no tiene la forma esperada o la base la niega.
 */
export async function signedReceiptUrl(
  reference: string | null | undefined
): Promise<string | null> {
  const path = receiptPathFromUrl(reference);
  if (!path) return null;
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.storage
    .from(RECEIPTS_BUCKET)
    .createSignedUrl(path, SIGNED_URL_SECONDS);
  return error ? null : (data?.signedUrl ?? null);
}
