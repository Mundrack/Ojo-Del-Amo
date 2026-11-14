"use client";

import { useTranslations } from "next-intl";
import { Download } from "lucide-react";

/** Marca de orden de bytes UTF-8: Excel abre bien las tildes del CSV. */
const UTF8_BOM = "﻿";

/** Un texto ya armado o, en un componente del navegador, la función que lo arma al tocar. */
type Lazy = string | (() => string);
const value = (v: Lazy) => (typeof v === "function" ? v() : v);

/**
 * El único botón «Descargar CSV» del panel (C2 de docs/00; D107): Finanzas,
 * Marketing, Contabilidad e Inventario le pasan el CSV que ya muestran (armado
 * en el servidor) o, desde el navegador, la función que lo arma. Sin CSV o
 * con `disabled`, no descarga.
 */
export default function CsvButton({
  filename,
  csv,
  disabled = typeof csv === "string" && !csv,
}: {
  filename: Lazy;
  csv: Lazy;
  disabled?: boolean;
}) {
  const t = useTranslations("admin.marketing");
  function download() {
    const blob = new Blob([UTF8_BOM + value(csv)], { type: "text/csv;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = value(filename);
    a.click();
    URL.revokeObjectURL(url);
  }
  return (
    <button
      type="button"
      onClick={download}
      disabled={disabled}
      data-testid="csv-download"
      className="inline-flex h-10 items-center gap-2 rounded-full border border-ojo-line px-3 text-xs text-ojo-cream/80 transition-colors hover:border-ojo-gold hover:text-ojo-gold disabled:opacity-50"
    >
      <Download className="h-4 w-4" aria-hidden />
      {t("csv")}
    </button>
  );
}
