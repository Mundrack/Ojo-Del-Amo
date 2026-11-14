import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import { rowsOrDegraded } from "@/lib/query-result";
import type { RpcResult } from "@/lib/types";

/**
 * Lectura de «Mis pedidos» con cuenta (H31b, solo servidor). Cada persona ve
 * solo lo suyo por RLS. Un fallo de los pedidos nunca se muestra como «sin
 * pedidos» (regla C11).
 */

/** La persona con sesión, o `null` (sin cuenta se muestran los pedidos del dispositivo). */
export async function getSignedInUser() {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  return user;
}

/**
 * Su perfil, con lo que muestra «Mi cuenta». El registro nunca falla, así que
 * una cuenta puede no tener perfil si `handle_new_user` no pudo crearlo: se
 * repara una vez con `ensure_my_profile` y se vuelve a leer (F-238, ARQ-15
 * de docs/11). Si la lectura falla no se repara nada (fallo ≠ vacío, C11).
 * Si la base tampoco puede crearlo (un correo que ya está en otro perfil),
 * queda el `logError` y la página sigue sin «Mi cuenta».
 */
export async function loadMyProfile(userId: string) {
  const supabase = await createClient();
  const query = () =>
    supabase
      .from("profiles")
      .select("id, full_name, email, phone, cedula, role, consent_version, consent_at")
      .eq("id", userId);
  const first = await query().maybeSingle();
  if (first.data || first.error) return first.data;
  const { data, error } = await supabase.rpc("ensure_my_profile");
  const result = (data as RpcResult<{ created: boolean }> | null) ?? null;
  if (error || !result?.ok) {
    logError("mis-pedidos.perfil", error, {
      code: result && !result.ok ? result.error : undefined,
    });
    return null;
  }
  // Next memoriza los GET iguales de un mismo render (dedupe de fetch) y solo
  // deja pasar los que traen su propio `signal`: sin él, esta relectura
  // recibiría la copia de la primera respuesta, todavía sin el perfil.
  const again = await query().abortSignal(new AbortController().signal).maybeSingle();
  return again.data;
}

/**
 * Sus pedidos con sus platos, del más nuevo al más viejo. Desde D76 (F-275,
 * minimización) pide solo lo que «Mis pedidos» muestra, no `*`: el texto va
 * entero en `select` para que `tsc` avise si la página usa una columna que no
 * viene. Las tres últimas de `orders` las pide `ownOrderNeedsReceipt` (la
 * captura que falta); en su tipo son opcionales, así que esas `tsc` no las
 * avisaría.
 */
export async function loadMyOrders(userId: string) {
  const supabase = await createClient();
  const result = await supabase
    .from("orders")
    // H27: con su factura y su nota de crédito, si tiene (RLS: solo las propias).
    .select(
      "id, created_at, order_type, status, payment_status, payment_method, total, address, reservation_at, table_number, not_picked_up_at, payment_receipt_url, receipt_deadline_at, reservation_account_id, items:order_items(id, name, variant_label, quantity, subtotal), invoices:electronic_invoices(doc_type, status, ride_path, establishment_code, emission_point_code, sequential)"
    )
    .eq("customer_id", userId)
    .order("created_at", { ascending: false });
  return rowsOrDegraded("mis-pedidos", result);
}
