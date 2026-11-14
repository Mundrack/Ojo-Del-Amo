"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { CloudCog, Loader2, RotateCcw, Zap } from "lucide-react";
import { useConfirm } from "@/lib/use-confirm";
import { formatMoney } from "@/lib/utils";
import type { ServiceResult } from "@/lib/services/settings";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import FieldMessage from "@/components/admin/FieldMessage";
import { useFieldErrors } from "@/lib/use-field-errors";
import {
  retryFailedTranslations,
  setTranslationCap,
  setTranslationEngine,
  translateQueueNow,
  type QueueRunResult,
  type RetryResult,
} from "@/lib/services/translation";
import {
  parseCapInput,
  TRANSLATION_CAP_MAX_USD,
  type TranslationQueueStatus,
} from "@/lib/translation-queue-pure";

/** Lo gastado en traducir es de milésimas: se muestra con cuatro decimales. */
const USD_DECIMALS = 4;
type Busy = "engine" | "retry" | "now" | "cap";

/**
 * Configuración → Idiomas, la traducción en el servidor (B7.8, Q-B7.1): la
 * enciende o la apaga el dueño (con el motor del navegador, el de fábrica,
 * no hay cola), muestra cómo va la cola y el gasto del mes contra su tope
 * propio, y deja reintentar lo que falló o traducir ya sin esperar a la
 * tarea de cada 5 minutos. Todo lo valida la base; los mensajes son suyos.
 * Un tope que no sirve marca su campo y deja el aviso debajo (B9.4).
 */
export default function ServerTranslationCard({
  status,
}: {
  status: TranslationQueueStatus | null;
}) {
  const t = useTranslations("admin.config.languages.server");
  const locale = useLocale();
  const ask = useConfirm();
  const { busy: running, run: runRpc } = useRpcRunner();
  /** Qué botón corre ahora (el del spinner). */
  const [kind, setKind] = useState<Busy>("engine");
  const busy = running ? kind : null;
  const [cap, setCap] = useState(status ? String(status.monthCap) : "");
  const errors = useFieldErrors();
  const usd = (n: number) => formatMoney(n, locale, USD_DECIMALS);

  if (!status)
    return (
      <div className="card-elevated rounded-3xl p-6 md:p-8">
        <p role="alert" className="text-sm text-ojo-danger">
          {t("load_error")}
        </p>
      </div>
    );
  const on = status.engine === "ai";

  /** Corre una acción con `useRpcRunner`: el mensaje de la base si falla, la recarga si sale bien. */
  function run(which: Busy, action: Promise<ServiceResult>, success?: string) {
    setKind(which);
    return runRpc(action, success);
  }

  async function toggle() {
    const message = t("confirm_on", { cap: usd(status!.monthCap) });
    if (!on && !(await ask({ message, okLabel: t("turn_on") }))) return;
    await run(
      "engine",
      setTranslationEngine(on ? "browser_free" : "ai"),
      on ? t("turned_off") : t("turned_on")
    );
  }

  async function saveCap() {
    errors.clear();
    const value = parseCapInput(cap);
    if (value === null)
      return errors.show("cap", t("cap_invalid", { max: usd(TRANSLATION_CAP_MAX_USD) }));
    await run("cap", setTranslationCap(value), t("cap_saved"));
  }

  async function retry() {
    const result = (await run("retry", retryFailedTranslations())) as RetryResult | null;
    if (result) toast.success(t("retried", { count: result.retried ?? 0 }));
  }

  async function now() {
    const result = (await run("now", translateQueueNow())) as QueueRunResult | null;
    if (result) toast.success(t("now_done", { count: result.done ?? 0 }));
  }

  const button =
    "inline-flex items-center gap-2 rounded-xl border border-ojo-line px-4 py-2 text-sm text-ojo-cream hover:border-ojo-gold disabled:opacity-60";
  return (
    <div
      className="card-elevated rounded-3xl p-6 md:p-8 space-y-4"
      data-testid="server-translation"
    >
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="max-w-2xl">
          <h2 className="font-display text-2xl text-ojo-cream">{t("title")}</h2>
          <p className="mt-2 text-sm text-ojo-cream/70">{t("hint")}</p>
        </div>
        <button
          type="button"
          onClick={toggle}
          disabled={busy !== null}
          data-testid="server-translation-toggle"
          aria-pressed={on}
          className="inline-flex items-center gap-2 rounded-xl bg-ojo-gold px-5 py-2.5 text-sm font-medium text-ojo-charcoal hover:opacity-90 disabled:opacity-60"
        >
          {busy === "engine" ? (
            <Loader2 className="w-4 h-4 animate-spin" aria-hidden />
          ) : (
            <CloudCog className="w-4 h-4" aria-hidden />
          )}
          {on ? t("turn_off") : t("turn_on")}
        </button>
      </div>
      <p className="text-sm text-ojo-cream" data-testid="server-translation-state">
        {on ? t("state_on") : t("state_off")}
      </p>
      {on && (
        <>
          <p className="text-sm text-ojo-cream/80" data-testid="server-translation-queue">
            {t("queue", {
              pending: status.pending,
              failed: status.failed,
              done: status.doneMonth,
            })}
          </p>
          {status.lastError && (
            <p className="text-sm text-ojo-ember" data-testid="server-translation-error">
              {t("last_error", { error: status.lastError })}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              onClick={now}
              disabled={busy !== null}
              className={button}
              data-testid="server-translation-now"
            >
              {busy === "now" ? (
                <Loader2 className="w-4 h-4 animate-spin" aria-hidden />
              ) : (
                <Zap className="w-4 h-4" aria-hidden />
              )}
              {t("now")}
            </button>
            {status.failed > 0 && (
              <button
                type="button"
                onClick={retry}
                disabled={busy !== null}
                className={button}
                data-testid="server-translation-retry"
              >
                <RotateCcw className="w-4 h-4" aria-hidden /> {t("retry")}
              </button>
            )}
          </div>
        </>
      )}
      <p className="text-sm text-ojo-cream/80">
        {t("spend", { spent: usd(status.monthSpent), cap: usd(status.monthCap) })}
      </p>
      <div>
        <div className="flex flex-wrap items-end gap-2">
          <label className="text-xs text-ojo-muted">
            {t("cap_label", { max: usd(TRANSLATION_CAP_MAX_USD) })}
            <input
              {...errors.field("cap")}
              value={cap}
              onChange={(e) => setCap(e.target.value)}
              inputMode="decimal"
              className="input mt-1 w-32"
              data-testid="server-translation-cap"
            />
          </label>
          <button
            type="button"
            onClick={saveCap}
            disabled={busy !== null}
            className={button}
          >
            {t("cap_save")}
          </button>
        </div>
        <FieldMessage message={errors.message("cap")} />
      </div>
    </div>
  );
}
