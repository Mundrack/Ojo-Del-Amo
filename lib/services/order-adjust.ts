import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { IsolatedClient } from "@/lib/services/isolated-auth";
import { authorizedRpc } from "@/lib/services/authorize";
import type { ServiceResult } from "@/lib/services/settings";
import type { Json } from "@/lib/database.types";
import type { CreateOrderItem } from "@/lib/order-payload-pure";
import type { MenuVariant, RpcResult } from "@/lib/types";

/** Lo que piden cancelar, anular, devolver y revertir: el pedido, el motivo de la lista y su nota. */
export interface AdjustInput {
  orderId: string;
  reasonCode: string;
  note: string;
}

/**
 * «Cancelar» y «Anular con autorización» (fila 3.5, P4; R35 del dueño): las
 * dos van con el cliente de QUIEN AUTORIZA (`withAuthorizer`), porque la base
 * exige su contraseña de hace menos de 5 minutos y SU permiso, también al
 * dueño. Piden el motivo de la lista y su nota. La base decide todo y
 * devuelve su `message`. Desde P4b un pedido cobrado ya no se cancela ni se
 * anula de un paso: va por `requestRefund` y `decideRefund` (abajo).
 */

/** Cancela un pedido sin cobrar que la cocina no empezó (`cancel_order`). */
export function cancelOrder(
  client: IsolatedClient,
  input: AdjustInput
): Promise<ServiceResult> {
  return authorizedRpc(client, "cancel_order", {
    p: {
      order_id: input.orderId,
      reason_code: input.reasonCode,
      note: input.note.trim() || null,
    },
  });
}

/** Anula un pedido sin cobrar desde la preparación (`void_order`): lo usado va a merma. */
export function voidOrder(
  client: IsolatedClient,
  input: AdjustInput
): Promise<ServiceResult> {
  return authorizedRpc(client, "void_order", {
    p: {
      order_id: input.orderId,
      reason_code: input.reasonCode,
      note: input.note.trim() || null,
    },
  });
}

/**
 * Paso 1 de la devolución (P4b, regla R3 del dueño): la caja la pide con SU
 * sesión del panel. La base toma esa sesión como quien pide (nada que mande
 * el navegador) y, en efectivo, de qué turno sale el dinero. Responde
 * `request_id`.
 */
export async function requestRefund(input: AdjustInput): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("request_refund", {
    p: {
      order_id: input.orderId,
      reason_code: input.reasonCode,
      note: input.note.trim() || null,
    },
  });
  return { result: (data as RpcResult | null) ?? null, error };
}

/**
 * Revertir un cobro también va en dos pasos (P4c, F-30): la caja lo pide con
 * SU sesión (`request_revert`) y otra persona lo autoriza con `decideRefund`.
 */
export async function requestRevert(input: AdjustInput): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("request_revert", {
    p: {
      order_id: input.orderId,
      reason_code: input.reasonCode,
      note: input.note.trim() || null,
    },
  });
  return { result: (data as RpcResult | null) ?? null, error };
}

/** 3b.3: cómo terminó la anulación en PayPhone; null si no hubo que anular. */
export type PayphoneReversal = { ok: boolean; message: string | null } | null;

/**
 * Paso 2: un gerente la autoriza o la rechaza (con nota) con el cliente de
 * QUIEN AUTORIZA (`withAuthorizer`). Nadie decide lo que pidió, salvo el
 * dueño; la base lo exige. 3b.3: si autoriza la devolución de un pedido
 * pagado con tarjeta en línea (`online`), la anula en PayPhone con esa misma
 * sesión y cuenta cómo terminó en `reversal`.
 */
export async function decideRefund(
  client: IsolatedClient,
  input: { requestId: string; approve: boolean; note: string; online?: boolean }
): Promise<ServiceResult & { reversal: PayphoneReversal }> {
  const response = await authorizedRpc(client, "decide_refund", {
    p: {
      request_id: input.requestId,
      approve: input.approve,
      note: input.note.trim() || null,
    },
  });
  const reverse =
    input.approve &&
    input.online === true &&
    !response.error &&
    response.result?.ok === true;
  return {
    ...response,
    reversal: reverse ? await reversePayphone(client, input.requestId) : null,
  };
}

/**
 * 3b.3: anula en PayPhone el cobro en línea de una devolución recién
 * autorizada (el total y el mismo día; la base lo decide con la sesión de
 * quien autorizó). El mensaje es para el dueño: anulada, o devolver por
 * transferencia; null si no hubo respuesta.
 */
async function reversePayphone(
  client: IsolatedClient,
  requestId: string
): Promise<{ ok: boolean; message: string | null }> {
  try {
    const { data, error } = await client.functions.invoke("payphone", {
      body: { action: "reverse", request_id: requestId },
    });
    const r = data as { ok?: boolean; message?: string } | null;
    if (error || !r) return { ok: false, message: null };
    return {
      ok: r.ok === true,
      message: typeof r.message === "string" ? r.message : null,
    };
  } catch {
    return { ok: false, message: null };
  }
}

/** «Corregir un plato» (P5): la línea del pedido y cuántas unidades se rehacen. */
export interface CorrectInput extends AdjustInput {
  itemId: string;
  quantity: number;
}

/**
 * Rehace unidades de un plato que salió mal (`correct_order_item`), con el
 * cliente de QUIEN AUTORIZA. La merma, el estado y el registro los decide la
 * base.
 */
export function correctOrderItem(
  client: IsolatedClient,
  input: CorrectInput
): Promise<ServiceResult> {
  return authorizedRpc(client, "correct_order_item", {
    p: {
      order_id: input.orderId,
      item_id: input.itemId,
      quantity: input.quantity,
      reason_code: input.reasonCode,
      note: input.note.trim() || null,
    },
  });
}

/** Tope de unidades de una cortesía: el mismo de `add_courtesy_item` (`c_qty_max`). */
export const COURTESY_MAX_QUANTITY = 20;

/** «Dar cortesía» (P5): el plato de la carta, su variante y cuántos. */
export interface CourtesyInput extends AdjustInput {
  menuItemId: string;
  variant: string | null;
  quantity: number;
}

/** Agrega un plato regalado a 0 (`add_courtesy_item`), con el cliente de QUIEN AUTORIZA. */
export function addCourtesyItem(
  client: IsolatedClient,
  input: CourtesyInput
): Promise<ServiceResult> {
  return authorizedRpc(client, "add_courtesy_item", {
    p: {
      order_id: input.orderId,
      menu_item_id: input.menuItemId,
      variant: input.variant,
      quantity: input.quantity,
      reason_code: input.reasonCode,
      note: input.note.trim() || null,
    },
  });
}

/** Un plato activo de la carta para «Dar cortesía», con sus variantes. */
export interface CourtesyDish {
  id: string;
  name: string;
  variants: MenuVariant[];
}

/** Los platos activos de la carta, por nombre. [] si no se pudo leer (el cuadro lo dice). */
export async function loadCourtesyMenu(): Promise<CourtesyDish[]> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase
    .from("menu_items")
    .select("id, name, variants")
    .eq("is_active", true)
    .order("name");
  if (error || !data) return [];
  return data.map((d) => ({
    id: d.id,
    name: d.name,
    // `variants` es jsonb; su forma real es MenuVariant[] (lib/types).
    variants: Array.isArray(d.variants) ? (d.variants as unknown as MenuVariant[]) : [],
  }));
}

/**
 * «Volver a la cocina» (F-46, B6.6): un pedido entregado, listo o en camino
 * vuelve a la preparación con el motivo de la lista, con la sesión de quien
 * cambia los estados (`reopen_order`). Por un PATCH la base no lo deja.
 */
export async function reopenOrder(input: AdjustInput): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("reopen_order", {
    p: {
      order_id: input.orderId,
      reason_code: input.reasonCode,
      note: input.note.trim() || null,
    },
  });
  return { result: (data as RpcResult | null) ?? null, error };
}

/**
 * «No lo retiraron» (B6.6, R1): un pedido para llevar pagado que nadie
 * retiró se cierra entregado como «No retirado» y su venta cuenta
 * (`close_not_picked_up`).
 */
export async function closeNotPickedUp(orderId: string): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("close_not_picked_up", {
    p: { order_id: orderId },
  });
  return { result: (data as RpcResult | null) ?? null, error };
}

/**
 * «Agregar platos» (F-247, 28-oct): un ticket sin cobrar, en la mesa o para
 * llevar, suma platos con la sesión de quien registra pedidos
 * (`append_order_items`). La base decide si la orden los admite y pone los
 * precios, el stock, las reglas y el servicio con `create_order`, como en la
 * cuenta de una reserva (`addOrderItems`); si ya se había servido, vuelve a
 * la cocina. `healthConsent` acompaña las alergias marcadas en los platos.
 */
export async function appendOrderItems(
  orderId: string,
  items: CreateOrderItem[],
  healthConsent: boolean
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("append_order_items", {
    p: { order_id: orderId, items, health_consent: healthConsent } as unknown as Json,
  });
  return { result: (data as RpcResult | null) ?? null, error };
}
