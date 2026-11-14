import { loadBrowserClient } from "@/lib/supabase/lazy-client";

/**
 * Los archivos de una factura (H27): el XML y el RIDE viven en el bucket
 * privado `invoices` y se abren con un enlace firmado y de vida corta. La base
 * decide quién puede (RLS del bucket y de `electronic_invoices`): el cliente
 * sus comprobantes y el panel los del negocio. Está aparte de
 * `lib/services/sri.ts` para que Mis pedidos (web pública) no cargue lo del
 * panel (la reautenticación fuerte y su cliente aislado; W6, D107).
 */
const SIGNED_URL_SECONDS = 120;

/** Enlace firmado y de vida corta al XML o al RIDE (bucket privado). */
export async function invoiceFileUrl(path: string): Promise<string | null> {
  const supabase = await loadBrowserClient();
  const { data } = await supabase.storage
    .from("invoices")
    .createSignedUrl(path, SIGNED_URL_SECONDS);
  return data?.signedUrl ?? null;
}
