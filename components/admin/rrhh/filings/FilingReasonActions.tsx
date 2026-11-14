"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { advanceFiling, correctFiling } from "@/lib/services/compliance";
import type { FilingDetail, FilingsView } from "@/lib/compliance-pure";
import { filingHref } from "@/lib/tax-filings-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

const BUTTON =
  "h-9 px-4 rounded-full border text-xs disabled:opacity-50 border-ojo-gold/50 text-ojo-gold";
const RETURN_MIN = 3;
const CORRECT_MIN = 5;
const REASON_MAX = 300;

/**
 * Lo que pide un motivo: devolver una revisada o aprobada, corregir una
 * presentada (otra versión) y descartar una corrección que sigue en
 * borrador (la presentada queda vigente). Al cambiar de declaración, la
 * pantalla se queda en el año de su periodo.
 */
export default function FilingReasonActions({
  data,
  view,
}: {
  data: FilingDetail;
  view: FilingsView;
}) {
  const t = useTranslations("admin.hr.filings");
  const router = useRouter();
  const { busy, run } = useRpcRunner();
  const [reason, setReason] = useState("");
  const f = data.filing;
  const latest = data.versions.at(-1)?.id === f.id;
  const year = f.period_end.slice(0, 4);
  const go = (id: string | undefined) => {
    if (id) router.push(filingHref(view, year, f.kind, id));
  };
  const canReturn = f.status === "reviewed" || f.status === "approved";
  const canCorrect =
    (f.status === "filed" || f.status === "closed") && data.can_review && latest;
  const canDiscard = f.status === "draft" && f.version > 1 && data.can_review;
  if (!canReturn && !canCorrect && !canDiscard) return null;
  return (
    <div className="flex flex-wrap items-end gap-2" data-testid="filing-reason-actions">
      <input
        value={reason}
        maxLength={REASON_MAX}
        onChange={(e) => setReason(e.target.value)}
        placeholder={t("reason")}
        aria-label={t("reason")}
        className={`${FIELD} max-w-sm`}
      />
      {canReturn && (
        <button
          type="button"
          disabled={busy || reason.trim().length < RETURN_MIN}
          className={BUTTON}
          onClick={() =>
            void run(advanceFiling({ id: f.id, action: "return", reason }), t("returned"))
          }
        >
          {t("return")}
        </button>
      )}
      {canCorrect && (
        <button
          type="button"
          disabled={busy || reason.trim().length < CORRECT_MIN}
          className={BUTTON}
          onClick={() =>
            void run(correctFiling({ id: f.id, reason }), t("corrected")).then((r) =>
              go((r as { id?: string } | null)?.id)
            )
          }
        >
          {t("correct")}
        </button>
      )}
      {canDiscard && (
        <button
          type="button"
          disabled={busy || reason.trim().length < RETURN_MIN}
          className={BUTTON}
          onClick={() =>
            void run(
              advanceFiling({ id: f.id, action: "discard", reason }),
              t("discarded_correction")
            ).then((r) => go((r as { id?: string } | null)?.id))
          }
        >
          {t("discard_correction")}
        </button>
      )}
    </div>
  );
}
