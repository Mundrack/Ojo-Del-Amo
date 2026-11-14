"use client";

import { useLocale, useTranslations } from "next-intl";
import { Languages, Loader2, RotateCcw, X } from "lucide-react";
import type { TranslatorStatus } from "@/lib/translate/use-translator";
import type { DishTranslationState } from "./DishTranslationProvider";
import TranslatorStatusText from "./TranslatorStatus";

/**
 * Aviso discreto del traductor de platos (fila 2.4): una tarjeta pequeña en
 * la esquina, que no tapa el panel ni lo bloquea. Dice qué plato y a qué
 * idioma va («Traduciendo «Piña Lamb» al francés… (2 de 6)»), cuánto lleva la
 * descarga del modelo la primera vez, y ofrece «Reintentar» si falló. Se
 * puede cerrar siempre, también mientras traduce (revisión TR-04).
 *
 * Accesibilidad (revisión TR-10): la región `role="status"` está siempre
 * montada (vacía en reposo), así el lector de pantalla anuncia el primer
 * texto; el porcentaje de la descarga va fuera de ella, en una barra
 * `role="progressbar"`, para no anunciar cada punto; un error es `alert`.
 */
const PERCENT_MAX = 100;
const CARD =
  "fixed bottom-4 right-4 z-[60] max-w-sm rounded-2xl border border-ojo-line bg-ojo-charcoal px-4 py-3 text-sm text-ojo-cream shadow-lg print:hidden";

function languageName(uiLocale: string, locale: string): string {
  try {
    return new Intl.DisplayNames([uiLocale], { type: "language" }).of(locale) ?? locale;
  } catch {
    return locale;
  }
}

export default function DishTranslationStatus({
  state,
  engine,
  onRetry,
  onDismiss,
}: {
  state: DishTranslationState;
  engine: TranslatorStatus;
  onRetry: () => void;
  onDismiss: () => void;
}) {
  const t = useTranslations("admin.translate.queue");
  const uiLocale = useLocale();
  const active = state.phase !== "idle";

  let status = "";
  if (state.phase === "working") {
    status = state.locale
      ? t("working", {
          dish: state.dish,
          language: languageName(uiLocale, state.locale),
          index: state.index,
          total: state.total,
        })
      : t("preparing", { dish: state.dish });
  } else if (state.phase === "done") {
    status = [
      state.count > 0 ? t("done", { count: state.count }) : "",
      state.conflicts > 0 ? t("conflicts", { count: state.conflicts }) : "",
      state.foreign > 0 ? t("foreign", { count: state.foreign }) : "",
    ]
      .filter(Boolean)
      .join(" ");
  }

  let alert = "";
  let hint = "";
  if (state.phase === "error") {
    alert = state.dish ? t("error", { dish: state.dish }) : t("error_generic");
    hint = t("later");
  } else if (state.phase === "failed") {
    alert = !state.dish
      ? t("save_generic")
      : state.more > 0
        ? t("save_error_more", { dish: state.dish, more: state.more })
        : t("save_error", { dish: state.dish });
    hint = state.tooLong ? t("too_long") : t("save_later");
  }

  return (
    <div
      className={active ? CARD : undefined}
      data-testid={active ? "dish-translation-status" : undefined}
    >
      <div className={active ? "flex items-start gap-3" : undefined}>
        {active &&
          (state.phase === "working" ? (
            <Loader2
              className="mt-0.5 h-4 w-4 flex-none animate-spin text-ojo-gold"
              aria-hidden
            />
          ) : (
            <Languages className="mt-0.5 h-4 w-4 flex-none text-ojo-gold" aria-hidden />
          ))}
        <div className={active ? "min-w-0 flex-1 space-y-1" : undefined}>
          <p role="status" aria-live="polite">
            {status}
          </p>
          {state.phase === "working" && engine.phase === "loading" && (
            <div
              role="progressbar"
              aria-label={t("download_label")}
              aria-valuemin={0}
              aria-valuemax={PERCENT_MAX}
              aria-valuenow={engine.percent ?? 0}
              className="text-xs text-ojo-muted"
            >
              <TranslatorStatusText status={engine} />
            </div>
          )}
          {alert && (
            <div role="alert" className="space-y-1">
              <p className="text-ojo-danger">{alert}</p>
              <p className="text-xs text-ojo-muted">{hint}</p>
            </div>
          )}
          {alert && (
            <button
              type="button"
              onClick={onRetry}
              className="mt-1 inline-flex items-center gap-1.5 rounded-lg border border-ojo-gold/40 px-3 py-1.5 text-xs text-ojo-gold hover:bg-ojo-gold/10"
            >
              <RotateCcw className="h-3.5 w-3.5" aria-hidden /> {t("retry")}
            </button>
          )}
        </div>
        {active && (
          <button
            type="button"
            onClick={onDismiss}
            aria-label={t("dismiss")}
            className="grid h-7 w-7 flex-none place-items-center rounded-full text-ojo-muted hover:text-ojo-cream"
          >
            <X className="h-3.5 w-3.5" aria-hidden />
          </button>
        )}
      </div>
    </div>
  );
}
