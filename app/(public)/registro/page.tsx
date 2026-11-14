"use client";

import { Suspense, useState } from "react";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { m } from "framer-motion";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { Loader2 } from "lucide-react";
import { useHydrated } from "@/lib/use-hydrated";
import { safeInternalPath } from "@/lib/safe-redirect";
import { MIN_PASSWORD_LENGTH } from "@/lib/validation";
import { useFriendlyError } from "@/lib/i18n/use-errors";
import { useRegister } from "@/lib/auth/use-register";
import type { RegisterForm } from "@/lib/auth/register-pure";
import { useModuleEnabled } from "@/lib/order-flow/use-module-enabled";
import ConsentChoices from "@/components/public/ConsentChoices";
import RegisterPending from "@/components/public/register/RegisterPending";

const EMAIL_LIMIT_TOAST_MS = 8000;

export default function RegistroPage() {
  return (
    <Suspense fallback={null}>
      <RegistroInner />
    </Suspense>
  );
}

type TextField = Exclude<keyof RegisterForm, "consent">;

/** Campos de texto del formulario, en orden; cada uno con sus atributos. */
const FIELDS: {
  key: TextField;
  type?: string;
  required?: boolean;
  autoComplete?: string;
  numeric?: boolean;
}[] = [
  { key: "fullName", required: true, autoComplete: "name" },
  { key: "cedula", numeric: true },
  { key: "phone", type: "tel", autoComplete: "tel" },
  { key: "email", type: "email", required: true, autoComplete: "email" },
  { key: "password", type: "password", required: true, autoComplete: "new-password" },
];

/** Clave de `auth.register.*` de cada campo (etiqueta y ejemplo). */
const LABEL: Record<TextField, string> = {
  fullName: "name",
  cedula: "cedula",
  phone: "phone",
  email: "email",
  password: "password",
};

function RegistroInner() {
  const t = useTranslations("auth.register");
  const friendly = useFriendlyError();
  const router = useRouter();
  const params = useSearchParams();
  // Solo rutas internas: evita que ?next=https://otro.sitio saque al usuario de la app
  const next = safeInternalPath(params.get("next"), "/pedido");
  const { form, set, optIns, setOptIn, loading, submit } = useRegister();
  // Hasta hidratar, el envío nativo recargaría la página y perdería lo escrito.
  const hydrated = useHydrated();
  // Casillas opcionales de clientes frecuentes (H16): solo con el módulo encendido.
  const offerOptIns = useModuleEnabled("module_clientes");
  const [pendingConfirm, setPendingConfirm] = useState(false);

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    const outcome = await submit(offerOptIns);
    if (outcome.kind === "invalid") {
      return toast.error(
        outcome.key === "password_short"
          ? t("password_short", { min: MIN_PASSWORD_LENGTH })
          : t(outcome.key)
      );
    }
    if (outcome.kind === "signup_failed") {
      if (outcome.key === "network") return toast.error(friendly(outcome.error));
      return toast.error(t(outcome.key), {
        duration: outcome.key === "email_rate_limited" ? EMAIL_LIMIT_TOAST_MS : undefined,
      });
    }
    if (outcome.kind === "pending_confirm") return setPendingConfirm(true);
    toast.success(t("welcome"));
    router.push(next);
    router.refresh();
  }

  if (pendingConfirm) return <RegisterPending email={form.email} />;

  return (
    <div className="min-h-[80svh] pt-24 md:pt-36 pb-24 flex items-center">
      <m.div
        initial={{ opacity: 0, y: 20 }}
        animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.6 }}
        className="mx-auto w-full max-w-md px-4 md:px-5"
      >
        <div className="card-elevated rounded-3xl p-6 md:p-10">
          <p className="text-[10px] md:text-xs tracking-[0.4em] uppercase text-ojo-gold">
            {t("kicker")}
          </p>
          <h1 className="mt-3 font-display text-3xl md:text-4xl text-ojo-cream">
            {t("title")}
          </h1>
          <p className="mt-3 text-sm text-ojo-cream/70">{t("subtitle")}</p>

          <form onSubmit={onSubmit} className="mt-7 space-y-3.5">
            {FIELDS.map((f) => (
              <label key={f.key} className="block">
                <span className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block">
                  {t(LABEL[f.key])}
                </span>
                <input
                  type={f.type ?? "text"}
                  required={f.required}
                  inputMode={f.numeric ? "numeric" : undefined}
                  maxLength={f.numeric ? 10 : undefined}
                  minLength={f.key === "password" ? MIN_PASSWORD_LENGTH : undefined}
                  autoComplete={f.autoComplete}
                  value={form[f.key]}
                  onChange={(e) => set(f.key, e.target.value)}
                  className="register-input"
                  placeholder={
                    f.key === "password"
                      ? t("password_placeholder", { min: MIN_PASSWORD_LENGTH })
                      : t(`${LABEL[f.key]}_placeholder`)
                  }
                />
              </label>
            ))}
            <label className="flex items-start gap-2.5 text-xs text-ojo-cream/75 cursor-pointer pt-1">
              <input
                type="checkbox"
                checked={form.consent}
                onChange={(e) => set("consent", e.target.checked)}
                className="mt-0.5 accent-ojo-gold w-4 h-4 flex-none"
                data-testid="consent-checkbox"
              />
              <span>
                {t.rich("consent_text", {
                  privacy: (chunks) => (
                    <Link
                      href="/privacidad"
                      target="_blank"
                      className="text-ojo-gold underline"
                    >
                      {chunks}
                    </Link>
                  ),
                  terms: (chunks) => (
                    <Link
                      href="/terminos"
                      target="_blank"
                      className="text-ojo-gold underline"
                    >
                      {chunks}
                    </Link>
                  ),
                })}
              </span>
            </label>
            {offerOptIns && <ConsentChoices value={optIns} onChange={setOptIn} />}
            <button
              type="submit"
              disabled={loading || !hydrated}
              className="w-full h-12 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black font-medium transition-all disabled:opacity-50 flex items-center justify-center gap-2"
            >
              {loading && <Loader2 className="w-4 h-4 animate-spin" />}
              {t("submit")}
            </button>
          </form>

          <div className="mt-6 text-center text-sm text-ojo-cream/70">
            {t("have_account")}{" "}
            <Link
              href={`/login?next=${encodeURIComponent(next)}`}
              className="text-ojo-gold hover:underline"
            >
              {t("sign_in")}
            </Link>
          </div>
        </div>
      </m.div>

      <style jsx>{`
        .register-input {
          width: 100%;
          height: 3rem;
          padding: 0 1rem;
          background: transparent;
          border: 1px solid var(--ojo-line);
          border-radius: 0.75rem;
          color: var(--ojo-cream);
          transition: border 0.2s;
          font-size: 16px;
        }
        .register-input:focus {
          outline: none;
          border-color: var(--ojo-gold);
        }
      `}</style>
    </div>
  );
}
