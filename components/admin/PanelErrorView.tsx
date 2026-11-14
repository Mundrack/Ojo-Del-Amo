"use client";

import { useEffect } from "react";
import Link from "next/link";
import { useTranslations } from "next-intl";
import { AlertTriangle, RotateCw } from "lucide-react";
import { logError } from "@/lib/log";

/**
 * Pantalla de error del panel (H06d): sin `error.message` ni `digest` a la
 * vista (pueden traer nombres de tablas o datos), con reintentar y vuelta al
 * inicio del panel. El registro va por `logError` (hallazgos rutas-errores-2
 * y -12 de docs/26). La usan `app/admin/(panel)/error.tsx` y `finanzas/error.tsx`.
 */
export default function PanelErrorView({
  scope,
  error,
  reset,
}: {
  scope: string;
  error: Error & { digest?: string };
  reset: () => void;
}) {
  const t = useTranslations("admin.errors");

  useEffect(() => {
    logError(scope, error);
  }, [scope, error]);

  return (
    <div className="card-elevated rounded-3xl p-8 border-ojo-ember/40" role="alert">
      <div className="flex items-start gap-4">
        <div className="w-11 h-11 rounded-2xl bg-ojo-ember/10 border border-ojo-ember/40 grid place-items-center text-ojo-ember flex-none">
          <AlertTriangle className="w-5 h-5" aria-hidden />
        </div>
        <div className="flex-1 min-w-0">
          <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
          <p className="mt-2 text-sm text-ojo-cream/70">{t("text")}</p>
          <div className="mt-4 flex flex-wrap gap-3">
            <button
              type="button"
              onClick={reset}
              className="inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-4 py-2 text-sm font-medium"
            >
              <RotateCw className="w-4 h-4" aria-hidden /> {t("retry")}
            </button>
            <Link
              href="/admin"
              className="inline-flex items-center rounded-full border border-ojo-line hover:border-ojo-gold text-ojo-cream px-4 py-2 text-sm"
            >
              {t("home")}
            </Link>
          </div>
        </div>
      </div>
    </div>
  );
}
