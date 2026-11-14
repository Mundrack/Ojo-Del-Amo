"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Send } from "lucide-react";
import { toast } from "sonner";
import { issueCreditNote } from "@/lib/services/sri";
import { failureMessage } from "@/lib/services/settings";

/**
 * Emite una nota de crédito de una factura autorizada (H27) con su motivo; la
 * base la manda al SRI en el acto (3.2). Con `requestId` (P6b) acredita lo de
 * esa solicitud (un plato quitado, solo sus líneas); con `invoiceId`, todo lo
 * que quede de la factura. La base decide si se puede (issue_credit_note):
 * el dueño o quien envía al SRI, factura autorizada, no a consumidor final y
 * sin pasar el total de la factura.
 */
export default function CreditNoteForm({
  invoiceId,
  requestId,
  defaultReason = "",
  onDone,
}: {
  invoiceId?: string;
  requestId?: string;
  defaultReason?: string;
  onDone?: () => void;
}) {
  const t = useTranslations("admin.config.invoicing");
  const tu = useTranslations("admin.invoicing");
  const router = useRouter();
  const [busy, setBusy] = useState(false);

  async function submit(form: HTMLFormElement) {
    const reason = String(new FormData(form).get("reason") ?? "");
    setBusy(true);
    const issued = await issueCreditNote(
      requestId
        ? { request_id: requestId, reason }
        : { invoice_id: invoiceId ?? "", reason }
    );
    const failure = failureMessage(issued);
    if (failure) {
      setBusy(false);
      return toast.error(failure);
    }
    const result = issued.result as { number?: string } | null;
    setBusy(false);
    // 3.2: la base la manda al SRI en el acto (sri_dispatch_now); su estado
    // se ve en la lista al refrescar.
    toast.success(tu("credit_issued_sent", { number: String(result?.number ?? "") }));
    onDone?.();
    router.refresh();
  }

  return (
    <form
      className="flex w-full flex-wrap items-center gap-2"
      data-testid="credit-note-form"
      onSubmit={(ev) => {
        ev.preventDefault();
        void submit(ev.currentTarget);
      }}
    >
      <input
        name="reason"
        required
        minLength={3}
        maxLength={300}
        defaultValue={defaultReason}
        placeholder={t("credit_reason")}
        aria-label={t("credit_reason")}
        className="h-9 min-w-0 flex-1 rounded-xl border border-ojo-line bg-transparent px-3 text-sm text-ojo-cream focus:border-ojo-gold focus:outline-none"
      />
      <button
        type="submit"
        disabled={busy}
        className="inline-flex items-center gap-1.5 rounded-full border border-ojo-gold/50 px-3 py-1.5 text-xs text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50"
      >
        {busy ? (
          <Loader2 className="h-3.5 w-3.5 animate-spin" />
        ) : (
          <Send className="h-3.5 w-3.5" />
        )}
        {t("credit_issue")}
      </button>
    </form>
  );
}
