"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import {
  advanceProfitSharingRun,
  calculateProfitSharing,
  deleteProfitSharingRun,
} from "@/lib/services/annual";
import type { ProfitSharingDetail } from "@/lib/annual-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

const BUTTON =
  "h-9 px-4 rounded-full border text-xs disabled:opacity-50 border-ojo-gold/50 text-ojo-gold";
const REASON_MIN = 3;
const REASON_MAX = 300;

/**
 * Lo que se hace con unas utilidades (G13): en borrador se recalculan (con
 * otra utilidad o fuente, si cambió), se revisan o se borran; contabilidad
 * aprueba (si no fue quien revisó) y marca pagadas; revisadas o aprobadas
 * se devuelven con motivo. La base decide cada paso.
 */
export default function ProfitSharingActions({
  data,
  today,
}: {
  data: ProfitSharingDetail;
  today: string;
}) {
  const t = useTranslations("admin.hr.annual");
  const router = useRouter();
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const [reason, setReason] = useState("");
  const [paidOn, setPaidOn] = useState(today);
  const r = data.run;
  const id = r.id;
  // El ejercicio en curso es una simulación: la base no deja revisarla.
  const simulation = r.fiscal_year >= Number(today.slice(0, 4));

  async function remove() {
    if (!(await ask({ message: t("ps_delete_confirm"), danger: true }))) return;
    const ok = await run(deleteProfitSharingRun(id), t("ps_deleted"));
    if (ok) router.push("/admin/rrhh/anual?vista=utilidades");
  }
  return (
    <div className="space-y-3" data-testid="profit-actions">
      {r.status === "draft" && data.can_review && (
        <form
          className="flex flex-wrap items-end gap-2"
          onSubmit={(ev) => {
            ev.preventDefault();
            const d = new FormData(ev.currentTarget);
            void run(
              calculateProfitSharing({
                run_id: id,
                profit_base: String(d.get("profit_base") ?? ""),
                profit_source_note: String(d.get("profit_source_note") ?? ""),
              }),
              t("recalculated")
            );
          }}
        >
          <label className="text-xs text-ojo-cream/70">
            {t("ps_base")}
            <input
              name="profit_base"
              type="number"
              min="0"
              step="0.01"
              defaultValue={r.profit_base}
              className={FIELD}
            />
          </label>
          <label className="text-xs text-ojo-cream/70">
            {t("ps_source")}
            <input
              name="profit_source_note"
              minLength={REASON_MIN}
              maxLength={REASON_MAX}
              defaultValue={r.profit_source_note}
              className={FIELD}
            />
          </label>
          <button type="submit" disabled={busy} className={BUTTON}>
            {t("recalculate")}
          </button>
          <button
            type="button"
            disabled={busy || !r.calculated_at || data.stale || simulation}
            className={BUTTON}
            onClick={() =>
              void run(
                advanceProfitSharingRun({ run_id: id, action: "review" }),
                t("reviewed")
              )
            }
          >
            {t("review")}
          </button>
          <button
            type="button"
            disabled={busy}
            className={`${BUTTON} border-ojo-ember/50 text-ojo-ember`}
            onClick={() => void remove()}
          >
            {t("delete")}
          </button>
        </form>
      )}
      <div className="flex flex-wrap items-end gap-2">
        {r.status === "reviewed" && data.can_approve && (
          <button
            type="button"
            disabled={busy || data.reviewed_by_me || data.stale}
            className={BUTTON}
            onClick={() =>
              void run(
                advanceProfitSharingRun({ run_id: id, action: "approve" }),
                t("approved")
              )
            }
          >
            {t("approve")}
          </button>
        )}
        {r.status === "approved" && data.can_approve && (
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
            <button
              type="button"
              disabled={busy}
              className={BUTTON}
              onClick={() =>
                void run(
                  advanceProfitSharingRun({ run_id: id, action: "pay", paid_on: paidOn }),
                  t("paid")
                )
              }
            >
              {t("pay")}
            </button>
          </>
        )}
        {(r.status === "reviewed" || r.status === "approved") && (
          <>
            <input
              value={reason}
              maxLength={REASON_MAX}
              onChange={(e) => setReason(e.target.value)}
              placeholder={t("reason")}
              aria-label={t("reason")}
              className={`${FIELD} max-w-xs`}
            />
            <button
              type="button"
              disabled={busy || reason.trim().length < REASON_MIN}
              className={BUTTON}
              onClick={() =>
                void run(
                  advanceProfitSharingRun({ run_id: id, action: "return", reason }),
                  t("returned")
                )
              }
            >
              {t("return")}
            </button>
          </>
        )}
      </div>
      {r.status === "reviewed" && data.reviewed_by_me && (
        <p className="text-xs text-ojo-cream/70">{t("four_eyes")}</p>
      )}
    </div>
  );
}
