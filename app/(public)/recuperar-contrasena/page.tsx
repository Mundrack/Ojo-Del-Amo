"use client";

import { useState } from "react";
import Link from "next/link";
import { m } from "framer-motion";
import { useTranslations } from "next-intl";
import { useHydrated } from "@/lib/use-hydrated";
import { createClient } from "@/lib/supabase/client";
import { toast } from "sonner";
import { useFriendlyError } from "@/lib/i18n/use-errors";
import { Loader2, Mail } from "lucide-react";

export default function RecuperarContrasenaPage() {
  const t = useTranslations("auth.recover");
  const friendly = useFriendlyError();
  const [email, setEmail] = useState("");
  const [loading, setLoading] = useState(false);
  // Hasta hidratar, el envío nativo recargaría la página y perdería lo escrito.
  const hydrated = useHydrated();
  const [sent, setSent] = useState(false);

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (!email.trim()) {
      toast.error(t("email_required"));
      return;
    }
    setLoading(true);
    const supabase = createClient();
    const redirectTo =
      typeof window !== "undefined"
        ? `${window.location.origin}/actualizar-contrasena`
        : undefined;
    const { error } = await supabase.auth.resetPasswordForEmail(email.trim(), {
      redirectTo,
    });
    setLoading(false);
    if (error) {
      toast.error(friendly(error));
      return;
    }
    setSent(true);
    toast.success(t("sent_toast"));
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
          <p className="mt-3 text-sm text-ojo-cream/70">{t("subtitle")}</p>

          {sent ? (
            <div className="mt-8 text-center space-y-4">
              <div className="w-14 h-14 mx-auto rounded-full bg-ojo-gold/10 border border-ojo-gold/30 grid place-items-center text-ojo-gold">
                <Mail className="w-6 h-6" />
              </div>
              <p className="text-ojo-cream/80 text-sm">
                {t.rich("sent_text", {
                  email,
                  hl: (chunks) => <span className="text-ojo-gold">{chunks}</span>,
                })}
              </p>
              <Link
                href="/login"
                className="inline-flex mt-4 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-6 py-3 text-sm font-medium"
              >
                {t("back_to_login")}
              </Link>
            </div>
          ) : (
            <form onSubmit={onSubmit} className="mt-7 space-y-3.5">
              <label className="block">
                <span className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block">
                  {t("email")}
                </span>
                <input
                  type="email"
                  required
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  className="input"
                  placeholder={t("email_placeholder")}
                  autoComplete="email"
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
              <div className="text-center text-xs text-ojo-cream/70 pt-2">
                <Link href="/login" className="hover:text-ojo-gold">
                  {t("back_to_login")}
                </Link>
              </div>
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
