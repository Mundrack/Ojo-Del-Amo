"use client";

import { Printer } from "lucide-react";

/** Abre el diálogo de impresión del navegador (también «Guardar como PDF»). */
export default function PrintButton({ label }: { label: string }) {
  return (
    <button
      type="button"
      onClick={() => window.print()}
      className="inline-flex items-center gap-2 h-10 px-5 rounded-full bg-ojo-gold text-ojo-black text-sm font-medium print:hidden"
    >
      <Printer className="w-4 h-4" /> {label}
    </button>
  );
}
