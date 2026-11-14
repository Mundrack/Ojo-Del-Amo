"use client";

import dynamic from "next/dynamic";

/**
 * Los avisos de pedidos (Realtime o sondeo, `OrderNotifications`) no dibujan
 * nada hasta que cambia un estado: se cargan después del primer pintado, y
 * con ellos el cliente de Supabase (H33, unos 60 kB gzip menos al abrir).
 */
const OrderNotificationsLazy = dynamic(() => import("./OrderNotifications"), {
  ssr: false,
});

export default OrderNotificationsLazy;
