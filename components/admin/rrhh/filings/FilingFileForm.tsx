"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { advanceFiling, uploadComplianceReceipt } from "@/lib/services/compliance";
import type { FilingDetail } from "@/lib/compliance-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

const BUTTON =
  "h-9 px-4 rounded-full border text-xs disabled:opacity-50 border-ojo-gold/50 text-ojo-gold";
const NOTE_MAX = 500;
const REFERENCE_MIN = 3;
const REFERENCE_MAX = 120;

/**
 * Marcar presentada una declaración aprobada: la fecha, el número, el
 * comprobante y, en el IESS, lo que dice su comprobante (si no cuadra, con
 * nota). Si la base rechaza después de subir el archivo, el reintento usa
 * el mismo comprobante (no sube otra copia, ui-5).
 */
export default function FilingFileForm({
  data,
  today,
}: {
  data: FilingDetail;
  today: string;
}) {
  const t = useTranslations("admin.hr.filings");
  const router = useRouter();
  const { busy, run } = useRpcRunner();
  const [uploading, setUploading] = useState(false);
  const [uploaded, setUploaded] = useState<string | null>(null);
  const f = data.filing;
  const iess = f.kind === "iess_contributions";

  async function file(form: HTMLFormElement) {
    const d = new FormData(form);
    const upload = d.get("file");
    let receipt = uploaded ?? (String(d.get("receipt_id") ?? "") || null);
    if (!receipt && upload instanceof File && upload.size > 0) {
      setUploading(true);
      const up = await uploadComplianceReceipt({ filing_id: f.id }, upload);
      setUploading(false);
      if (!up.ok) {
        return void toast.error(
          up.message ?? t(up.error === "not_deployed" ? "not_deployed" : "upload_failed")
        );
      }
      receipt = up.id ?? null;
      setUploaded(receipt);
    }
    const done = await run(
      advanceFiling({
        id: f.id,
        action: "file",
        filed_on: String(d.get("filed_on") ?? today),
        reference: String(d.get("reference") ?? ""),
        note: String(d.get("note") ?? ""),
        receipt_id: receipt,
        declared: iess
          ? {
              contributions: String(d.get("contributions") ?? ""),
              reserve_funds: String(d.get("reserve_funds") ?? ""),
            }
          : {},
      }),
      t("filed")
    );
    // Rechazada: la lista de comprobantes ya trae el que se subió.
    if (!done) router.refresh();
  }

  return (
    <form
      className="grid gap-2 sm:grid-cols-3"
      data-testid="filing-file"
      onSubmit={(ev) => {
        ev.preventDefault();
        void file(ev.currentTarget);
      }}
    >
      <label className="text-xs text-ojo-cream/70">
        {t("filed_on")}
        <input
          name="filed_on"
          type="date"
          min={f.opens_on && f.opens_on > f.period_end ? f.opens_on : f.period_end}
          max={today}
          defaultValue={today}
          className={FIELD}
        />
      </label>
      <label className="text-xs text-ojo-cream/70">
        {t("filed_reference")}
        <input
          name="reference"
          required
          minLength={REFERENCE_MIN}
          maxLength={REFERENCE_MAX}
          className={FIELD}
        />
      </label>
      {uploaded || data.receipts.length > 0 ? (
        <label className="text-xs text-ojo-cream/70">
          {t("existing_receipt")}
          <select
            name="receipt_id"
            className={FIELD}
            defaultValue={uploaded ?? data.receipts.at(-1)?.id}
          >
            {data.receipts.map((r) => (
              <option key={r.id} value={r.id}>
                {r.file_name}
              </option>
            ))}
          </select>
        </label>
      ) : (
        <label className="text-xs text-ojo-cream/70">
          {t("receipt_required")}
          <input
            name="file"
            type="file"
            required
            accept="application/pdf,image/jpeg,image/png"
            className="text-xs text-ojo-cream/70"
          />
        </label>
      )}
      {iess && (
        <>
          <label className="text-xs text-ojo-cream/70">
            {t("declared_contributions")}
            <input
              name="contributions"
              type="number"
              min="0"
              step="0.01"
              required
              className={FIELD}
            />
          </label>
          <label className="text-xs text-ojo-cream/70">
            {t("declared_reserve_funds")}
            <input
              name="reserve_funds"
              type="number"
              min="0"
              step="0.01"
              className={FIELD}
            />
          </label>
        </>
      )}
      <label className="text-xs text-ojo-cream/70 sm:col-span-3">
        {t("filed_note")}
        <input name="note" maxLength={NOTE_MAX} className={FIELD} />
      </label>
      <div className="sm:col-span-3">
        <button type="submit" disabled={busy || uploading} className={BUTTON}>
          {uploading ? t("uploading") : t("mark_filed")}
        </button>
      </div>
    </form>
  );
}
