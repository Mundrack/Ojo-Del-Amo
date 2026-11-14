import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { Json } from "@/lib/database.types";
import type { ServiceResult } from "@/lib/services/settings";
import {
  strongRpc,
  withStrongAuth,
  type StrongCredentials,
} from "@/lib/services/strong-auth";
import type { RpcResult } from "@/lib/types";

/**
 * Configuración → Facturación (H25): cada cambio es una RPC del dueño que
 * valida en la base y deja la bitácora `sri.*`. La firma va por la Edge
 * Function `sri-certificate`, la única que la guarda en Vault.
 */
async function call(fn: string, args: Record<string, Json>): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc(fn as "save_sri_issuer", args as never);
  return { result: (data as RpcResult | null) ?? null, error };
}

/**
 * Datos del emisor (la entidad legal principal). Si cambia el catastro
 * turístico o su licencia, la base responde `reauth_required` (2.5, SA-2) y
 * se repite con `saveSriIssuerStrong`.
 */
export const saveSriIssuer = (p: { [key: string]: Json }) =>
  call("save_sri_issuer", { p });
/** Lo mismo con la reautenticación fuerte y el motivo (`reason` dentro de `p`). */
export const saveSriIssuerStrong = (p: { [key: string]: Json }, c: StrongCredentials) =>
  withStrongAuth(c, (client) => strongRpc(client, "save_sri_issuer", { p }));
/** Código y dirección del establecimiento de una sucursal. */
export const saveSriEstablishment = (p: Json) => call("save_sri_establishment", { p });
/**
 * Código del punto de emisión de una caja y sus secuenciales, por ambiente y
 * tipo (D77): los que no vienen no cambian.
 */
export const saveSriEmissionPoint = (p: Json) => call("save_sri_emission_point", { p });
/**
 * D130: lo mismo con la reautenticación fuerte y el motivo (`reason` dentro
 * de `p`): fijar o cambiar el código o un secuencial la pide cuando la
 * cuenta tiene una app autenticadora.
 */
export const saveSriEmissionPointStrong = (
  p: { [key: string]: Json },
  c: StrongCredentials
) => withStrongAuth(c, (client) => strongRpc(client, "save_sri_emission_point", { p }));
/**
 * Un periodo de tarifa (por ejemplo, un decreto del 8 %). Es un valor legal:
 * desde 2.5 la base pide el motivo (`reason` dentro de `p`) y la
 * reautenticación fuerte de los últimos 5 minutos, que se hace antes.
 */
export const saveTaxRatePeriod = (p: { [key: string]: Json }, c: StrongCredentials) =>
  withStrongAuth(c, (client) => strongRpc(client, "save_tax_rate_period", { p }));
/**
 * Emite de nuevo una factura de producción devuelta o no autorizada (F-166):
 * la rechazada queda «reemplazada» y sale otra para el pedido; pide el motivo.
 */
export const reissueInvoice = (id: string, reason: string) =>
  call("reissue_invoice", { p_invoice: id, p_reason: reason });
/** Datos de factura para un pedido del local (H27). */
export const addBillingToOrder = (p: Json) => call("add_billing_to_order", { p });
/**
 * Paso a producción con la lista de control completa (H27). Desde F-164 (S15),
 * con la reautenticación fuerte y el motivo (`reason` dentro de `p`).
 */
export const enableSriProduction = (p: { [key: string]: Json }, c: StrongCredentials) =>
  withStrongAuth(c, (client) => strongRpc(client, "enable_sri_production", { p }));
/**
 * Borra un decreto del 8 % mal cargado (la tarifa general no se borra), con
 * el motivo y la reautenticación fuerte que pide la base desde 2.5.
 */
export const deleteTaxRatePeriod = (id: string, reason: string, c: StrongCredentials) =>
  withStrongAuth(c, (client) =>
    strongRpc(client, "delete_tax_rate_period", { p_id: id, p_reason: reason })
  );
/**
 * Código SRI y categoría de IVA de un plato. Si la categoría cambia, la base
 * responde `reauth_required` (2.5, SA-2) y se repite con `saveMenuItemTaxStrong`.
 */
export const saveMenuItemTax = (p: { [key: string]: Json }) =>
  call("save_menu_item_tax", { p });
/** Lo mismo con la reautenticación fuerte y el motivo (`reason` dentro de `p`). */
export const saveMenuItemTaxStrong = (p: { [key: string]: Json }, c: StrongCredentials) =>
  withStrongAuth(c, (client) => strongRpc(client, "save_menu_item_tax", { p }));
/**
 * Emite el comprobante de ventas cobradas sin comprobante (3.2), con la
 * regla del cobro (`prepare_invoice`); la factura sale al SRI en el acto.
 */
export const prepareUninvoiced = (orderIds: string[]) =>
  call("prepare_uninvoiced", { p: { order_ids: orderIds } });
/** Descarta con motivo una venta cobrada sin comprobante (3.2). */
export const dismissUninvoicedSale = (p: { order_id: string; note: string }) =>
  call("dismiss_uninvoiced_sale", { p });
/** Emite la nota de crédito de una factura autorizada, con su motivo (H27). */
export const issueCreditNote = (
  p: { request_id: string; reason: string } | { invoice_id: string; reason: string }
) => call("issue_credit_note", { p });
/** Descarta una solicitud de nota de crédito abierta (H27). */
export const dismissCreditNoteRequest = (id: string) =>
  call("dismiss_credit_note_request", { p_id: id });
/** Borra una factura del ambiente de pruebas. */
export const deleteTestInvoice = (id: string) =>
  call("delete_test_invoice", { p_id: id });
/** Quita la firma (borra sus secretos de Vault); desde F-164, con la reautenticación fuerte y el motivo. */
export const removeSigningCertificate = (
  legalEntityId: string,
  reason: string,
  c: StrongCredentials
) =>
  withStrongAuth(c, (client) =>
    strongRpc(client, "remove_signing_certificate", {
      p_legal_entity: legalEntityId,
      p_reason: reason,
    })
  );

/** HTTP de la función que no está publicada en este proyecto de Supabase. */
const NOT_FOUND = 404;

/**
 * Envía (o reintenta) una factura al SRI con la Edge Function `sri-invoices`
 * (H26): firma, recepción y autorización. Devuelve el estado que quedó.
 */
export async function sendInvoice(
  id: string,
  action: "send" | "resend" = "send"
): Promise<{
  ok: boolean;
  error?: string;
  message?: string;
  result?: { status: string; message?: string };
}> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.functions.invoke("sri-invoices", {
    body: { action, invoice_id: id },
  });
  if (!error) return data ?? { ok: false, error: "server_error" };
  const response = (error as { context?: Response }).context;
  if (response?.status === NOT_FOUND) return { ok: false, error: "not_deployed" };
  return (await response?.json().catch(() => null)) ?? { ok: false, error: "network" };
}

/** Lo que responde una vuelta de «enviar todo lo pendiente» (3.1). */
export interface SendPendingResult {
  ok: boolean;
  error?: string;
  message?: string;
  processed?: number;
  /** Cuántas se pueden enviar ahora al terminar; null si la base no respondió. */
  remaining?: number | null;
  /** Se paró por un corte (el SRI no respondió o no hay firma vigente). */
  stalled?: boolean;
}

/**
 * Una vuelta de «Confirmar envío al SRI» (3.2): la Edge Function manda lo
 * pendiente, como mucho una tanda (docs/22 §3.8); quien llama repite
 * mientras quede algo.
 */
export async function sendPendingInvoices(): Promise<SendPendingResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.functions.invoke("sri-invoices", {
    body: { action: "send_pending" },
  });
  if (!error) return data ?? { ok: false, error: "server_error" };
  const response = (error as { context?: Response }).context;
  if (response?.status === NOT_FOUND) return { ok: false, error: "not_deployed" };
  return (await response?.json().catch(() => null)) ?? { ok: false, error: "network" };
}

/**
 * Sube la firma .p12 (en base64) y su clave a la Edge Function, que la abre,
 * revisa el vencimiento y la guarda en Vault. Nunca vuelve al navegador.
 */
export async function uploadSigningCertificate(p: {
  legal_entity_id: string;
  p12_base64: string;
  password: string;
}): Promise<{
  ok: boolean;
  error?: string;
  message?: string;
  expires_on?: string;
  ruc_matches?: boolean | null;
}> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.functions.invoke("sri-certificate", { body: p });
  if (!error) return data ?? { ok: false, error: "server_error" };
  const response = (error as { context?: Response }).context;
  if (response?.status === NOT_FOUND) return { ok: false, error: "not_deployed" };
  return (await response?.json().catch(() => null)) ?? { ok: false, error: "network" };
}
