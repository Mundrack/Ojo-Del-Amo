"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { Eye, Lock, Trash2 } from "lucide-react";
import { toast } from "sonner";
import { cn, formatDate, formatDateKey } from "@/lib/utils";
import {
  discardEmployeeDocument,
  holdEmployeeDocument,
  openEmployeeDocument,
  releaseEmployeeDocument,
} from "@/lib/services/rrhh-documents";
import type { DocumentsOverview } from "@/lib/rrhh-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

const BUTTON =
  "inline-flex items-center gap-1 rounded-full border px-3 py-1 text-xs disabled:opacity-50";

/**
 * Los documentos de una persona (G10). Cada acción pide una nota o un
 * motivo: abrir (deja huella y dura 60 s), liberar (el dueño, mientras no
 * haya antivirus), retener por un reclamo o descartar lo subido por error
 * (descartar borra el archivo, así que además pregunta, G02b).
 */
export default function DocumentsList({ data }: { data: DocumentsOverview }) {
  const t = useTranslations("admin.hr.documents");
  const locale = useLocale();
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const [note, setNote] = useState("");

  async function open(id: string) {
    const { url, reply } = await openEmployeeDocument(id, note);
    if (!url) return void toast.error(reply.message ?? t("failed"));
    window.open(url, "_blank", "noopener");
  }

  async function discard(id: string) {
    const message = t("discard_confirm");
    if (!(await ask({ message, danger: true, okLabel: t("discard") }))) return;
    await run(discardEmployeeDocument({ id, reason: note }), t("discarded"));
  }

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="documents"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("list_title")}</h2>
      <input
        value={note}
        onChange={(e) => setNote(e.target.value)}
        placeholder={t("note")}
        aria-label={t("note")}
        className={FIELD}
      />
      {data.documents.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <ul className="divide-y divide-ojo-line/60 text-sm">
          {data.documents.map((d) => (
            <li key={d.id} className="py-3 space-y-2" data-document={d.status}>
              <p className="text-ojo-cream/85">
                {d.type} · {d.file_name}
                <span className="block text-xs text-ojo-cream/65">
                  <span
                    className={cn(d.status === "clean" ? "text-ojo-ok" : "text-ojo-gold")}
                  >
                    {t(`statuses.${d.status}`)}
                  </span>
                  {" · "}
                  {formatDate(d.uploaded_at, locale)}
                  {d.medical_from &&
                    ` · ${t("medical", { from: formatDateKey(d.medical_from, locale), days: d.medical_days ?? 0 })}`}
                  {d.valid_until &&
                    ` · ${t("until", { date: formatDateKey(d.valid_until, locale) })}`}
                  {d.legal_hold &&
                    ` · ${t("held", { reason: d.legal_hold_reason ?? "" })}`}
                </span>
              </p>
              <div className="flex flex-wrap gap-2">
                {d.status === "clean" && (
                  <button
                    type="button"
                    onClick={() => void open(d.id)}
                    className={cn(BUTTON, "border-ojo-gold/50 text-ojo-gold")}
                  >
                    <Eye className="w-3.5 h-3.5" /> {t("open")}
                  </button>
                )}
                {d.status === "pending_scan" && data.can_release && (
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() =>
                      void run(releaseEmployeeDocument({ id: d.id, note }), t("released"))
                    }
                    className={cn(BUTTON, "border-ojo-line text-ojo-cream/80")}
                  >
                    {t("release")}
                  </button>
                )}
                <button
                  type="button"
                  disabled={busy}
                  onClick={() =>
                    void run(
                      holdEmployeeDocument({
                        id: d.id,
                        hold: !d.legal_hold,
                        reason: note,
                      }),
                      t("hold_saved")
                    )
                  }
                  className={cn(BUTTON, "border-ojo-line text-ojo-cream/80")}
                >
                  <Lock className="w-3.5 h-3.5" /> {t(d.legal_hold ? "unhold" : "hold")}
                </button>
                {!d.legal_hold && (
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void discard(d.id)}
                    className={cn(
                      BUTTON,
                      "border-ojo-line text-ojo-cream/70 hover:text-ojo-ember"
                    )}
                  >
                    <Trash2 className="w-3.5 h-3.5" /> {t("discard")}
                  </button>
                )}
              </div>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
