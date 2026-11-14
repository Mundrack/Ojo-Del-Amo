"use client";

import { useTranslations } from "next-intl";
import { advanceFiling, calculateFiling } from "@/lib/services/compliance";
import { type FilingDetail, type FilingsView } from "@/lib/compliance-pure";
import { ANNUAL_FILING_KINDS } from "@/lib/tax-filings-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import FilingFileForm from "@/components/admin/rrhh/filings/FilingFileForm";
import FilingFileBox from "@/components/admin/rrhh/filings/FilingFileBox";
import FilingReasonActions from "@/components/admin/rrhh/filings/FilingReasonActions";

const BUTTON =
  "h-9 px-4 rounded-full border text-xs disabled:opacity-50 border-ojo-gold/50 text-ojo-gold";

/**
 * Los cuatro ojos de una declaración: RRHH recalcula y revisa; contabilidad
 * aprueba (si no fue quien revisó), genera el archivo cuando lo hay (G14b),
 * la marca presentada con el número y el comprobante y la cierra; una
 * revisada o aprobada se devuelve con motivo y una presentada se corrige
 * con otra versión. La base decide cada paso.
 */
export default function FilingActions({
  data,
  today,
  view,
}: {
  data: FilingDetail;
  today: string;
  view: FilingsView;
}) {
  const t = useTranslations("admin.hr.filings");
  const { busy, run } = useRpcRunner();
  const f = data.filing;
  const hasFile = ANNUAL_FILING_KINDS.includes(f.kind);

  const step = (action: string, done: string) =>
    void run(advanceFiling({ id: f.id, action }), t(done));

  return (
    <div className="space-y-3 print:hidden" data-testid="filing-actions">
      <div className="flex flex-wrap items-end gap-2">
        {f.status === "draft" && data.can_review && (
          <>
            <button
              type="button"
              disabled={busy}
              className={BUTTON}
              onClick={() =>
                void run(
                  calculateFiling({
                    kind: f.kind,
                    legal_entity_id: f.legal_entity_id,
                    period_start: f.period_start,
                    region: f.region,
                  }),
                  t("calculated")
                )
              }
            >
              {t("recalculate")}
            </button>
            <button
              type="button"
              disabled={busy || f.stale || f.blockers.length > 0}
              className={BUTTON}
              onClick={() => step("review", "reviewed")}
            >
              {t("review")}
            </button>
          </>
        )}
        {f.status === "reviewed" && data.can_approve && (
          <button
            type="button"
            disabled={busy || f.reviewed_by_me || f.stale || f.period_end >= today}
            className={BUTTON}
            onClick={() => step("approve", "approved")}
          >
            {t("approve")}
          </button>
        )}
        {f.status === "filed" && data.can_approve && (
          <button
            type="button"
            disabled={busy}
            className={BUTTON}
            onClick={() => step("close", "closed")}
          >
            {t("close")}
          </button>
        )}
      </div>
      {f.status === "reviewed" && f.reviewed_by_me && (
        <p className="text-xs text-ojo-cream/70">{t("four_eyes")}</p>
      )}
      {hasFile && ["approved", "filed", "closed"].includes(f.status) && (
        <FilingFileBox filingId={f.id} storedSha256={f.file_sha256} />
      )}
      {f.status === "approved" && data.can_approve && (
        <FilingFileForm data={data} today={today} />
      )}
      <FilingReasonActions data={data} view={view} />
    </div>
  );
}
