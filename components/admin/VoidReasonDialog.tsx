"use client";

import { useId, useState } from "react";
import { useTranslations } from "next-intl";
import { Ban, Loader2 } from "lucide-react";
import { toast } from "sonner";
import Dialog from "@/components/ui/Dialog";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { BUTTON, DANGER } from "@/components/admin/branches/ui";
import type { ServiceResult } from "@/lib/services/settings";

/** Los límites del motivo, los mismos que valida la base (R6b-2). */
export const VOID_REASON_MIN = 3;
export const VOID_REASON_MAX = 300;

/**
 * Anular con motivo (R6, R6b-2): nada se borra; lo anulado queda con su
 * motivo y su huella en la bitácora. La base valida el motivo y responde el
 * mensaje que se muestra tal cual (por ejemplo, si el stock se devolvió).
 */
export default function VoidReasonDialog({
  open,
  onClose,
  title,
  hint,
  confirmLabel,
  onVoid,
}: {
  open: boolean;
  onClose: () => void;
  title: string;
  hint: string;
  confirmLabel: string;
  onVoid: (reason: string) => Promise<ServiceResult>;
}) {
  const t = useTranslations("admin.void");
  const { busy, run } = useRpcRunner();
  const titleId = useId();
  const reasonId = useId();
  const [reason, setReason] = useState("");
  const ready = reason.trim().length >= VOID_REASON_MIN;

  async function submit() {
    const done = await run(onVoid(reason.trim()));
    if (!done) return;
    // El mensaje de la base dice qué pasó (el stock devuelto, por ejemplo).
    if (typeof done.message === "string") toast.success(done.message);
    setReason("");
    onClose();
  }

  return (
    <Dialog
      open={open}
      onClose={onClose}
      labelledBy={titleId}
      variant="dialog"
      panelClassName="w-full max-w-md bg-ojo-charcoal border border-ojo-line rounded-3xl p-5 md:p-6"
    >
      <h2 id={titleId} className="font-display text-xl text-ojo-cream">
        {title}
      </h2>
      <p className="mt-1 text-xs text-ojo-cream/70">{hint}</p>
      <form
        className="mt-4 space-y-4"
        onSubmit={(ev) => {
          ev.preventDefault();
          if (ready) void submit();
        }}
      >
        <div>
          <label htmlFor={reasonId} className={LABEL}>
            {t("reason")}
          </label>
          <textarea
            id={reasonId}
            value={reason}
            onChange={(ev) => setReason(ev.target.value)}
            required
            minLength={VOID_REASON_MIN}
            maxLength={VOID_REASON_MAX}
            rows={3}
            placeholder={t("reason_placeholder")}
            className={`${FIELD} h-auto py-2`}
            data-testid="void-reason"
          />
        </div>
        <div className="flex flex-wrap justify-end gap-2 border-t border-ojo-line/60 pt-4">
          <button type="button" onClick={onClose} className={BUTTON}>
            {t("cancel")}
          </button>
          <button
            type="submit"
            disabled={busy || !ready}
            className={DANGER}
            data-testid="void-confirm"
          >
            {busy ? (
              <Loader2 className="w-4 h-4 animate-spin" aria-hidden />
            ) : (
              <Ban className="w-3.5 h-3.5" aria-hidden />
            )}
            {confirmLabel}
          </button>
        </div>
      </form>
    </Dialog>
  );
}
