"use client";

import { useEffect } from "react";
import { useRouter } from "next/navigation";
import { markReservationSeen } from "@/lib/services/reservation-panel";

/**
 * Al abrir una reserva nueva, la marca vista (6.1, parte B-3): su «Nueva» y
 * el titileo de la pestaña Reservas se apagan para todo el personal. No
 * dibuja nada; si falla, la reserva sigue marcada como nueva y se reintenta
 * la próxima vez que alguien la abra.
 */
export default function MarkReservationSeen({ id, seen }: { id: string; seen: boolean }) {
  const router = useRouter();
  useEffect(() => {
    if (seen) return;
    let alive = true;
    markReservationSeen(id).then(({ result }) => {
      if (alive && result?.ok) router.refresh();
    });
    return () => {
      alive = false;
    };
  }, [id, seen, router]);
  return null;
}
