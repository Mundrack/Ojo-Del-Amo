"use client";

import { useLocale, useTranslations } from "next-intl";
import { CheckCircle2, Loader2, PlugZap, Trash2, XCircle } from "lucide-react";
import { formatDate } from "@/lib/utils";
import type { IntegrationStatus } from "@/lib/integrations-pure";

const BUTTON =
  "inline-flex items-center gap-1.5 rounded-full border border-ojo-line px-3 py-1.5 text-xs text-ojo-cream/70 disabled:opacity-50";

/**
 * Cómo está una clave: cargada (últimos 4 caracteres), si conectó en la
 * última prueba y por qué no, con «Probar conexión» y «Quitar».
 */
export default function IntegrationStatusLine({
  status,
  busy,
  onCheck,
  onRemove,
}: {
  status: IntegrationStatus | null;
  busy: boolean;
  onCheck: () => void;
  onRemove: () => void;
}) {
  const t = useTranslations("admin.config.integrations");
  const locale = useLocale();
  if (!status) {
    return (
      <p className="text-sm text-ojo-cream/70" data-testid="integration-status">
        {t("status_none")}
      </p>
    );
  }
  return (
    <div className="flex flex-wrap items-start gap-3">
      <div className="flex-1 min-w-0 text-sm" data-testid="integration-status">
        <p
          className={status.check_ok ? "text-ojo-ok" : "text-ojo-ember"}
          data-testid="integration-connection"
        >
          {status.check_ok ? (
            <CheckCircle2 className="mr-1 inline h-4 w-4" />
          ) : (
            <XCircle className="mr-1 inline h-4 w-4" />
          )}
          {t(status.check_ok ? "connected" : "not_connected")}
          {status.check_note && (
            <span className="text-ojo-cream/70"> · {status.check_note}</span>
          )}
        </p>
        <p className="text-xs text-ojo-cream/65">
          {t("status_set", {
            last4: status.last4,
            date: formatDate(status.set_at, locale),
          })}
          {status.config.sender && ` · ${status.config.sender}`}
        </p>
      </div>
      <button
        type="button"
        disabled={busy}
        onClick={onCheck}
        className={`${BUTTON} hover:border-ojo-gold hover:text-ojo-gold`}
      >
        {busy ? (
          <Loader2 className="h-3.5 w-3.5 animate-spin" />
        ) : (
          <PlugZap className="h-3.5 w-3.5" />
        )}
        {t("check")}
      </button>
      <button
        type="button"
        disabled={busy}
        onClick={onRemove}
        className={`${BUTTON} hover:border-ojo-ember hover:text-ojo-ember`}
      >
        <Trash2 className="h-3.5 w-3.5" /> {t("remove")}
      </button>
    </div>
  );
}
