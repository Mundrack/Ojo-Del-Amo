"use client";

import { useEffect } from "react";
import Link from "next/link";
import { useTranslations } from "next-intl";
import { logError } from "@/lib/log";

/**
 * Error inesperado en una página (H04): mensaje en el idioma del visitante,
 * botón para reintentar y enlace al inicio, en vez de la pantalla en blanco o
 * el error de Next en inglés. El registro no lleva datos personales.
 */
export default function ErrorPage({
  error,
  reset,
}: {
  error: Error & { digest?: string };
  reset: () => void;
}) {
  const t = useTranslations("error_page");

  useEffect(() => {
    logError("pagina", error);
  }, [error]);

  return (
    <main className="relative z-[2] min-h-[70vh] grid place-items-center px-5 py-24 text-center">
      <div className="max-w-xl">
        <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">{t("kicker")}</p>
        <h1 className="mt-6 font-display text-4xl md:text-5xl text-ojo-cream leading-[1.05]">
          {t("title")}
        </h1>
        <p className="mt-6 text-lg text-ojo-cream/70">{t("text")}</p>
        <div className="mt-10 flex flex-wrap justify-center gap-4">
          <button
            type="button"
            onClick={reset}
            className="inline-flex items-center rounded-full bg-ojo-gold text-ojo-black px-8 py-4 font-medium hover:bg-ojo-gold-soft transition-all"
          >
            {t("retry")}
          </button>
          <Link
            href="/"
            className="inline-flex items-center rounded-full border border-ojo-line hover:border-ojo-gold text-ojo-cream px-8 py-4 transition-all hover:bg-ojo-gold/5"
          >
            {t("home")}
          </Link>
        </div>
      </div>
    </main>
  );
}
