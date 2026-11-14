"use client";

import { useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { KeyRound, Loader2 } from "lucide-react";
import { toast } from "sonner";
import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { PANEL_LOGIN } from "@/lib/login-pure";
import { friendlyError } from "@/lib/errors";
import Logo from "@/components/brand/Logo";

const CODE_LENGTH = 6;

/**
 * Segundo paso del acceso al panel (H09): la sesión entró con contraseña
 * (aal1) y el admin tiene una app registrada, así que se pide el código
 * antes de mostrar cualquier pantalla. Al verificar, Supabase sube la
 * sesión a aal2 y el panel se vuelve a cargar.
 */
export default function MfaChallenge() {
  const t = useTranslations("admin.mfa");
  const router = useRouter();
  const [factorId, setFactorId] = useState<string | null>(null);
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    loadBrowserClient()
      .then((supabase) => supabase.auth.mfa.listFactors())
      .then(({ data }) => {
        const verified = data?.totp.find((f) => f.status === "verified");
        setFactorId(verified?.id ?? null);
      });
  }, []);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    if (!factorId || code.length !== CODE_LENGTH) return;
    setBusy(true);
    const supabase = await loadBrowserClient();
    const { data: challenge, error: challengeError } = await supabase.auth.mfa.challenge({
      factorId,
    });
    if (challengeError || !challenge) {
      setBusy(false);
      return toast.error(friendlyError(challengeError));
    }
    const { error } = await supabase.auth.mfa.verify({
      factorId,
      challengeId: challenge.id,
      code,
    });
    setBusy(false);
    if (error) {
      setCode("");
      return toast.error(t("wrong_code"));
    }
    toast.success(t("verified"));
    router.refresh();
  }

  async function signOut() {
    await (await loadBrowserClient()).auth.signOut();
    router.push(PANEL_LOGIN);
    router.refresh();
  }

  return (
    <div className="min-h-screen grid place-items-center px-5 py-10 bg-ojo-black grain">
      <div className="card-elevated rounded-3xl p-8 md:p-10 w-full max-w-md text-center">
        <Logo variant="stacked" size="md" />
        <p className="mt-8 text-xs tracking-[0.4em] uppercase text-ojo-gold">
          {t("kicker")}
        </p>
        <h1 className="mt-3 font-display text-3xl text-ojo-cream">{t("title")}</h1>
        <p className="mt-2 text-sm text-ojo-cream/70">{t("text")}</p>
        <form onSubmit={submit} className="mt-8 space-y-4">
          <label className="block">
            <span className="sr-only">{t("code_label")}</span>
            <div className="relative">
              <KeyRound className="absolute left-4 top-1/2 -translate-y-1/2 w-4 h-4 text-ojo-muted" />
              <input
                autoFocus
                inputMode="numeric"
                autoComplete="one-time-code"
                pattern="[0-9]*"
                maxLength={CODE_LENGTH}
                value={code}
                onChange={(e) => setCode(e.target.value.replace(/\D/g, ""))}
                placeholder={t("code_placeholder")}
                data-testid="mfa-code"
                className="w-full h-12 pl-11 pr-4 bg-transparent border border-ojo-line rounded-xl text-ojo-cream tracking-[0.4em] text-center focus:outline-none focus:border-ojo-gold"
              />
            </div>
          </label>
          <button
            type="submit"
            disabled={busy || !factorId || code.length !== CODE_LENGTH}
            className="w-full h-12 rounded-xl bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black font-medium transition-all disabled:opacity-50 flex items-center justify-center gap-2"
          >
            {busy && <Loader2 className="w-4 h-4 animate-spin" />}
            {t("submit")}
          </button>
        </form>
        {factorId === null && (
          <p className="mt-4 text-xs text-ojo-ember">{t("no_factor")}</p>
        )}
        <button
          type="button"
          onClick={signOut}
          className="mt-6 text-xs text-ojo-muted hover:text-ojo-gold"
        >
          {t("sign_out")}
        </button>
      </div>
    </div>
  );
}
