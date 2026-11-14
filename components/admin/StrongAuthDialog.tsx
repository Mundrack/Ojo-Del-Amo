"use client";

import { useEffect, useId, useState } from "react";
import { useTranslations } from "next-intl";
import { Loader2, ShieldCheck } from "lucide-react";
import Dialog from "@/components/ui/Dialog";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { BUTTON, DANGER, PRIMARY } from "@/components/admin/branches/ui";
import StrongAuthFactorNotice, {
  type FactorState,
} from "@/components/admin/StrongAuthFactorNotice";
import { failureMessage } from "@/lib/services/settings";
import { checkStrongFactor, type StrongRun } from "@/lib/services/strong-auth";
import {
  cleanTotp,
  REASON_MAX,
  REASON_MIN,
  reasonOk,
  STRONG_AUTH_WINDOW_MINUTES,
  TOTP_DIGITS,
  totpOk,
} from "@/lib/strong-auth-pure";
import type { RpcResult } from "@/lib/types";

/** La ayuda debajo de un campo (enlazada con `aria-describedby`). */
const HINT = "mt-1 text-xs text-ojo-cream/65";

export interface StrongAuthDialogProps {
  open: boolean;
  onClose: () => void;
  /** Qué se va a cambiar (el título del cuadro). */
  title: string;
  /** Una línea con lo que pasará, si hace falta. */
  summary?: string;
  /** El botón que confirma dice lo que hace («Pausar», «Guardar la tarifa»…). */
  confirmLabel: string;
  /** false cuando el motivo llega por otro campo (la base legal de la consola). */
  askReason?: boolean;
  /** El motivo con el que arranca el campo (la nota que ya se escribió afuera). */
  initialReason?: string;
  /** false mientras lo de arriba (`children`) no esté listo para mandar. */
  ready?: boolean;
  danger?: boolean;
  /** Reautentica y llama a la base con el motivo y las credenciales. */
  run: StrongRun;
  /** La base respondió ok: quien llama avisa y recarga; el cuadro se cierra. */
  onDone: (result: RpcResult) => void;
  /** Campos propios del cambio (por ejemplo, la hora nueva). */
  children?: React.ReactNode;
}

/**
 * Reautenticación fuerte (fila 2.5): antes de cambiar una automatización o
 * algo que mueve el IVA o un valor legal, pide el motivo, la contraseña y el
 * código de la app autenticadora. La base lo exige igual
 * (`recent_strong_auth`: 5 minutos y la app más vieja de la cuenta, con más
 * de 24 horas): este cuadro solo junta los datos, avisa lo que ya se sabe de
 * la app (`StrongAuthFactorNotice`) y muestra el `message` de la base tal
 * cual. La reautenticación va en un cliente aparte (`withStrongAuth`): si el
 * código falla, la sesión del panel sigue igual. El padre lo monta con `key`
 * (o lo desmonta al cerrar) para que cada apertura empiece limpia.
 */
export default function StrongAuthDialog({
  open,
  onClose,
  title,
  summary,
  confirmLabel,
  askReason = true,
  initialReason = "",
  ready = true,
  danger = false,
  run,
  onDone,
  children,
}: StrongAuthDialogProps) {
  const t = useTranslations("admin.strong_auth");
  const titleId = useId();
  const explainId = useId();
  const reasonHintId = useId();
  const codeHintId = useId();
  const [factor, setFactor] = useState<FactorState>({ status: "checking" });
  const [check, setCheck] = useState(0);
  const [reason, setReason] = useState(initialReason);
  const [password, setPassword] = useState("");
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // Con la app recién registrada se deja intentar: la base decide y lo dice.
  const canSubmit = factor.status === "ok" || factor.status === "too_new";

  useEffect(() => {
    if (!open) return;
    // La respuesta llega después: el estado se fija en la promesa, no en el efecto.
    let active = true;
    checkStrongFactor().then((result) => {
      if (active) setFactor(result);
    });
    return () => {
      active = false;
    };
  }, [open, check]);

  function recheck() {
    setFactor({ status: "checking" });
    setCheck((n) => n + 1);
  }

  async function submit(ev: React.FormEvent) {
    ev.preventDefault();
    if (askReason && !reasonOk(reason)) {
      return setError(t("reason_invalid", { min: REASON_MIN, max: REASON_MAX }));
    }
    if (!password) return setError(t("password_missing"));
    if (!totpOk(code)) return setError(t("code_invalid", { digits: TOTP_DIGITS }));
    setError(null);
    setBusy(true);
    const outcome = await run({ reason: reason.trim(), credentials: { password, code } });
    setBusy(false);
    // Un código ya usado o vencido no sirve para el próximo intento.
    setCode("");
    if ("failure" in outcome) return setError(t(`failure.${outcome.failure}`));
    const failure = failureMessage(outcome.response);
    if (failure || !outcome.response.result)
      return setError(failure ?? t("failure.network"));
    onDone(outcome.response.result);
    onClose();
  }

  return (
    <Dialog
      open={open}
      onClose={onClose}
      labelledBy={titleId}
      describedBy={explainId}
      variant="dialog"
      panelClassName="w-full max-w-md max-h-[90vh] overflow-y-auto bg-ojo-charcoal border border-ojo-line rounded-3xl p-5 md:p-6"
    >
      <h2 id={titleId} className="font-display text-xl text-ojo-cream">
        {title}
      </h2>
      {summary && <p className="mt-1 text-sm text-ojo-cream/80">{summary}</p>}
      <p id={explainId} className="mt-2 flex gap-2 text-xs text-ojo-cream/70">
        <ShieldCheck className="w-4 h-4 flex-none text-ojo-gold" aria-hidden />
        {t("explain", { minutes: STRONG_AUTH_WINDOW_MINUTES })}
      </p>
      <StrongAuthFactorNotice state={factor} onRetry={recheck} />
      <form
        className="mt-4 space-y-3"
        data-testid="strong-auth-form"
        data-factor={factor.status}
        onSubmit={(ev) => void submit(ev)}
      >
        {children}
        {askReason && (
          <div>
            <label className={LABEL}>
              {t("reason")}
              <textarea
                value={reason}
                onChange={(e) => setReason(e.target.value)}
                maxLength={REASON_MAX}
                rows={2}
                required
                aria-describedby={reasonHintId}
                className={`${FIELD} h-auto py-2`}
              />
            </label>
            <p id={reasonHintId} className={HINT}>
              {t("reason_hint")}
            </p>
          </div>
        )}
        <label className={LABEL}>
          {t("password")}
          <input
            type="password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            autoComplete="current-password"
            required
            className={FIELD}
          />
        </label>
        <div>
          <label className={LABEL}>
            {t("code")}
            <input
              value={code}
              onChange={(e) => setCode(cleanTotp(e.target.value))}
              inputMode="numeric"
              autoComplete="one-time-code"
              pattern="[0-9]*"
              maxLength={TOTP_DIGITS}
              required
              aria-describedby={codeHintId}
              className={`${FIELD} tracking-[0.4em] text-center`}
            />
          </label>
          <p id={codeHintId} className={HINT}>
            {t("code_hint", { digits: TOTP_DIGITS })}
          </p>
        </div>
        {error && (
          <p
            role="alert"
            className="text-sm text-ojo-danger"
            data-testid="strong-auth-error"
          >
            {error}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2 border-t border-ojo-line/60 pt-4">
          <button type="button" onClick={onClose} className={BUTTON}>
            {t("cancel")}
          </button>
          <button
            type="submit"
            disabled={busy || !ready || !canSubmit}
            data-testid="strong-auth-submit"
            className={danger ? DANGER : PRIMARY}
          >
            {(busy || factor.status === "checking") && (
              <Loader2 className="w-4 h-4 animate-spin" aria-hidden />
            )}
            {confirmLabel}
          </button>
        </div>
      </form>
    </Dialog>
  );
}
