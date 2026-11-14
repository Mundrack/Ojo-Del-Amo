"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import {
  discardComplianceReceipt,
  openComplianceReceipt,
  releaseComplianceReceipt,
} from "@/lib/services/compliance";
import type { ReceiptRef } from "@/lib/compliance-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

const REASON_MIN = 5;
const REASON_MAX = 200;

/**
 * Los comprobantes de una obligación o declaración. Un solo campo de nota
 * (como en Documentos, G10): abrir uno liberado pide para qué y deja huella
 * (la URL dura 60 s); mientras no haya antivirus (DR37) el dueño libera los
 * que están «en revisión» diciendo cómo los revisó. Uno subido por error se
 * descarta con motivo (lo borra la limpieza diaria); la base dice cuáles
 * se pueden descartar (no el que respalda algo marcado o presentado).
 */
export default function ReceiptLinks({
  receipts,
  isOwner,
}: {
  receipts: ReceiptRef[];
  isOwner: boolean;
}) {
  const t = useTranslations("admin.hr.filings");
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const [reason, setReason] = useState("");
  if (receipts.length === 0) return null;

  async function open(id: string) {
    const r = await openComplianceReceipt(id, reason);
    if (!r.url) return void toast.error(r.reply.message ?? t("open_failed"));
    window.open(r.url, "_blank", "noopener,noreferrer");
  }

  async function discard(r: ReceiptRef) {
    const message = t("discard_confirm", { name: r.file_name });
    if (!(await ask({ message, danger: true, okLabel: t("discard") }))) return;
    await run(discardComplianceReceipt({ id: r.id, reason }), t("discarded"));
  }

  return (
    <span className="flex flex-wrap items-center gap-2">
      <input
        value={reason}
        maxLength={REASON_MAX}
        onChange={(e) => setReason(e.target.value)}
        placeholder={t("open_reason")}
        aria-label={t("open_reason")}
        className={`${FIELD} h-8 max-w-[14rem] text-xs`}
      />
      {receipts.map((r) => (
        <span key={r.id} className="flex items-center gap-1">
          <button
            type="button"
            disabled={r.status !== "clean" || reason.trim().length < REASON_MIN}
            onClick={() => void open(r.id)}
            className="text-ojo-gold underline disabled:opacity-50 disabled:no-underline"
          >
            {r.file_name}
          </button>
          {r.status === "pending_scan" && (
            <span className="text-ojo-cream/70">({t("receipt_pending")})</span>
          )}
          {r.status === "pending_scan" && isOwner && (
            <button
              type="button"
              disabled={busy || reason.trim().length < REASON_MIN}
              className="text-ojo-gold underline disabled:opacity-50"
              onClick={() =>
                void run(
                  releaseComplianceReceipt({ id: r.id, note: reason }),
                  t("released")
                )
              }
            >
              {t("release")}
            </button>
          )}
          {r.can_discard && (
            <button
              type="button"
              disabled={busy || reason.trim().length < REASON_MIN}
              className="text-ojo-cream/70 underline disabled:opacity-50"
              onClick={() => void discard(r)}
            >
              {t("discard")}
            </button>
          )}
        </span>
      ))}
    </span>
  );
}
