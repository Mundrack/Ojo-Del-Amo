"use client";

import { useId } from "react";
import { useTranslations } from "next-intl";
import { Loader2, X } from "lucide-react";
import Dialog from "@/components/ui/Dialog";
import { cn } from "@/lib/utils";

/**
 * Marco común de los modales de Finanzas (H31a): la ventana accesible de
 * `components/ui/Dialog` (foco atrapado, Esc, título enlazado), la cabecera y
 * los estados de carga y de error. El cuerpo solo se pinta con los datos listos.
 */
export default function FinanceModalShell({
  kicker,
  title,
  subtitle,
  titleClassName,
  loading,
  error,
  onClose,
  children,
}: {
  kicker: string;
  title: string;
  subtitle?: string;
  titleClassName?: string;
  loading: boolean;
  error: string | null;
  onClose: () => void;
  children: React.ReactNode;
}) {
  const t = useTranslations("admin.finance.modal");
  const titleId = useId();
  return (
    <Dialog
      open
      onClose={onClose}
      labelledBy={titleId}
      panelClassName="w-full md:max-w-3xl bg-ojo-charcoal border-t md:border border-ojo-line rounded-t-3xl md:rounded-3xl max-h-[92svh] flex flex-col"
    >
      <div className="flex items-center justify-between p-5 md:p-6 border-b border-ojo-line flex-none">
        <div className="min-w-0">
          <p className="text-[10px] tracking-[0.3em] uppercase text-ojo-gold">{kicker}</p>
          <p
            id={titleId}
            className={cn("font-display text-ojo-cream mt-1", titleClassName)}
          >
            {title}
          </p>
          {subtitle && <p className="text-[11px] text-ojo-cream/65 mt-0.5">{subtitle}</p>}
        </div>
        <button
          type="button"
          onClick={onClose}
          aria-label={t("close")}
          className="w-9 h-9 rounded-full border border-ojo-line grid place-items-center text-ojo-cream/70 flex-none"
        >
          <X className="w-4 h-4" aria-hidden />
        </button>
      </div>
      <div className="p-5 md:p-6 overflow-y-auto flex-1 space-y-5" aria-busy={loading}>
        {loading ? (
          <div role="status" className="py-16 grid place-items-center text-ojo-cream/70">
            <Loader2 className="w-6 h-6 animate-spin" aria-hidden />
            <span className="sr-only">{t("loading")}</span>
          </div>
        ) : error ? (
          <p
            role="alert"
            className="rounded-xl border border-ojo-ember/50 bg-ojo-ember/10 p-3 text-sm text-ojo-ember"
          >
            {error}
          </p>
        ) : (
          children
        )}
      </div>
    </Dialog>
  );
}
