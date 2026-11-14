"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import {
  advanceTermination,
  calculateTermination,
  cancelTermination,
} from "@/lib/services/annual";
import type { TerminationDetail } from "@/lib/annual-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

const BUTTON =
  "h-9 px-4 rounded-full border text-xs disabled:opacity-50 border-ojo-gold/50 text-ojo-gold";
/** Largo del motivo (lo valida también la base). */
const REASON_MIN = 3;
const REASON_MAX = 300;
const REFERENCE_MAX = 120;

/**
 * Lo que se puede hacer con una liquidación (G13): RRHH recalcula, revisa o
 * cancela; contabilidad aprueba (si no fue quien revisó) y marca pagada con
 * la fecha y la referencia del pago; una revisada o aprobada se devuelve
 * con motivo. La base decide cada paso y su mensaje se muestra tal cual.
 */
export default function TerminationActions({
  data,
  today,
}: {
  data: TerminationDetail;
  /** Hoy en Ecuador: el pago no puede ser futuro. */
  today: string;
}) {
  const t = useTranslations("admin.hr.annual");
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const [reason, setReason] = useState("");
  const [paidOn, setPaidOn] = useState(today);
  const [reference, setReference] = useState("");
  const x = data.termination;
  const id = x.id;
  const okReason = reason.trim().length >= REASON_MIN;

  // El botón de confirmar repite la acción («Cancelar la salida»); el de
  // volver dice «No, volver», así ninguno se confunde con el otro.
  async function cancel() {
    const message = t("cancel_confirm");
    if (!(await ask({ message, danger: true, okLabel: t("cancel") }))) return;
    await run(cancelTermination({ termination_id: id, reason }), t("cancelled"));
  }

  return (
    <div className="flex flex-wrap items-end gap-2" data-testid="termination-actions">
      {x.status === "draft" && data.can_review && (
        <>
          <button
            type="button"
            disabled={busy}
            className={BUTTON}
            onClick={() => void run(calculateTermination(id), t("recalculated"))}
          >
            {t("recalculate")}
          </button>
          <button
            type="button"
            disabled={busy || !x.calculated_at || data.stale}
            className={BUTTON}
            onClick={() =>
              void run(
                advanceTermination({ termination_id: id, action: "review" }),
                t("reviewed")
              )
            }
          >
            {t("review")}
          </button>
        </>
      )}
      {x.status === "reviewed" && data.can_approve && (
        <button
          type="button"
          disabled={busy || data.reviewed_by_me || data.stale}
          className={BUTTON}
          onClick={() =>
            void run(
              advanceTermination({ termination_id: id, action: "approve" }),
              t("approved")
            )
          }
        >
          {t("approve")}
        </button>
      )}
      {x.status === "approved" && data.can_approve && (
        <>
          <label className="text-xs text-ojo-cream/70">
            {t("paid_on")}
            <input
              type="date"
              value={paidOn}
              max={today}
              onChange={(e) => setPaidOn(e.target.value)}
              className={FIELD}
            />
          </label>
          <label className="text-xs text-ojo-cream/70">
            {t("payment_reference")}
            <input
              value={reference}
              maxLength={REFERENCE_MAX}
              onChange={(e) => setReference(e.target.value)}
              className={FIELD}
            />
          </label>
          <button
            type="button"
            disabled={busy || reference.trim().length < REASON_MIN}
            className={BUTTON}
            onClick={() =>
              void run(
                advanceTermination({
                  termination_id: id,
                  action: "pay",
                  paid_on: paidOn,
                  payment_reference: reference,
                }),
                t("paid")
              )
            }
          >
            {t("pay")}
          </button>
        </>
      )}
      {(x.status === "reviewed" ||
        x.status === "approved" ||
        (x.status === "draft" && data.can_manage)) && (
        <>
          <input
            value={reason}
            maxLength={REASON_MAX}
            onChange={(e) => setReason(e.target.value)}
            placeholder={t("reason")}
            aria-label={t("reason")}
            className={`${FIELD} max-w-xs`}
          />
          {(x.status === "reviewed" || x.status === "approved") && (
            <button
              type="button"
              disabled={busy || !okReason}
              className={BUTTON}
              onClick={() =>
                void run(
                  advanceTermination({ termination_id: id, action: "return", reason }),
                  t("returned")
                )
              }
            >
              {t("return")}
            </button>
          )}
          {(x.status === "draft" || x.status === "reviewed") && data.can_manage && (
            <button
              type="button"
              disabled={busy || !okReason}
              className={`${BUTTON} border-ojo-ember/50 text-ojo-ember`}
              onClick={() => void cancel()}
            >
              {t("cancel")}
            </button>
          )}
        </>
      )}
      {x.status === "reviewed" && data.reviewed_by_me && (
        <p className="w-full text-xs text-ojo-cream/70">{t("four_eyes")}</p>
      )}
    </div>
  );
}
