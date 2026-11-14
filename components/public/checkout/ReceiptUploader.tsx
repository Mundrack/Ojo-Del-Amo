"use client";

import { useRef } from "react";
import { useTranslations } from "next-intl";
import { Camera, Check, Image as ImageIcon, Upload } from "lucide-react";
import { toast } from "sonner";
import { RECEIPT_MAX_MB } from "@/lib/receipts-pure";
import type { useReceiptUpload } from "@/lib/order-flow/use-receipt-upload";

/**
 * Elegir el comprobante de la transferencia. Inputs separados: «solo
 * imágenes» hace que el celular abra la galería (donde vive la captura);
 * si se mezcla con PDF, Android abre el gestor de archivos genérico. Desde
 * 6.4, «Tomar foto» abre la cámara (`capture`; en la PC elige un archivo).
 */
export default function ReceiptUploader({
  receipt,
}: {
  receipt: ReturnType<typeof useReceiptUpload>;
}) {
  const t = useTranslations("checkout");
  const galleryInputRef = useRef<HTMLInputElement>(null);
  const pdfInputRef = useRef<HTMLInputElement>(null);
  const cameraInputRef = useRef<HTMLInputElement>(null);

  function onPick(e: React.ChangeEvent<HTMLInputElement>) {
    const f = e.target.files?.[0] ?? null;
    e.target.value = "";
    const error = receipt.pick(f);
    if (error === "receipt_format") toast.error(t("receipt_format"));
    if (error === "receipt_too_big")
      toast.error(t("receipt_too_big", { mb: RECEIPT_MAX_MB }));
  }

  return (
    <div>
      <span className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block flex items-center gap-1">
        <Upload className="w-3 h-3" /> {t("receipt_label")}
      </span>
      <input
        ref={galleryInputRef}
        type="file"
        accept="image/*"
        className="hidden"
        onChange={onPick}
        data-testid="receipt-input"
      />
      <input
        ref={cameraInputRef}
        type="file"
        accept="image/*"
        capture="environment"
        className="hidden"
        onChange={onPick}
      />
      <input
        ref={pdfInputRef}
        type="file"
        accept="application/pdf"
        className="hidden"
        onChange={onPick}
      />
      <div className="mt-1 rounded-2xl border-2 border-dashed border-ojo-line p-4">
        {receipt.file ? (
          <div className="flex items-center justify-between gap-2">
            <p className="text-sm text-ojo-ok flex items-center gap-1.5 min-w-0">
              <Check className="w-4 h-4 flex-none" />
              <span className="truncate">{receipt.file.name}</span>
            </p>
            <button
              type="button"
              onClick={receipt.clear}
              className="text-xs text-ojo-cream/70 hover:text-ojo-cream underline flex-none"
            >
              {t("change")}
            </button>
          </div>
        ) : (
          <>
            <button
              type="button"
              onClick={() => galleryInputRef.current?.click()}
              className="w-full h-12 rounded-full bg-ojo-gold/15 border border-ojo-gold/40 text-ojo-gold font-medium flex items-center justify-center gap-2 hover:bg-ojo-gold/25 transition-colors"
            >
              <ImageIcon className="w-4 h-4" /> {t("upload_gallery")}
            </button>
            <button
              type="button"
              onClick={() => cameraInputRef.current?.click()}
              className="mt-2 w-full h-11 rounded-full border border-ojo-line text-ojo-cream/80 font-medium flex items-center justify-center gap-2 hover:border-ojo-gold/50 hover:text-ojo-gold transition-colors"
            >
              <Camera className="w-4 h-4" /> {t("take_photo")}
            </button>
            <button
              type="button"
              onClick={() => pdfInputRef.current?.click()}
              className="mt-2 w-full text-xs text-ojo-cream/70 hover:text-ojo-gold underline"
            >
              {t("upload_pdf")}
            </button>
          </>
        )}
      </div>
      <p className="mt-2 text-[11px] text-ojo-cream/70">
        {t("receipt_hint", { mb: RECEIPT_MAX_MB })}
      </p>
    </div>
  );
}
