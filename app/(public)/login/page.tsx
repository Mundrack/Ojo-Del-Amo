"use client";

import { Suspense, useState } from "react";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { m } from "framer-motion";
import { useTranslations } from "next-intl";
import { useHydrated } from "@/lib/use-hydrated";
import { createClient } from "@/lib/supabase/client";
import { safeInternalPath } from "@/lib/safe-redirect";
import { INLINE_LINK } from "@/lib/link-styles";
import { loginEmail } from "@/lib/login-pure";
import { errorKey } from "@/lib/errors";
import { useFriendlyError } from "@/lib/i18n/use-errors";
import { toast } from "sonner";
import { Loader2 } from "lucide-react";
import Logo from "@/components/brand/Logo";

export default function LoginPage() {
  return (
    <Suspense fallback={null}>
      <LoginInner />
    </Suspense>
  );
}

function LoginInner() {
  const t = useTranslations("auth.login");
  const friendly = useFriendlyError();
  const router = useRouter();
  const params = useSearchParams();
  // Solo rutas internas: evita que ?next=https://otro.sitio saque al usuario de la app
  const next = safeInternalPath(params.get("next"), "/pedido");

  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [loading, setLoading] = useState(false);
  // Hasta hidratar, el envío nativo recargaría la página y perdería lo escrito.
  const hydrated = useHydrated();

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    setLoading(true);
    const supabase = createClient();

    let err: unknown = null;
    try {
      const res = await supabase.auth.signInWithPassword({
        email: loginEmail(email),
        password,
      });
      err = res.error;
    } catch (netErr) {
      err = netErr;
    }
    setLoading(false);

    if (err) {
      const message = ((err as { message?: string }).message ?? "").toLowerCase();
      const key = errorKey(err);
      if (key === "network" || key === "rate_limited") {
        toast.error(friendly(err));
      } else if (
        message.includes("invalid login") ||
        message.includes("invalid credentials")
      ) {
        toast.error(t("invalid_credentials"));
      } else if (message.includes("email not confirmed")) {
        toast.error(t("email_not_confirmed"));
      } else {
        toast.error(t("failed"));
      }
      return;
    }
    toast.success(t("welcome_back"));
    // El destino lo decide el servidor con el rol (G01): personal al panel.
    router.push(`/ingreso?next=${encodeURIComponent(next)}`);
    router.refresh();
  }

  return (
    <div className="min-h-[80svh] pt-24 md:pt-36 pb-24 flex items-center">
      <m.div
        initial={{ opacity: 0, y: 20 }}
        animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.6 }}
        className="mx-auto w-full max-w-md px-4 md:px-5"
      >
        <div className="card-elevated rounded-3xl p-6 md:p-10">
          {/* El login es el de todos, también el del panel (G01): lleva el emblema. */}
          <Logo variant="mark" size="lg" className="mb-5" />
          <p className="text-[10px] md:text-xs tracking-[0.4em] uppercase text-ojo-gold">
            {t("kicker")}
          </p>
          <h1 className="mt-3 font-display text-3xl md:text-4xl text-ojo-cream">
            {t("title")}
          </h1>
          <p className="mt-3 text-sm text-ojo-cream/70">{t("subtitle")}</p>

          <form onSubmit={onSubmit} className="mt-7 space-y-3.5">
            <Field label={t("email")}>
              <input
                type="text"
                inputMode="email"
                required
                value={email}
                onChange={(e) => setEmail(e.target.value)}
                className="input"
                placeholder={t("email_placeholder")}
                autoComplete="username"
              />
            </Field>
            <Field label={t("password")}>
              <input
                type="password"
                required
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                className="input"
                placeholder="••••••••"
                autoComplete="current-password"
              />
            </Field>
            <div className="flex justify-end">
              <Link
                href="/recuperar-contrasena"
                className="text-xs text-ojo-cream/70 hover:text-ojo-gold"
              >
                {t("forgot")}
              </Link>
            </div>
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
            {t("no_account")}{" "}
            <Link
              href={`/registro?next=${encodeURIComponent(next)}`}
              className={INLINE_LINK}
            >
              {t("create_one")}
            </Link>
          </div>
        </div>
      </m.div>

      <style jsx>{`
        .input {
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
        .input:focus {
          outline: none;
          border-color: var(--ojo-gold);
        }
      `}</style>
    </div>
  );
}

function Field({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <label className="block">
      <span className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block">
        {label}
      </span>
      {children}
    </label>
  );
}
