"use client";

import dynamic from "next/dynamic";

/*
 * Las piezas interactivas de la pestaña Reservas (6.1, parte B-3) bajan solo
 * cuando se muestran: Órdenes es la pantalla que la cocina usa todo el día y
 * tiene su presupuesto de JavaScript inicial (H33, `rendimiento.spec`). Sin
 * esto, sus botones y formularios viajaban con la lista de pedidos aunque
 * nadie abriera Reservas.
 */
export const ReservationAccounts = dynamic(() => import("./ReservationAccounts"));
export const ReservationPayments = dynamic(() => import("./ReservationPayments"));
export const CancelReservationButton = dynamic(() => import("./CancelReservationButton"));
export const MarkReservationSeen = dynamic(() => import("./MarkReservationSeen"));
export const RescheduleButton = dynamic(() => import("./RescheduleButton"));
export const AdvanceRefund = dynamic(() => import("./AdvanceRefund"));
export const NoShowButton = dynamic(() => import("./NoShowButton"));
