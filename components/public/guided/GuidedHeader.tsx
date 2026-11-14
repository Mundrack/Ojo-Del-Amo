"use client";

import { useTranslations } from "next-intl";
import { ChevronLeft } from "lucide-react";
import { cn } from "@/lib/utils";

/**
 * Cabecera del paso (6.1): «Atrás», el título grande, una línea que explica
 * el paso y la barra de avance con «Paso 3 de 7 · La carta».
 */
export default function GuidedHeader({
  title,
  subtitle,
  stepLabel,
  current,
  total,
  onBack,
  wide = false,
}: {
  title: string;
  subtitle?: string;
  stepLabel: string;
  current: number;
  total: number;
  onBack?: () => void;
  /** La carta usa todo el ancho en PC. */
  wide?: boolean;
}) {
  const t = useTranslations("guided");
  return (
    <header
      className={cn("mx-auto w-full px-4 md:px-8", wide ? "max-w-7xl" : "max-w-3xl")}
    >
      <div className="flex items-start gap-3">
        {onBack && (
          <button
            type="button"
            onClick={onBack}
            aria-label={t("back")}
            data-testid="guided-back"
            className="mt-0.5 grid h-11 w-11 flex-none place-items-center rounded-full border border-ojo-line text-ojo-cream/80 transition hover:border-ojo-gold hover:text-ojo-gold active:scale-95"
          >
            <ChevronLeft className="h-5 w-5" aria-hidden />
          </button>
        )}
        <div className="min-w-0 flex-1">
          <h1 className="font-display text-2xl leading-tight text-ojo-cream [overflow-wrap:anywhere] sm:text-3xl md:text-4xl">
            {title}
          </h1>
          {subtitle && (
            <p className="mt-1 text-sm text-ojo-cream/70 [overflow-wrap:anywhere] sm:text-base">
              {subtitle}
            </p>
          )}
        </div>
      </div>
      {total > 1 && (
        <div className="mt-4">
          <div className="flex gap-1" aria-hidden>
            {Array.from({ length: total }, (_, i) => (
              <span
                key={i}
                className={cn(
                  "h-1.5 flex-1 rounded-full",
                  i < current - 1 && "bg-ojo-gold",
                  i === current - 1 && "bg-ojo-gold-soft",
                  i > current - 1 && "bg-ojo-line"
                )}
              />
            ))}
          </div>
          <p className="mt-2 text-xs text-ojo-muted sm:text-sm">
            {t("step_of", { current, total })} ·{" "}
            <span className="text-ojo-gold">{stepLabel}</span>
          </p>
        </div>
      )}
    </header>
  );
}
