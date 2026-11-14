"use client";

import { useEffect } from "react";
import { useRouter } from "next/navigation";
import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { scheduleOrdersRefresh } from "@/lib/order-flow/refresh-orders";

/**
 * Suscribe a la tabla `orders` por Realtime. Cuando algo cambia, refresca la
 * página una sola vez por ráfaga (`scheduleOrdersRefresh`, compartido con las
 * tarjetas para no refrescar dos veces el mismo cambio).
 *
 * Desde H33 no escucha `order_items`: los platos de un pedido se escriben en
 * la misma transacción que el pedido, cuyo evento ya llega; escucharlos
 * sumaba un evento por plato (PERF-05 de docs/11).
 *
 * Uso: monta este componente una sola vez en la página. Recibe una prop
 * opcional `customerId` para filtrar solo las órdenes de un cliente en
 * particular (útil en /mis-pedidos).
 */
export default function RealtimeOrders({ customerId }: { customerId?: string }) {
  const router = useRouter();

  useEffect(() => {
    // El cliente de Supabase se descarga después del primer pintado (H33).
    let cleanup: (() => void) | null = null;
    let cancelled = false;
    const schedule = () => scheduleOrdersRefresh(() => router.refresh());

    loadBrowserClient().then((supabase) => {
      if (cancelled) return;
      const channel = supabase
        .channel(customerId ? `orders-realtime-${customerId}` : "orders-realtime-admin")
        .on(
          "postgres_changes",
          {
            event: "*",
            schema: "public",
            table: "orders",
            ...(customerId ? { filter: `customer_id=eq.${customerId}` } : {}),
          },
          schedule
        )
        .subscribe();
      cleanup = () => supabase.removeChannel(channel);
    });

    return () => {
      cancelled = true;
      cleanup?.();
    };
  }, [router, customerId]);

  return null;
}
