"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { AlertTriangle } from "lucide-react";
import { cn } from "@/lib/utils";
import {
  dispatchView,
  type DeliveredOrder,
  type DispatchState,
} from "@/lib/dispatch-pure";
import type { MenuItem } from "@/lib/types";
import DispatchPanel from "./dispatch/DispatchPanel";
import OrderCardActions from "./order-card/OrderCardActions";
import OrderCardDetails from "./order-card/OrderCardDetails";
import OrderCardHeader from "./order-card/OrderCardHeader";
import {
  cardKitchenStep,
  KITCHEN_META,
  paymentStatusOf,
  reservationStartsAt,
} from "./order-card/order-card-meta";
import { useTimeReached } from "./order-card/use-time-reached";

/**
 * Tarjeta de un pedido en el panel (H17 la partió en cabecera, detalle y
 * acciones). Con `module_envios` encendido (`dispatch.enabled`), el paso de
 * un domicilio a «En camino» lo da `dispatch_order` en vez del botón de
 * cocina, para todos (D118: la base tampoco lo deja por la API): el dueño
 * ve el panel de envío (`dispatch.context`) y el personal, un aviso de que
 * lo despacha el administrador. Si el panel del dueño no se pudo leer, él ve
 * el error de carga (`dispatchView`). La tarjeta no recorta lo que sale de
 * ella (F-487): el menú «Más» la desborda hacia abajo o hacia arriba.
 */
export default function OrderCard({
  order,
  dispatch = null,
  previousDay = null,
  initiallyOpen = false,
  menu = null,
}: {
  order: DeliveredOrder;
  dispatch?: DispatchState | null;
  /** 2.3: «Del 14 oct» si el pedido es de un día anterior (lo arma la página). */
  previousDay?: string | null;
  /** Abierta aunque esté cerrada (un pedido que se abrió solo, desde el historial). */
  initiallyOpen?: boolean;
  /** F-247: la carta de «Agregar platos» (la de la página); null si no se pudo leer. */
  menu?: MenuItem[] | null;
}) {
  const t = useTranslations("admin.dispatch");
  const s = order.status;
  const kMeta = KITCHEN_META[s] ?? KITCHEN_META.nueva;
  const payment = paymentStatusOf(order);
  const [open, setOpen] = useState(
    initiallyOpen ||
      s === "nueva" ||
      s === "preparando" ||
      s === "motorizado" ||
      s === "retirada"
  );
  const reservationOnly =
    order.order_type === "reserva" && (!order.items || order.items.length === 0);
  const enviosOn = dispatch?.enabled === true;
  const view = dispatchView(dispatch, order);
  const panel = view === "panel" ? (dispatch?.context ?? null) : null;
  const next = cardKitchenStep(s, order.order_type, { reservationOnly, enviosOn });
  // Una reserva que todavía no llega a su hora: borde dorado y sin titileo.
  const startsAt = reservationStartsAt(order);
  const reached = useTimeReached(startsAt);
  const waiting = startsAt !== null && !reached;

  return (
    <div
      data-testid="order-card"
      data-reservation-waiting={waiting || undefined}
      className={cn(
        // F-487: sin `overflow-hidden`, que recortaba el menú «Más» y tapaba
        // «Cancelar pedido». Lo largo se parte dentro de la tarjeta (F-404):
        // `break-words` y `min-w-0`; los `truncate` llevan su propio recorte.
        "card-elevated rounded-3xl min-w-0 break-words transition-all",
        waiting ? "border-2 border-ojo-gold/80" : kMeta.border,
        // Titileo rojo solo para pedidos nuevos (que un cliente creó y aún
        // no confirmamos), y en una reserva desde su hora. Se apaga al pasar
        // a "preparando".
        kMeta.pulse && !waiting && "animate-status-pulse"
      )}
    >
      <OrderCardHeader
        order={order}
        payment={payment}
        reservationOnly={reservationOnly}
        previousDay={previousDay}
        open={open}
        onToggle={() => setOpen((o) => !o)}
      />

      {open && (
        <div className="px-4 md:px-6 pb-5 md:pb-6 border-t border-ojo-line/60">
          <OrderCardDetails order={order} />
          {panel && <DispatchPanel order={order} context={panel} />}
          {view === "owner_only" && (
            <p
              className="mt-4 text-xs text-ojo-cream/70"
              data-testid="dispatch-owner-only"
            >
              {t("owner_only")}
            </p>
          )}
          {view === "load_failed" && (
            <p
              role="alert"
              className="mt-4 flex items-start gap-2 text-xs text-ojo-ember"
              data-testid="dispatch-load-failed"
            >
              <AlertTriangle className="w-3.5 h-3.5 flex-none mt-0.5" aria-hidden />
              <span>{t("load_failed")}</span>
            </p>
          )}
          <OrderCardActions order={order} payment={payment} next={next} menu={menu} />
        </div>
      )}

      <style jsx global>{`
        @keyframes status-pulse-red {
          0%,
          100% {
            box-shadow: 0 0 0 0 rgba(239, 68, 68, 0.45);
          }
          50% {
            box-shadow: 0 0 0 8px rgba(239, 68, 68, 0);
          }
        }
        .animate-status-pulse {
          animation: status-pulse-red 1.6s ease-in-out infinite;
        }
      `}</style>
    </div>
  );
}
