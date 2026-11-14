"use client";

import { useCallback, useState } from "react";
import { RECEIPT_MAX_BYTES, RECEIPT_TYPES } from "@/lib/receipts-pure";
import {
  discardReceipt,
  uploadReceipt,
  type UploadReceiptResult,
} from "@/lib/services/receipts";

export type ReceiptPickError = "receipt_format" | "receipt_too_big";

/**
 * Comprobante de la transferencia (H13a): elegir el archivo (tipo y tamaño
 * como la policy del bucket), subirlo antes de `create_order` y encolarlo
 * para borrar si el pedido se rechaza (docs/03).
 */
export function useReceiptUpload() {
  const [file, setFile] = useState<File | null>(null);
  const [uploading, setUploading] = useState(false);

  const pick = useCallback((candidate: File | null): ReceiptPickError | null => {
    if (!candidate) return null;
    if (!RECEIPT_TYPES.includes(candidate.type)) return "receipt_format";
    if (candidate.size > RECEIPT_MAX_BYTES) return "receipt_too_big";
    setFile(candidate);
    return null;
  }, []);

  const clear = useCallback(() => setFile(null), []);

  const upload = useCallback(async (): Promise<UploadReceiptResult | null> => {
    if (!file) return null;
    setUploading(true);
    try {
      return await uploadReceipt(file);
    } finally {
      setUploading(false);
    }
  }, [file]);

  return { file, uploading, pick, clear, upload, discard: discardReceipt };
}
