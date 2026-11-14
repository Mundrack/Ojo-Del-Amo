"use client";

import Link from "next/link";
import { useLocale, useTranslations } from "next-intl";
import { RefreshCw } from "lucide-react";
import { formatDate } from "@/lib/utils";
import { FACTOR_MIN_AGE_HOURS } from "@/lib/strong-auth-pure";
import type { FactorCheck } from "@/lib/services/strong-auth";

/** Dónde se registra la app autenticadora (MfaEnrollCard, H09). */
const SECURITY_HREF = "/admin/configuracion/seguridad";
const NOTICE = "mt-3 rounded-2xl border p-3 text-sm";

/** Lo que sabe el cuadro de la app de la cuenta: mientras pregunta, `checking`. */
export type FactorState = { status: "checking" } | FactorCheck;

/**
 * El aviso del cuadro de reautenticación según la app de la cuenta (2.5): sin
 * app, lleva a Configuración → Seguridad; recién registrada (menos de 24 horas,
 * revisión SA-1), dice desde cuándo la acepta la base; si no se pudo
 * comprobar (sin red, REAUTH-04), ofrece volver a intentar en vez de decir que
 * no hay app; y si la cuenta tiene más de una app, lo avisa (la base solo
 * acepta la más vieja, y una segunda es lo que dejaría envejecer un intruso
 * con una sesión robada). Con la app en orden no muestra nada.
 */
export default function StrongAuthFactorNotice({
  state,
  onRetry,
}: {
  state: FactorState;
  onRetry: () => void;
}) {
  const t = useTranslations("admin.strong_auth");
  const others = state.status === "ok" || state.status === "too_new" ? state.others : 0;
  return (
    <>
      <MainNotice state={state} onRetry={onRetry} />
      {others > 0 && (
        <p
          role="alert"
          data-testid="strong-auth-extra-factors"
          className={`${NOTICE} border-ojo-warn/50 text-ojo-warn`}
        >
          {t("extra_factors", { count: others + 1 })}{" "}
          <Link href={SECURITY_HREF} className="underline hover:text-ojo-gold">
            {t("go_security")}
          </Link>
        </p>
      )}
    </>
  );
}

/** Lo que dice el cuadro de la app más vieja: falta, es nueva o no se pudo comprobar. */
function MainNotice({ state, onRetry }: { state: FactorState; onRetry: () => void }) {
  const t = useTranslations("admin.strong_auth");
  const locale = useLocale();
  if (state.status === "missing") {
    return (
      <p
        role="alert"
        data-testid="strong-auth-no-factor"
        className={`${NOTICE} border-ojo-warn/50 text-ojo-warn`}
      >
        {t("no_factor")}{" "}
        <Link href={SECURITY_HREF} className="underline hover:text-ojo-gold">
          {t("go_security")}
        </Link>
      </p>
    );
  }
  if (state.status === "too_new") {
    return (
      <p
        role="alert"
        data-testid="strong-auth-factor-too-new"
        className={`${NOTICE} border-ojo-warn/50 text-ojo-warn`}
      >
        {t("factor_too_new", {
          hours: FACTOR_MIN_AGE_HOURS,
          date: formatDate(new Date(state.readyAtMs).toISOString(), locale),
        })}
      </p>
    );
  }
  if (state.status === "error") {
    return (
      <div
        role="alert"
        data-testid="strong-auth-factor-error"
        className={`${NOTICE} flex flex-wrap items-center gap-2 border-ojo-danger/50 text-ojo-danger`}
      >
        <span className="flex-1 min-w-0">{t("factor_error")}</span>
        <button
          type="button"
          onClick={onRetry}
          className="inline-flex items-center gap-1 rounded-full border border-ojo-line px-3 py-1 text-xs text-ojo-cream/85 hover:text-ojo-gold"
        >
          <RefreshCw className="w-3.5 h-3.5" aria-hidden />
          {t("factor_retry")}
        </button>
      </div>
    );
  }
  return null;
}
