import {
  ArrowLeftRight,
  Banknote,
  Calendar,
  CreditCard,
  DollarSign,
  ShoppingBag,
  Store,
  Truck,
} from "lucide-react";
import type { OrderStatus, PaymentStatus } from "@/lib/types";

/**
 * Colores e íconos de la tarjeta del pedido en el panel (H17 parte
 * `OrderCard.tsx`). Los textos van por clave en `admin.orders.*`
 * (`kitchen_status`, `payment_status`, `payment_method`, `order_type` y
 * `next_step`, F-23 de docs/41).
 */

type IconType = React.ComponentType<{ className?: string }>;

export const KITCHEN_META: Record<
  OrderStatus,
  { chip: string; border: string; pulse?: boolean }
> = {
  nueva: {
    chip: "border-ojo-danger/60 text-ojo-danger bg-ojo-danger/15",
    border: "border-ojo-danger/60",
    pulse: true,
  },
  preparando: {
    chip: "border-ojo-warn/60 text-ojo-warn bg-ojo-warn/15",
    border: "border-ojo-warn/60",
  },
  motorizado: {
    chip: "border-ojo-info/60 text-ojo-info bg-ojo-info/15",
    border: "border-ojo-info/60",
  },
  retirada: {
    chip: "border-ojo-info/60 text-ojo-info bg-ojo-info/15",
    border: "border-ojo-info/60",
  },
  entregado: {
    chip: "border-ojo-ok/60 text-ojo-ok bg-ojo-ok/15",
    border: "border-ojo-ok/60",
  },
  cancelada: {
    chip: "border-ojo-danger/40 text-ojo-danger bg-ojo-danger/10",
    border: "border-ojo-danger/40",
  },
};

export const PAY_STATUS_META: Record<PaymentStatus, { chip: string }> = {
  pendiente: {
    chip: "border-ojo-warn/60 text-ojo-warn bg-ojo-warn/15",
  },
  pagada: {
    chip: "border-ojo-ok/50 text-ojo-ok bg-ojo-ok/10",
  },
  reembolsada: {
    chip: "border-ojo-muted/50 text-ojo-muted bg-ojo-muted/10",
  },
};

export const PAY_METHOD_META: Record<string, { Icon: IconType }> = {
  efectivo: { Icon: Banknote },
  tarjeta: { Icon: CreditCard },
  transferencia: { Icon: ArrowLeftRight },
  pendiente: { Icon: DollarSign },
};

export const TYPE_META: Record<string, { Icon: IconType }> = {
  restaurante: { Icon: Store },
  para_llevar: { Icon: ShoppingBag },
  domicilio: { Icon: Truck },
  reserva: { Icon: Calendar },
};

/**
 * Siguiente paso de cocina según tipo. La misma tabla vive en la base,
 * `order_kitchen_next` (migración `20261030110000`, D52), y
 * `orders_action_guard` v11 la exige por la API: un PATCH que no sea este
 * paso da P0001 con su texto. `tests/unit/orden-de-la-cocina.test.ts`
 * compara las dos celda por celda; si cambia una, cambian las dos (docs/03,
 * invariante 21). Desde `cancelada` solo se reactiva («Deshacer», que decide
 * `order_status_guard`).
 */
export function nextKitchen(current: OrderStatus, type: string): OrderStatus | null {
  if (current === "nueva") return "preparando";
  if (current === "preparando") {
    if (type === "domicilio") return "motorizado";
    if (type === "para_llevar") return "retirada";
    return "entregado";
  }
  if (current === "motorizado" || current === "retirada") return "entregado";
  return null;
}

/**
 * El paso de cocina que ofrece el botón de la tarjeta: el de `nextKitchen`,
 * salvo en una reserva sin platos (ninguno) y, con Envíos encendido, en un
 * domicilio que sigue en «Preparando»: «En camino» lo da el panel de envío
 * del dueño (`dispatch_order`), que registra el viaje, para todos. Desde
 * D118 la base tampoco lo deja por la API (`orders_action_guard` v12).
 */
export function cardKitchenStep(
  current: OrderStatus,
  type: string,
  { reservationOnly, enviosOn }: { reservationOnly: boolean; enviosOn: boolean }
): OrderStatus | null {
  if (reservationOnly) return null;
  const next = nextKitchen(current, type);
  return enviosOn && next === "motorizado" ? null : next;
}

/**
 * La hora de una reserva (ms), o null si el pedido no es una reserva con
 * hora. Su tarjeta titila desde esa hora y no desde que se creó; antes lleva
 * un borde dorado (pedido del dueño, 22-oct).
 */
export function reservationStartsAt(order: {
  order_type: string;
  reservation_at: string | null;
}): number | null {
  if (order.order_type !== "reserva" || !order.reservation_at) return null;
  const at = Date.parse(order.reservation_at);
  return Number.isFinite(at) ? at : null;
}

/** Estado de pago, con el respaldo de `paid_at` para filas viejas. */
export function paymentStatusOf(order: {
  payment_status: PaymentStatus | null;
  paid_at: string | null;
}): PaymentStatus {
  return order.payment_status ?? (order.paid_at ? "pagada" : "pendiente");
}
