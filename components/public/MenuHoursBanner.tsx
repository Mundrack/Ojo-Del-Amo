"use client";

import { useOrderHours } from "@/lib/order-flow/use-order-hours";
import OrderHoursNotice from "@/components/public/OrderHoursNotice";

/**
 * El aviso de horario en la carta pública (/menu, D123), con el horario de la
 * sucursal principal leído en el navegador (la página viene de la caché).
 * Va en su propio módulo: la página es del servidor y solo importa el
 * componente por omisión de un módulo «use client» (frontera-cliente).
 */
export default function MenuHoursBanner({ className }: { className?: string }) {
  const hours = useOrderHours();
  return <OrderHoursNotice hours={hours} hint className={className} />;
}
