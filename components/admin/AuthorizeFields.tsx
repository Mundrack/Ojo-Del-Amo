"use client";

import { useId } from "react";
import { useTranslations } from "next-intl";
import { ShieldCheck } from "lucide-react";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import type { AuthorizerCredentials } from "@/lib/services/authorize";
import {
  cleanTotp,
  STRONG_AUTH_WINDOW_MINUTES,
  TOTP_DIGITS,
} from "@/lib/strong-auth-pure";

/** La ayuda debajo de un campo (enlazada con `aria-describedby`). */
const HINT = "mt-1 text-xs text-ojo-cream/65";

/**
 * Quién autoriza (filas 3.4 y 3.5, D-d del bloque 3): el correo (arranca con
 * el de la sesión del panel), la contraseña y, si la cuenta tiene app
 * autenticadora, su código. Solo junta los datos: `withAuthorizer` entra en
 * un cliente aparte (la sesión de esta caja no se toca) y la base decide
 * (`recent_password_auth` y el permiso de quien autoriza). Lo usan los
 * cuadros de revertir un cobro y, desde P4, cancelar cobrado, anular,
 * rehacer, dar cortesía y quitar un plato.
 *
 * Revisión de P2 (P2-09): la caja es compartida y su navegador es el del
 * cajero. Si guardara la contraseña de quien autoriza, cualquiera la
 * autocompletaría después y dejaría de probar que esa persona estaba ahí. Por
 * eso el correo va con `autoComplete="off"`, la contraseña con
 * `"new-password"` (el navegador no rellena ahí una guardada), los dos con un
 * `name` propio y sin gestores de contraseñas (`data-lpignore` de LastPass y
 * `data-1p-ignore` de 1Password), y la ayuda pide no guardarla.
 */
export default function AuthorizeFields({
  value,
  onChange,
  needsCode,
}: {
  value: Required<AuthorizerCredentials>;
  onChange: (next: Required<AuthorizerCredentials>) => void;
  /** La cuenta tiene app: se muestra y se exige el código. */
  needsCode: boolean;
}) {
  const t = useTranslations("admin.orders.authorize");
  const explainId = useId();
  const passwordHintId = useId();
  const codeHintId = useId();
  const set = (patch: Partial<AuthorizerCredentials>) => onChange({ ...value, ...patch });

  return (
    <fieldset
      className="space-y-3 rounded-2xl border border-ojo-line p-3"
      aria-describedby={explainId}
      data-testid="authorize-fields"
    >
      <legend className="px-1 text-xs uppercase tracking-[0.2em] text-ojo-gold">
        {t("legend")}
      </legend>
      <p id={explainId} className="flex gap-2 text-xs text-ojo-cream/70">
        <ShieldCheck className="w-4 h-4 flex-none text-ojo-gold" aria-hidden />
        {t("explain", { minutes: STRONG_AUTH_WINDOW_MINUTES })}
      </p>
      <label className={LABEL}>
        {t("email")}
        <input
          type="email"
          name="authorizer-email"
          value={value.email}
          onChange={(e) => set({ email: e.target.value })}
          autoComplete="off"
          data-lpignore="true"
          data-1p-ignore="true"
          required
          className={FIELD}
        />
      </label>
      <div>
        <label className={LABEL}>
          {t("password")}
          <input
            type="password"
            name="authorizer-password"
            value={value.password}
            onChange={(e) => set({ password: e.target.value })}
            autoComplete="new-password"
            data-lpignore="true"
            data-1p-ignore="true"
            required
            aria-describedby={passwordHintId}
            className={FIELD}
          />
        </label>
        <p id={passwordHintId} className={HINT} data-testid="authorize-no-save">
          {t("no_save")}
        </p>
      </div>
      {needsCode && (
        <div>
          <label className={LABEL}>
            {t("code")}
            <input
              value={value.code}
              onChange={(e) => set({ code: cleanTotp(e.target.value) })}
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
      )}
    </fieldset>
  );
}
