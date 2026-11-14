"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { Download } from "lucide-react";
import { exportPayrollRun } from "@/lib/services/rrhh";
import { CONTRACT_TYPES } from "@/lib/rrhh-pure";
import type { PayrollRunExport, PayrollStatus } from "@/lib/payroll-pure";
import {
  buildPayrollCsv,
  PAYROLL_CSV_COLUMNS,
  PAYROLL_CSV_REASON_MAX as REASON_MAX,
  PAYROLL_CSV_REASON_MIN as REASON_MIN,
  payrollCsvFileName,
  type PayrollCsvLabels,
} from "@/lib/payroll-csv-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

/** Para que Excel abra el archivo como UTF-8 (las tildes y la «ñ»). */
const BOM = "\uFEFF";

/**
 * «Descargar rol general (CSV)» (D54): la nómina del mes con una fila por
 * persona y todos sus rubros, para el contador. Pide para qué (lleva las
 * cédulas y los sueldos de todos) y la base lo deja en la bitácora; el
 * archivo se arma con lo que devuelve la base (también el gasto del mes de
 * los décimos) y, si la base dice que no, se muestra su mensaje tal cual.
 */
export default function PayrollCsvButton({
  runId,
  disabled,
}: {
  runId: string;
  /** La nómina está «vieja»: la base no la entrega hasta recalcularla. */
  disabled: boolean;
}) {
  const t = useTranslations("admin.hr.payroll");
  const tf = useTranslations("admin.hr.form");
  const { busy, run } = useRpcRunner();
  const [reason, setReason] = useState("");

  function labels(status: PayrollStatus): PayrollCsvLabels {
    return {
      columns: Object.fromEntries(
        PAYROLL_CSV_COLUMNS.map((c) => [c, t(`csv.columns.${c}`)])
      ) as PayrollCsvLabels["columns"],
      status: t(`status.${status}`),
      contract: Object.fromEntries(CONTRACT_TYPES.map((c) => [c, tf(`contract.${c}`)])),
      idType: { cedula: tf("cedula"), pasaporte: tf("passport") },
      total: t("csv.total"),
      totalByRuc: t("csv.total_by_ruc"),
    };
  }

  async function download() {
    const result = await run(exportPayrollRun(runId, reason), undefined, {
      refresh: false,
    });
    if (!result) return;
    const data = result as unknown as PayrollRunExport;
    const csv = buildPayrollCsv(data.slips, labels(data.run.status));
    const url = URL.createObjectURL(
      new Blob([BOM + csv], { type: "text/csv;charset=utf-8" })
    );
    const a = document.createElement("a");
    a.href = url;
    a.download = payrollCsvFileName(
      t("csv.file_prefix"),
      data.run.period,
      t(`csv.file_status.${data.run.status}`)
    );
    a.click();
    URL.revokeObjectURL(url);
    setReason("");
    toast.success(t("csv.downloaded"));
  }

  return (
    <div className="space-y-2 text-xs">
      <div className="flex flex-wrap items-center gap-2">
        <input
          value={reason}
          maxLength={REASON_MAX}
          onChange={(e) => setReason(e.target.value)}
          placeholder={t("csv.reason")}
          aria-label={t("csv.reason")}
          className={`${FIELD} max-w-xs`}
        />
        <button
          type="button"
          data-testid="payroll-csv"
          disabled={disabled || busy || reason.trim().length < REASON_MIN}
          onClick={() => void download()}
          className="inline-flex h-9 items-center gap-1.5 rounded-full border border-ojo-gold/50 px-4 text-xs text-ojo-gold disabled:opacity-50"
        >
          <Download className="w-4 h-4" aria-hidden />
          {busy ? t("csv.preparing") : t("csv.button")}
        </button>
      </div>
      <p className="text-ojo-cream/70">{t("csv.reason_hint")}</p>
    </div>
  );
}
