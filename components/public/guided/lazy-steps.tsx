"use client";

import dynamic from "next/dynamic";
import { Loader2 } from "lucide-react";

/** Mientras baja un paso: un círculo que gira, no una pantalla en blanco. */
function StepLoading() {
  return (
    <div className="grid min-h-40 place-items-center text-ojo-gold" aria-hidden>
      <Loader2 className="h-8 w-8 animate-spin" />
    </div>
  );
}

/*
 * Los pasos del pedido guiado (6.1) que no se ven al entrar: cada uno baja
 * cuando la persona llega a él. Al abrir /pedido solo hace falta elegir el
 * tipo; así la página cabe en su presupuesto de JavaScript inicial (H33,
 * `rendimiento.spec`). La pantalla del plato se abre en un portal sobre el
 * <body>: solo en el navegador.
 */
export const DishSheet = dynamic(() => import("./DishSheet"), { ssr: false });
export const StepMenu = dynamic(() => import("./StepMenu"), { loading: StepLoading });
export const StepReview = dynamic(() => import("./StepReview"), { loading: StepLoading });
export const StepPayment = dynamic(() => import("./StepPayment"), {
  loading: StepLoading,
});
export const StepBilling = dynamic(() => import("./StepBilling"), {
  loading: StepLoading,
});
export const StepConfirm = dynamic(() => import("./StepConfirm"), {
  loading: StepLoading,
});
export const StepDelivery = dynamic(() => import("./StepDelivery"), {
  loading: StepLoading,
});
export const StepReservation = dynamic(() => import("./StepReservation"), {
  loading: StepLoading,
});
// 6.1 B: las cuentas, el anticipo y el comprobante de las cuentas separadas.
export const StepAccounts = dynamic(() => import("./StepAccounts"), {
  loading: StepLoading,
});
export const StepAdvance = dynamic(() => import("./StepAdvance"), {
  loading: StepLoading,
});
export const BillingAccountsNote = dynamic(() => import("./BillingAccountsNote"), {
  loading: StepLoading,
});
