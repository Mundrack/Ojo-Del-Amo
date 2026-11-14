"use client";

import { useState } from "react";
import dynamic from "next/dynamic";
import { useTranslations } from "next-intl";
import { Merge } from "lucide-react";
import { BUTTON, DANGER } from "@/components/admin/branches/ui";
import type { ReservationAccount } from "@/lib/admin-reservations-pure";

/** Los cuadros bajan recién al abrirlos (presupuesto de JavaScript de Órdenes). */
const MergeAccountDialog = dynamic(() => import("./MergeAccountDialog"));
const CancelAccountDialog = dynamic(() => import("./CancelAccountDialog"));

/**
 * Lo que se hace con una cuenta entera (B6.7): «Juntar con…» otra cuenta de
 * la reserva (todos sus platos pasan) y «Cancelar esta cuenta» (con motivo y
 * la contraseña de quien autoriza). Aparecen solo si la base los aceptaría
 * (`mergeTargets`, `canCancelAccount`); la base lo vuelve a revisar todo.
 */
export default function AccountActions({
  account,
  targets,
  canCancel,
}: {
  account: ReservationAccount;
  /** Las cuentas con las que se puede juntar (vacío: no se ofrece). */
  targets: ReservationAccount[];
  canCancel: boolean;
}) {
  const t = useTranslations("admin.orders.reservations");
  const [open, setOpen] = useState<"merge" | "cancel" | null>(null);
  if (targets.length === 0 && !canCancel) return null;
  return (
    <>
      {targets.length > 0 && (
        <button
          type="button"
          onClick={() => setOpen("merge")}
          className={BUTTON}
          data-testid="reservation-merge"
        >
          <Merge className="h-4 w-4" aria-hidden /> {t("merge.button")}
        </button>
      )}
      {canCancel && (
        <button
          type="button"
          onClick={() => setOpen("cancel")}
          className={DANGER}
          data-testid="reservation-cancel-account"
        >
          {t("cancel_account.button")}
        </button>
      )}
      {open === "merge" && (
        <MergeAccountDialog
          account={account}
          targets={targets}
          onClose={() => setOpen(null)}
        />
      )}
      {open === "cancel" && (
        <CancelAccountDialog account={account} onClose={() => setOpen(null)} />
      )}
    </>
  );
}
