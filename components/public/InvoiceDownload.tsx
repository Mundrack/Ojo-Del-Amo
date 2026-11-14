"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { FileText, Loader2 } from "lucide-react";
import { invoiceFileUrl } from "@/lib/services/invoice-files";

/**
 * La factura (o la nota de crédito) de un pedido en Mis pedidos (H27): abre
 * el RIDE con un enlace firmado y de vida corta. La base solo deja leer los
 * comprobantes propios (RLS de electronic_invoices y del bucket invoices).
 */
export default function InvoiceDownload({
  number,
  path,
  creditNote = false,
}: {
  number: string;
  path: string;
  creditNote?: boolean;
}) {
  const t = useTranslations("my_orders");
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);

  async function open() {
    setBusy(true);
    setFailed(false);
    const url = await invoiceFileUrl(path);
    setBusy(false);
    if (url) window.open(url, "_blank", "noopener");
    else setFailed(true);
  }

  return (
    <span className="inline-flex items-center gap-2">
      <button
        type="button"
        onClick={() => void open()}
        disabled={busy}
        className="mt-4 inline-flex items-center gap-1 text-xs text-ojo-gold hover:underline disabled:opacity-50"
        data-testid="invoice-download"
      >
        {busy ? (
          <Loader2 className="w-3 h-3 animate-spin" />
        ) : (
          <FileText className="w-3 h-3" />
        )}
        {t(creditNote ? "credit_note_download" : "invoice_download", { number })}
      </button>
      {failed && (
        <span role="alert" className="mt-4 text-xs text-ojo-ember">
          {t("invoice_failed")}
        </span>
      )}
    </span>
  );
}
