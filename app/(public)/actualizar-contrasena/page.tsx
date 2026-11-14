"use client";

import { useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { m } from "framer-motion";
import { useTranslations } from "next-intl";
import { useHydrated } from "@/lib/use-hydrated";
import { createClient } from "@/lib/supabase/client";
import { MIN_PASSWORD_LENGTH } from "@/lib/validation";
import { toast } from "sonner";
import { useFriendlyError } from "@/lib/i18n/use-errors";
import { Loader2 } from "lucide-react";
import Link from "next/link";

/** Tiempo máximo esperando a que Supabase abra la sesión del enlace. */
const VERIFY_TIMEOUT_MS = 8000;

export default function ActualizarContrasenaPage() {
  const t = useTranslations("auth.update");
  const friendly = useFriendlyError();
  const router = useRouter();
  const [password, setPassword] = useState("");
  const [confirm, setConfirm] = useState("");
  const [loading, setLoading] = useState(false);
  // Hasta hidratar, el envío nativo recargaría la página y perdería lo escrito.
  const hydrated = useHydrated();
  const [ready, setReady] = useState(false);
  // Supabase devuelve `#error_code=otp_expired` cuando el enlace venció o ya
  // se usó; sin sesión tras VERIFY_TIMEOUT_MS tampoco hay enlace válido
  // (hallazgo rutas-errores-6 de docs/26).
  const [linkInvalid, setLinkInvalid] = useState(false);

  // Al llegar al link, Supabase completa la sesión via URL.
  useEffect(() => {
    const supabase = createClient();
    supabase.auth.getSession().then(({ data }) => {
      setReady(!!data.session);
      // Sin sesión y con `#error_code=…` en la URL, el enlace no sirve.
      if (!data.session && /[#&?]error(_code)?=/.test(window.location.hash)) {
        setLinkInvalid(true);
      }
    });
    const { data: sub } = supabase.auth.onAuthStateChange((_evt, session) => {
      setReady(!!session);
    });
    const timer = window.setTimeout(() => {
      setReady((r) => {
        if (!r) setLinkInvalid(true);
        return r;
      });
    }, VERIFY_TIMEOUT_MS);
    return () => {
      sub.subscription.unsubscribe();
      window.clearTimeout(timer);
    };
  }, []);

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (password.length < MIN_PASSWORD_LENGTH) {
      toast.error(t("password_short", { min: MIN_PASSWORD_LENGTH }));
      return;
    }
    if (password !== confirm) {
      toast.error(t("mismatch"));
      return;
    }
    setLoading(true);
    const supabase = createClient();
    const { error } = await supabase.auth.updateUser({ password });
    setLoading(false);
    if (error) {
      toast.error(friendly(error));
      return;
    }
    toast.success(t("updated"));
    router.push("/pedido");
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
          <p className="text-[10px] md:text-xs tracking-[0.4em] uppercase text-ojo-gold">
            {t("kicker")}
          </p>
          <h1 className="mt-3 font-display text-3xl md:text-4xl text-ojo-cream">
            {t("title")}
          </h1>

          {!ready && linkInvalid ? (
            <div className="mt-6" role="alert">
              <p className="text-sm text-ojo-cream/70">{t("link_invalid")}</p>
              <Link
                href="/recuperar-contrasena"
                className="mt-5 inline-flex rounded-full bg-ojo-gold text-ojo-black px-6 py-3 text-sm font-medium hover:bg-ojo-gold-soft"
              >
                {t("request_new")}
              </Link>
            </div>
          ) : !ready ? (
            <p className="mt-6 text-sm text-ojo-cream/70">{t("verifying")}</p>
          ) : (
            <form onSubmit={onSubmit} className="mt-7 space-y-3.5">
              <label className="block">
                <span className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block">
                  {t("new_password")}
                </span>
                <input
                  type="password"
                  required
                  minLength={MIN_PASSWORD_LENGTH}
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  className="input"
                  autoComplete="new-password"
                />
              </label>
              <label className="block">
                <span className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block">
                  {t("confirm_password")}
                </span>
                <input
                  type="password"
                  required
                  minLength={MIN_PASSWORD_LENGTH}
                  value={confirm}
                  onChange={(e) => setConfirm(e.target.value)}
                  className="input"
                  autoComplete="new-password"
                />
              </label>
              <button
                type="submit"
                disabled={loading || !hydrated}
                className="w-full h-12 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black font-medium transition-all disabled:opacity-50 flex items-center justify-center gap-2"
              >
                {loading && <Loader2 className="w-4 h-4 animate-spin" />}
                {t("submit")}
              </button>
            </form>
          )}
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
