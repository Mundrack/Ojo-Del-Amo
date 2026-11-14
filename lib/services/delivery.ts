import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { ServiceResult } from "@/lib/services/rpc";
import type { RpcResult } from "@/lib/types";

/**
 * Envíos asistidos (H17): todas las llamadas a Supabase del despacho, de los
 * motorizados y del costo de los envíos viven aquí. Las RPC devuelven
 * {ok:false, error, message}; quien llama revisa `error` y `result.ok` y
 * muestra el `message` del servidor.
 */

/** Una llamada del servicio sin argumentos (para los botones que la ejecutan). */
export type ServiceAction = () => Promise<ServiceResult>;

function wrap<T = RpcResult>(res: { data: unknown; error: unknown }): ServiceResult<T> {
  return { result: (res.data as T | null) ?? null, error: res.error };
}

/** Motorizado, costo y «En camino» en un solo paso (`dispatch_order`). */
export async function dispatchOrder(
  orderId: string,
  driverId: string,
  cost: number
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  return wrap(
    await supabase.rpc("dispatch_order", {
      p_order_id: orderId,
      p_driver_id: driverId,
      p_driver_cost: cost,
    })
  );
}

/** Marca o desmarca el pago al motorizado. */
export async function markDriverPaid(
  orderId: string,
  paid: boolean
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  return wrap(
    await supabase.rpc("mark_driver_paid", { p_order_id: orderId, p_paid: paid })
  );
}

export type DriverInput = {
  id?: string;
  alias: string;
  phone: string;
  /** Alta: el admin confirma que el motorizado dio su permiso (DR20). */
  permission?: boolean;
};

/** Alta (con su permiso) o edición de un motorizado. */
export async function saveDriver(input: DriverInput): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  return wrap(await supabase.rpc("save_delivery_driver", { p: input }));
}

/** Activar o desactivar; desactivar inicia el plazo de borrado (DR20). */
export async function setDriverActive(
  driverId: string,
  active: boolean
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  return wrap(
    await supabase.rpc("set_driver_active", { p_driver_id: driverId, p_active: active })
  );
}

export interface DeliveryCosts {
  deliveries: number;
  cost: number;
  paid: number;
  unpaid: number;
  /** Lo que pagaron los clientes por esos envíos (DR22). */
  charged: number;
  drivers: { alias: string; deliveries: number; cost: number; unpaid: number }[];
}

/** Costo de los envíos de un rango de fechas (`delivery_costs`, solo admin). */
export async function fetchDeliveryCosts(
  from: string,
  to: string
): Promise<ServiceResult<RpcResult<DeliveryCosts>>> {
  const supabase = await loadBrowserClient();
  return wrap(await supabase.rpc("delivery_costs", { p_from: from, p_to: to }));
}
