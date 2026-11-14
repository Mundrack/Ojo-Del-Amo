"use client";

import dynamic from "next/dynamic";

/**
 * Modales de Finanzas a pedido (H33): solo se dibujan al tocar una tarjeta o
 * un día, así que su código (y el de `Dialog`) se descarga al abrir el
 * primero y no en la carga inicial de la página.
 */
export const DayDetailModal = dynamic(() => import("./DayDetailModal"));

export const RangeBreakdownModal = dynamic(() => import("./RangeBreakdownModal"));
