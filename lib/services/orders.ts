import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { TrackedOrder } from "@/lib/order-tracking";
import { PRIVACY_VERSION } from "@/lib/legal";
import type {
  CreateOrderResult,
  OrderType,
  PaymentOptions,
  PaymentSettings,
} from "@/lib/types";
import type { CreateOrderItem, CreateOrderPayload } from "@/lib/order-payload-pure";
import { parsePaymentOptions } from "@/lib/payment-options-pure";
import {
  parseBillingRule,
  parseServiceQuote,
  type BillingRule,
  type QuoteLine,
  type ServiceQuote,
} from "@/lib/billing-rule-pure";
import { quoteFromZone, type DeliveryQuote } from "@/lib/delivery-fee-pure";
import {
  DEFAULT_ORDER_SOUNDS,
  parseOrderSounds,
  type OrderSounds,
} from "@/lib/order-sounds-pure";

/**
 * Todas las llamadas a Supabase del flujo de pedido desde el navegador
 * (H06b, H13a): seguimiento, sesión y perfil, datos para transferir,
 * `create_order` y la constancia del consentimiento. La captura de la
 * transferencia (Storage y `attach_order_receipt`) está en `receipts.ts`.
 * Los componentes y los hooks no tocan `supabase` directamente.
 */
export type TrackOrdersResult =
  | { ok: true; orders: TrackedOrder[] }
  | { ok: false; error: "rate_limited" | "load_failed" };

interface TrackOrdersPayload {
  ok?: boolean;
  error?: string;
  orders?: TrackedOrder[];
}

/** Estado y platos de los pedidos dados (`track_orders_v2`); un fallo nunca se confunde con «no existe». */
export async function trackOrders(ids: string[]): Promise<TrackOrdersResult> {
  if (ids.length === 0) return { ok: true, orders: [] };
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("track_orders_v2", { p_ids: ids });
  if (error) return { ok: false, error: "load_failed" };
  const payload = (data ?? null) as TrackOrdersPayload | null;
  if (!payload?.ok) {
    return {
      ok: false,
      error: payload?.error === "rate_limited" ? "rate_limited" : "load_failed",
    };
  }
  return { ok: true, orders: Array.isArray(payload.orders) ? payload.orders : [] };
}

/** 3b: la URL del formulario de PayPhone, o el código de por qué no se pudo. */
export type PayphonePrepared =
  { ok: true; url: string } | { ok: false; error: string; message?: string };

/**
 * 3b: prepara el pago con tarjeta en línea de un pedido de este teléfono
 * (Edge Function `payphone`, con su client_ref) y devuelve la URL del
 * formulario de PayPhone. A PayPhone solo van el monto y un número opaco.
 */
export async function preparePayphone(
  orderId: string,
  clientRef: string,
  lang: string
): Promise<PayphonePrepared> {
  try {
    const supabase = await loadBrowserClient();
    const { data, error } = await supabase.functions.invoke("payphone", {
      body: { action: "prepare", order_id: orderId, client_ref: clientRef, lang },
    });
    const r = data as {
      ok?: boolean;
      url?: string;
      error?: string;
      message?: string;
    } | null;
    if (error || !r?.ok || typeof r.url !== "string")
      return { ok: false, error: r?.error ?? "network", message: r?.message };
    return { ok: true, url: r.url };
  } catch {
    return { ok: false, error: "network" };
  }
}

/**
 * 3b: confirma con PayPhone el pago con que volvió el cliente (`id` y
 * `clientTransactionId`). Devuelve el pedido y, si no se cobró, el código.
 */
export async function confirmPayphone(
  id: number,
  clientTxId: string
): Promise<{ ok: boolean; order_id?: string; error?: string; status?: string }> {
  try {
    const supabase = await loadBrowserClient();
    const { data, error } = await supabase.functions.invoke("payphone", {
      body: { action: "confirm", id, client_tx_id: clientTxId },
    });
    const r = data as {
      ok?: boolean;
      order_id?: string;
      error?: string;
      status?: string;
    } | null;
    if (error || !r) return { ok: false, error: "network" };
    return { ok: r.ok === true, order_id: r.order_id, error: r.error, status: r.status };
  } catch {
    return { ok: false, error: "network" };
  }
}

/**
 * 6.7: los tonos y la voz que eligió el dueño para el seguimiento
 * (`get_order_sounds`); si la base no responde, los de fábrica. El aviso en
 * pantalla nunca depende de esto.
 */
export async function loadOrderSounds(): Promise<OrderSounds> {
  try {
    const supabase = await loadBrowserClient();
    const { data, error } = await supabase.rpc("get_order_sounds");
    return error ? DEFAULT_ORDER_SOUNDS : parseOrderSounds(data);
  } catch {
    return DEFAULT_ORDER_SOUNDS;
  }
}

/**
 * Clave de idempotencia de un pedido (DR42): se genera una vez al abrir el
 * formulario y viaja en `client_ref`; si la red reintenta, el servidor
 * devuelve el mismo pedido sin volver a descontar stock.
 */
export function newClientRef(): string {
  return crypto.randomUUID();
}

/** Lo que el checkout rellena solo si hay sesión. */
export interface SessionProfile {
  userId: string;
  email: string | null;
  fullName: string | null;
  phone: string | null;
  cedula: string | null;
  consentVersion: string | null;
  /** 6.6 (B6.2): cuándo la cuenta aceptó esa versión. */
  consentAt: string | null;
}

/** Perfil de quien tiene sesión en este navegador, o `null`. */
export async function sessionProfile(): Promise<SessionProfile | null> {
  const supabase = await loadBrowserClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return null;
  const { data: profile } = await supabase
    .from("profiles")
    .select("full_name, phone, cedula, consent_version, consent_at")
    .eq("id", user.id)
    .single();
  return {
    userId: user.id,
    email: user.email ?? null,
    fullName: profile?.full_name ?? null,
    phone: profile?.phone ?? null,
    cedula: profile?.cedula ?? null,
    consentVersion: profile?.consent_version ?? null,
    consentAt: profile?.consent_at ?? null,
  };
}

/** Datos para transferir (tabla `payment_settings`, por RPC): null si no hay o falló. */
export async function fetchPaymentSettings(): Promise<PaymentSettings | null> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("get_payment_settings");
  return error ? null : ((data as PaymentSettings | null) ?? null);
}

/**
 * Formas de pago que el dueño encendió para la web (`get_payment_options`,
 * 1.7). null si la base no respondió o la respuesta no tiene la forma
 * esperada: quien llama sigue con las de fábrica y la base decide igual.
 */
export async function fetchPaymentOptions(): Promise<PaymentOptions | null> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("get_payment_options");
  return error ? null : parsePaymentOptions(data);
}

/**
 * Si Facturación está encendida y el tope de consumidor final (3.3), de la
 * misma `get_payment_options`. null si la base no respondió: quien llama no
 * bloquea nada y la base decide igual (`billing_required`). Nunca lanza.
 */
export async function fetchBillingRule(): Promise<BillingRule | null> {
  try {
    const supabase = await loadBrowserClient();
    const { data, error } = await supabase.rpc("get_payment_options");
    return error ? null : parseBillingRule(data);
  } catch {
    return null;
  }
}

/**
 * F-257 (D74): el servicio de las líneas de «Nueva orden», calculado por la
 * base (`quote_service_charge`, la regla de `create_order`), antes de abrir
 * «Cobrar». Sin cotización trae el `message` de la base (o null si no
 * respondió). Nunca lanza.
 */
export async function quoteServiceCharge(
  orderType: OrderType,
  lines: QuoteLine[],
  // D116: la sucursal de la orden (null = la principal), la misma que va a create_order.
  branchId: string | null = null
): Promise<{ ok: true; quote: ServiceQuote } | { ok: false; message: string | null }> {
  try {
    const supabase = await loadBrowserClient();
    const { data, error } = await supabase.rpc("quote_service_charge", {
      p_order_type: orderType,
      p_lines: lines,
      ...(branchId ? { p_branch: branchId } : {}),
    });
    if (error) return { ok: false, message: null };
    const quote = parseServiceQuote(data);
    if (quote) return { ok: true, quote };
    const message = (data as { message?: unknown } | null)?.message;
    return { ok: false, message: typeof message === "string" ? message : null };
  } catch {
    return { ok: false, message: null };
  }
}

/** `create_order`: devuelve el error de red/Postgres aparte del rechazo de negocio (regla 5). */
export async function createOrder(
  order: CreateOrderPayload,
  items: CreateOrderItem[]
): Promise<{ result: CreateOrderResult | null; error: unknown }> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("create_order", {
    p_order: order,
    p_items: items,
  });
  return { result: (data as CreateOrderResult | null) ?? null, error };
}

/** Cuenta anterior a la política vigente: deja constancia del consentimiento. */
export async function acceptPrivacyVersion(userId: string): Promise<void> {
  const supabase = await loadBrowserClient();
  await supabase
    .from("profiles")
    .update({ consent_version: PRIVACY_VERSION })
    .eq("id", userId);
}

export type ZoneLookup =
  | {
      ok: true;
      zone: string;
      distanceKm: number | null;
      quote: DeliveryQuote | null;
      /** 6.1 (22-oct): el local que entrega, solo si el público tiene más de uno. */
      branch: string | null;
    }
  | { ok: false; error: string; message: string };

/** Zona de un punto para el mapa (H15b): `delivery_zone_for`, detrás de `module_mapa`. */
export async function deliveryZoneFor(lat: number, lng: number): Promise<ZoneLookup> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("delivery_zone_for", {
    p_lat: lat,
    p_lng: lng,
  });
  const r = data as {
    ok?: boolean;
    zone?: string;
    distance_km?: number | null;
    fee_status?: string | null;
    fee?: number | null;
    fee_mode?: string | null;
    branch?: string | null;
    error?: string;
    message?: string;
  } | null;
  if (error || !r) return { ok: false, error: "network", message: "" };
  if (!r.ok) return { ok: false, error: r.error ?? "default", message: r.message ?? "" };
  return {
    ok: true,
    zone: r.zone ?? "",
    distanceKm: r.distance_km ?? null,
    quote: quoteFromZone(r),
    branch: r.branch ?? null,
  };
}
