"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Send } from "lucide-react";
import { toast } from "sonner";
import { sendPendingInvoices } from "@/lib/services/sri";
import { PRIMARY } from "@/components/admin/branches/ui";

/**
 * Vueltas como máximo por clic: cada una manda una tanda (5 facturas,
 * docs/22 §3.8), así que un clic cubre 100. Lo que quede lo toma el reloj.
 */
const MAX_ROUNDS = 20;

/**
 * «Confirmar envío al SRI» (3.2): manda ahora todo lo pendiente, de tanda en
 * tanda, y muestra el avance. No es una aprobación previa: el SRI autoriza
 * cada factura, y sin este botón el reloj las manda igual cada minuto. Se
 * para si el SRI no responde o no hay firma vigente (`stalled`). La base
 * decide quién puede (el dueño o invoices.send sin caja).
 */
export default function ConfirmSendButton() {
  const t = useTranslations("admin.invoicing.send");
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [done, setDone] = useState(0);

  async function sendAll() {
    setBusy(true);
    setDone(0);
    let sent = 0;
    for (let round = 0; round < MAX_ROUNDS; round++) {
      const r = await sendPendingInvoices();
      if (!r.ok) {
        toast.error(
          r.message ?? t(r.error === "not_deployed" ? "not_deployed" : "failed")
        );
        break;
      }
      sent += r.processed ?? 0;
      setDone(sent);
      if (r.stalled) {
        toast.warning(t("stalled"));
        break;
      }
      if (!(Number(r.remaining) > 0)) {
        toast.success(sent > 0 ? t("done", { count: sent }) : t("none"));
        break;
      }
    }
    setBusy(false);
    router.refresh();
  }

  return (
    <div className="space-y-1">
      <button
        type="button"
        onClick={() => void sendAll()}
        disabled={busy}
        className={PRIMARY}
        data-testid="confirm-send"
      >
        {busy ? (
          <Loader2 className="w-4 h-4 animate-spin" aria-hidden />
        ) : (
          <Send className="w-4 h-4" aria-hidden />
        )}
        {t("button")}
      </button>
      <p className="text-xs text-ojo-cream/70" aria-live="polite">
        {busy ? t("progress", { count: done }) : t("hint")}
      </p>
    </div>
  );
}
