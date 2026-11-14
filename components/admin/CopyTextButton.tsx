"use client";

import { ClipboardCopy } from "lucide-react";
import { toast } from "sonner";

const BUTTON =
  "inline-flex items-center gap-1.5 rounded-full border border-ojo-line hover:border-ojo-gold px-3 py-1.5 text-xs text-ojo-cream/85 disabled:opacity-50 print:hidden";

/**
 * Copia un texto al portapapeles y avisa (D85: el texto listo para pegar en
 * la red). Los textos llegan ya traducidos; si el navegador no deja copiar,
 * lo dice en vez de fallar en silencio.
 */
export default function CopyTextButton({
  text,
  label,
  copied,
  failed,
  testId,
}: {
  text: string;
  label: string;
  copied: string;
  failed: string;
  testId?: string;
}) {
  async function copy() {
    try {
      await navigator.clipboard.writeText(text);
      toast.success(copied);
    } catch {
      toast.error(failed);
    }
  }
  return (
    <button
      type="button"
      onClick={() => void copy()}
      disabled={!text}
      className={BUTTON}
      data-testid={testId}
    >
      <ClipboardCopy className="w-3.5 h-3.5" aria-hidden />
      {label}
    </button>
  );
}
