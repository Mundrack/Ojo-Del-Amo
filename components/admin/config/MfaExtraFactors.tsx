"use client";

import { useLocale, useTranslations } from "next-intl";
import { AlertTriangle, Trash2 } from "lucide-react";
import { formatDate } from "@/lib/utils";

/** Una app verificada que no es la más vieja de la cuenta. */
export interface ExtraFactor {
  id: string;
  created_at: string;
}

/**
 * Las otras apps autenticadoras de la cuenta (revisión de 2.5): el panel
 * registra una sola, y la reautenticación fuerte solo acepta la más vieja.
 * Una segunda es justo lo que registraría un intruso con una sesión robada
 * para dejarla envejecer 24 horas: aquí se ve con su fecha y se quita.
 * Quien la quita confirma antes (lo hace `MfaEnrollCard` con `useConfirm`).
 */
export default function MfaExtraFactors({
  factors,
  disabled,
  onRemove,
}: {
  factors: ExtraFactor[];
  disabled: boolean;
  onRemove: (factor: ExtraFactor) => void;
}) {
  const t = useTranslations("admin.config.security");
  const locale = useLocale();
  if (factors.length === 0) return null;
  return (
    <div
      role="alert"
      data-testid="mfa-extra-factors"
      className="mt-4 rounded-2xl border border-ojo-warn/50 p-3 text-sm text-ojo-warn"
    >
      <p className="flex items-center gap-2 font-medium">
        <AlertTriangle className="w-4 h-4 flex-none" aria-hidden />
        {t("extra_title")}
      </p>
      <p className="mt-1 text-xs">{t("extra_hint")}</p>
      <ul className="mt-2 space-y-2">
        {factors.map((f) => (
          <li
            key={f.id}
            className="flex flex-wrap items-center gap-2 text-xs text-ojo-cream/80"
          >
            <span className="flex-1 min-w-0">
              {t("extra_item", { date: formatDate(f.created_at, locale) })}
            </span>
            <button
              type="button"
              disabled={disabled}
              onClick={() => onRemove(f)}
              className="inline-flex items-center gap-1 rounded-full border border-ojo-danger/40 px-3 py-1 text-ojo-danger hover:bg-ojo-danger/10 disabled:opacity-50"
            >
              <Trash2 className="w-3.5 h-3.5" aria-hidden />
              {t("extra_remove")}
            </button>
          </li>
        ))}
      </ul>
    </div>
  );
}
