"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { KeyRound, Loader2 } from "lucide-react";
import { toast } from "sonner";
import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { PANEL_LOGIN } from "@/lib/login-pure";
import { staffAccount } from "@/lib/services/staff-accounts";
import { staffFailure } from "@/components/admin/staff/staff-failure";
import Logo from "@/components/brand/Logo";

const FIELD =
  "w-full h-12 px-4 bg-transparent border border-ojo-line rounded-xl text-ojo-cream focus:outline-none focus:border-ojo-gold";
/** El mismo mínimo que la Edge Function y Auth. */
const MIN_LENGTH = 10;
const MAX_LENGTH = 72;

/**
 * Primer ingreso del personal (G04): con la contraseña temporal, el panel no
 * se abre hasta elegir una propia. La base tampoco da permisos mientras
 * tanto (`staff_permission_ok`), y el cambio pasa por la Edge Function, que
 * es la única que baja la marca. Auth cierra las sesiones de la cuenta al
 * cambiar la contraseña, así que después se vuelve a entrar con la nueva.
 */
export default function FirstPasswordScreen() {
  const t = useTranslations("admin.first_login");
  const ts = useTranslations("admin.management.staff_accounts");
  const router = useRouter();
  const [busy, setBusy] = useState(false);

  async function submit(form: HTMLFormElement) {
    const d = new FormData(form);
    const password = String(d.get("password") ?? "");
    if (password !== String(d.get("confirm") ?? "")) return toast.error(t("mismatch"));
    setBusy(true);
    const supabase = await loadBrowserClient();
    const email = (await supabase.auth.getSession()).data.session?.user.email ?? "";
    const result = await staffAccount("first_password", { password });
    if (!result.ok) {
      setBusy(false);
      return toast.error(staffFailure(result, ts));
    }
    const { error } = await supabase.auth.signInWithPassword({ email, password });
    setBusy(false);
    if (error) {
      // La contraseña ya cambió: si volver a entrar falla, se entra a mano.
      router.push(PANEL_LOGIN);
      return router.refresh();
    }
    toast.success(t("done"));
    router.push("/admin");
    router.refresh();
  }

  async function signOut() {
    await (await loadBrowserClient()).auth.signOut();
    router.push(PANEL_LOGIN);
    router.refresh();
  }

  return (
    <div className="min-h-screen grid place-items-center px-5 py-10 bg-ojo-black grain">
      <div
        className="card-elevated rounded-3xl p-8 md:p-10 w-full max-w-md text-center"
        data-testid="first-password"
      >
        <Logo variant="stacked" size="md" />
        <p className="mt-8 text-xs tracking-[0.4em] uppercase text-ojo-gold">
          {t("kicker")}
        </p>
        <h1 className="mt-3 font-display text-3xl text-ojo-cream">{t("title")}</h1>
        <p className="mt-2 text-sm text-ojo-cream/70">{t("text", { min: MIN_LENGTH })}</p>
        <form
          className="mt-8 space-y-3"
          onSubmit={(ev) => {
            ev.preventDefault();
            void submit(ev.currentTarget);
          }}
        >
          <input
            name="password"
            type="password"
            required
            minLength={MIN_LENGTH}
            maxLength={MAX_LENGTH}
            autoComplete="new-password"
            placeholder={t("password")}
            aria-label={t("password")}
            className={FIELD}
          />
          <input
            name="confirm"
            type="password"
            required
            minLength={MIN_LENGTH}
            maxLength={MAX_LENGTH}
            autoComplete="new-password"
            placeholder={t("confirm")}
            aria-label={t("confirm")}
            className={FIELD}
          />
          <button
            type="submit"
            disabled={busy}
            className="w-full h-12 rounded-xl bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black font-medium transition-all disabled:opacity-50 flex items-center justify-center gap-2"
          >
            {busy ? (
              <Loader2 className="w-4 h-4 animate-spin" />
            ) : (
              <KeyRound className="w-4 h-4" />
            )}
            {t("submit")}
          </button>
        </form>
        <button
          type="button"
          onClick={() => void signOut()}
          className="mt-6 text-xs text-ojo-muted hover:text-ojo-gold"
        >
          {t("sign_out")}
        </button>
      </div>
    </div>
  );
}
