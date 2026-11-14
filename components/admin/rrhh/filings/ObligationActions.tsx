"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import {
  markObligationDone,
  setObligationStatus,
  uploadComplianceReceipt,
} from "@/lib/services/compliance";
import type { Obligation } from "@/lib/compliance-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

const BUTTON =
  "h-8 px-3 rounded-full border text-xs disabled:opacity-50 border-ojo-gold/50 text-ojo-gold";
const REASON_MIN = 5;
const REASON_MAX = 300;
const NOTE_MAX = 500;
const REFERENCE_MAX = 120;

/**
 * «Hecho» (con fecha, referencia, nota y comprobante; obligatorio en las que
 * lo piden), «no aplica» y «reabrir», siempre con motivo. La base valida
 * todo y su mensaje se muestra tal cual.
 */
export default function ObligationActions({
  o,
  today,
}: {
  o: Obligation;
  today: string;
}) {
  const t = useTranslations("admin.hr.filings");
  const { busy, run } = useRpcRunner();
  const [open, setOpen] = useState<"done" | "na" | "reopen" | null>(null);
  const [reason, setReason] = useState("");
  const [uploading, setUploading] = useState(false);
  // El comprobante ya subido: si la base rechaza, el reintento lo usa (ui-5).
  const [uploaded, setUploaded] = useState<string | null>(null);

  async function submitDone(form: HTMLFormElement) {
    const d = new FormData(form);
    const file = d.get("file");
    let receipt = uploaded ?? (String(d.get("receipt_id") ?? "") || null);
    if (!receipt && file instanceof File && file.size > 0) {
      setUploading(true);
      const up = await uploadComplianceReceipt({ obligation_id: o.id }, file);
      setUploading(false);
      if (!up.ok) {
        return void toast.error(
          up.message ?? t(up.error === "not_deployed" ? "not_deployed" : "upload_failed")
        );
      }
      receipt = up.id ?? null;
      setUploaded(receipt);
    }
    const ok = await run(
      markObligationDone({
        id: o.id,
        done_on: String(d.get("done_on") ?? today),
        reference: String(d.get("reference") ?? ""),
        note: String(d.get("note") ?? ""),
        receipt_id: receipt,
      }),
      t("marked_done")
    );
    if (ok) setOpen(null);
  }

  if (o.status !== "pending") {
    return open === "reopen" ? (
      <div className="flex flex-wrap items-end gap-2">
        <input
          value={reason}
          maxLength={REASON_MAX}
          onChange={(e) => setReason(e.target.value)}
          placeholder={t("reason")}
          aria-label={t("reason")}
          className={`${FIELD} max-w-sm`}
        />
        <button
          type="button"
          disabled={busy || reason.trim().length < REASON_MIN}
          className={BUTTON}
          onClick={() =>
            void run(
              setObligationStatus({ id: o.id, action: "reopen", reason }),
              t("reopened")
            )
          }
        >
          {t("reopen")}
        </button>
      </div>
    ) : (
      <button type="button" className={BUTTON} onClick={() => setOpen("reopen")}>
        {t("reopen")}
      </button>
    );
  }

  return (
    <div className="space-y-2">
      <div className="flex flex-wrap gap-2">
        <button type="button" className={BUTTON} onClick={() => setOpen("done")}>
          {t("mark_done")}
        </button>
        <button type="button" className={BUTTON} onClick={() => setOpen("na")}>
          {t("not_applicable")}
        </button>
      </div>
      {open === "done" && (
        <form
          className="grid gap-2 sm:grid-cols-2"
          data-testid="obligation-done"
          onSubmit={(ev) => {
            ev.preventDefault();
            void submitDone(ev.currentTarget);
          }}
        >
          {o.has_filing && (
            <p className="sm:col-span-2 text-xs text-ojo-cream/70">
              {t("outside_filing_hint")}
            </p>
          )}
          <label className="text-xs text-ojo-cream/70">
            {t("done_date")}
            <input
              name="done_on"
              type="date"
              max={today}
              defaultValue={today}
              className={FIELD}
            />
          </label>
          <label className="text-xs text-ojo-cream/70">
            {t("reference")}
            <input name="reference" maxLength={REFERENCE_MAX} className={FIELD} />
          </label>
          <label className="text-xs text-ojo-cream/70 sm:col-span-2">
            {t("note")}
            <input name="note" maxLength={NOTE_MAX} className={FIELD} />
          </label>
          {o.receipts.length > 0 && (
            <label className="text-xs text-ojo-cream/70">
              {t("existing_receipt")}
              <select
                name="receipt_id"
                className={FIELD}
                defaultValue={o.receipts.at(-1)?.id}
              >
                <option value="">{t("no_receipt")}</option>
                {o.receipts.map((r) => (
                  <option key={r.id} value={r.id}>
                    {r.file_name}
                  </option>
                ))}
              </select>
            </label>
          )}
          <label className="text-xs text-ojo-cream/70">
            {o.receipt_required ? t("receipt_required") : t("receipt_optional")}
            <input
              name="file"
              type="file"
              accept="application/pdf,image/jpeg,image/png"
              className="text-xs text-ojo-cream/70"
            />
          </label>
          <div className="sm:col-span-2">
            <button type="submit" disabled={busy || uploading} className={BUTTON}>
              {uploading ? t("uploading") : t("confirm_done")}
            </button>
          </div>
        </form>
      )}
      {open === "na" && (
        <div className="flex flex-wrap items-end gap-2">
          <input
            value={reason}
            maxLength={REASON_MAX}
            onChange={(e) => setReason(e.target.value)}
            placeholder={t("reason")}
            aria-label={t("reason")}
            className={`${FIELD} max-w-sm`}
          />
          <button
            type="button"
            disabled={busy || reason.trim().length < REASON_MIN}
            className={BUTTON}
            onClick={() =>
              void run(
                setObligationStatus({ id: o.id, action: "not_applicable", reason }),
                t("marked_not_applicable")
              )
            }
          >
            {t("confirm_not_applicable")}
          </button>
        </div>
      )}
    </div>
  );
}
