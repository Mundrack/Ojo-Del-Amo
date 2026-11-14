"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { RotateCcw } from "lucide-react";
import VoidReasonDialog from "@/components/admin/VoidReasonDialog";
import { reissueInvoice } from "@/lib/services/sri";

/**
 * Emitir de nuevo una factura de producción devuelta o no autorizada
 * (F-166): la base la deja «reemplazada» y prepara otra para el mismo pedido
 * con el siguiente número; el motivo queda en la bitácora. Para cuando el
 * SRI no la aceptará aunque se reenvíe (un dato mal escrito, por ejemplo).
 */
export default function ReissueInvoiceButton({
  invoiceId,
  number,
}: {
  invoiceId: string;
  number: string;
}) {
  const t = useTranslations("admin.config.invoicing");
  const router = useRouter();
  const [open, setOpen] = useState(false);
  return (
    <>
      <button
        type="button"
        onClick={() => setOpen(true)}
        className="inline-flex items-center gap-1.5 rounded-full border border-ojo-ember/50 px-3 py-1.5 text-xs text-ojo-ember hover:bg-ojo-ember/10"
        aria-label={t("reissue_title", { number })}
      >
        <RotateCcw className="w-3.5 h-3.5" aria-hidden />
        {t("reissue")}
      </button>
      <VoidReasonDialog
        open={open}
        onClose={() => {
          setOpen(false);
          router.refresh();
        }}
        title={t("reissue_title", { number })}
        hint={t("reissue_hint")}
        confirmLabel={t("reissue")}
        onVoid={(reason) => reissueInvoice(invoiceId, reason)}
      />
    </>
  );
}
