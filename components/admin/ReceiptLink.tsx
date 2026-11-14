"use client";

import { useState } from "react";
import { ExternalLink, Loader2, Receipt } from "lucide-react";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { signedReceiptUrl } from "@/lib/services/receipt-link";
import { usePanelAccess } from "@/components/admin/PanelAccessProvider";

/**
 * Ver un comprobante de transferencia (H14, D17): el bucket es privado, así
 * que el panel pide una URL firmada de vida corta al hacer clic y la abre
 * en otra pestaña. Nada se enlaza directo a Storage. Lo ve quien confirma
 * los cobros (F-160: la base le abre los comprobantes de su sucursal).
 */
export default function ReceiptLink({ reference }: { reference: string }) {
  const t = useTranslations("admin.orders.card");
  const { can } = usePanelAccess();
  const [busy, setBusy] = useState(false);
  async function open() {
    setBusy(true);
    const url = await signedReceiptUrl(reference);
    setBusy(false);
    if (!url) return toast.error(t("receipt_failed"));
    window.open(url, "_blank", "noopener,noreferrer");
  }
  if (!can("payments.confirm")) return null;
  return (
    <button
      type="button"
      onClick={open}
      disabled={busy}
      className="mt-2 inline-flex items-center gap-2 text-xs text-ojo-gold hover:underline disabled:opacity-50"
    >
      {busy ? (
        <Loader2 className="w-3.5 h-3.5 animate-spin" />
      ) : (
        <Receipt className="w-3.5 h-3.5" />
      )}
      {t("receipt")}
      <ExternalLink className="w-3 h-3" />
    </button>
  );
}
