"use client";

import { useEffect, useRef } from "react";
import { toast } from "sonner";
import { useTranslations } from "next-intl";
import { createClient } from "@/lib/supabase/client";
import { trackOrders } from "@/lib/services/orders";
import {
  activeTrackedIds,
  getNotifBaseline,
  setNotifBaseline,
  kitchenStatusKey,
  isFinalStatus,
  browserNotify,
} from "@/lib/order-tracking";

const POLL_MS = 30_000;
const STATUS_TOAST_MS = 8000;

/**
 * Avisos de cambio de estado de pedidos, en CUALQUIER página pública:
 *
 *  - Usuario con cuenta → suscripción Realtime a sus órdenes (UPDATE).
 *  - Invitado → polling cada 30s de los pedidos recientes de este
 *    dispositivo vía la RPC `track_orders_v2` (anon no recibe Realtime
 *    porque RLS no le permite leer `orders`).
 *
 * En ambos casos se compara contra el último estado conocido guardado en
 * localStorage (`ojo_order_notif_state`) para avisar UNA sola vez por
 * cambio, aunque el cliente navegue entre páginas.
 */
export default function OrderNotifications() {
  const t = useTranslations("tracking");
  const brand = useTranslations("common")("brand");
  const started = useRef(false);
  // La suscripción se abre una sola vez; si el idioma cambia después, los
  // avisos deben salir en el idioma nuevo: se leen desde un ref que se
  // actualiza después de cada render (no durante el render).
  const latest = useRef({ t, brand });
  useEffect(() => {
    latest.current = { t, brand };
  });

  useEffect(() => {
    if (started.current) return;
    started.current = true;

    const supabase = createClient();
    let pollTimer: number | null = null;
    let channel: ReturnType<typeof supabase.channel> | null = null;
    let disposed = false;

    const announce = (
      id: string,
      status: string,
      payment: string,
      orderType?: string,
      notPickedUp?: boolean
    ) => {
      const baseline = getNotifBaseline()[id];
      if (!baseline) {
        // Primera vez que vemos este pedido — registrar sin avisar
        setNotifBaseline(id, status, payment);
        return;
      }
      if (baseline.s === status && baseline.p === payment) return;
      setNotifBaseline(id, status, payment);

      const { t: tr, brand: title } = latest.current;
      if (baseline.s !== status) {
        const label = tr(`status.${kitchenStatusKey(status, orderType, notPickedUp)}`);
        toast.success(tr("status_changed", { label }), { duration: STATUS_TOAST_MS });
        browserNotify(title, tr("notif_status", { label }));
      } else if (payment === "pagada") {
        toast.success(tr("payment_confirmed"), { duration: STATUS_TOAST_MS });
        browserNotify(title, tr("notif_payment"));
      }
    };

    const pollGuest = async () => {
      const ids = activeTrackedIds();
      if (ids.length === 0) return;
      const baseline = getNotifBaseline();
      // Solo pedidos que aún pueden cambiar
      const pending = ids.filter((id) => {
        const b = baseline[id];
        return !b || !isFinalStatus(b.s) || b.p !== "pagada";
      });
      if (pending.length === 0) return;
      const result = await trackOrders(pending);
      if (!result.ok || disposed) return;
      for (const o of result.orders) {
        announce(
          o.id,
          o.status,
          o.payment_status ?? "pendiente",
          o.order_type,
          o.not_picked_up
        );
      }
    };

    (async () => {
      const {
        data: { user },
      } = await supabase.auth.getUser();
      if (disposed) return;

      if (user) {
        // Con cuenta: Realtime instantáneo sobre sus órdenes
        channel = supabase
          .channel(`order-notify-${user.id}`)
          .on(
            "postgres_changes",
            {
              event: "UPDATE",
              schema: "public",
              table: "orders",
              filter: `customer_id=eq.${user.id}`,
            },
            (payload) => {
              const row = payload.new as {
                id?: string;
                status?: string;
                payment_status?: string | null;
                order_type?: string;
                not_picked_up_at?: string | null;
              };
              if (!row?.id || !row.status) return;
              announce(
                row.id,
                row.status,
                row.payment_status ?? "pendiente",
                row.order_type,
                !!row.not_picked_up_at
              );
            }
          )
          .subscribe();
      }

      // Polling para invitados (y respaldo general de este dispositivo)
      pollGuest();
      pollTimer = window.setInterval(pollGuest, POLL_MS);
    })();

    return () => {
      disposed = true;
      if (pollTimer) window.clearInterval(pollTimer);
      if (channel) supabase.removeChannel(channel);
      started.current = false;
    };
  }, []);

  return null;
}
