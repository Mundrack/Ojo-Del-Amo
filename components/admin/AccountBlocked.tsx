"use client";

import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Lock } from "lucide-react";
import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { PANEL_LOGIN } from "@/lib/login-pure";

/**
 * Cuenta del personal suspendida o dada de baja (G04). La base ya no le da
 * nada (`staff_permission_ok`) y Auth no la deja volver a entrar; esto solo
 * lo explica a quien aún tenía la sesión abierta.
 */
export default function AccountBlocked() {
  const t = useTranslations("admin.first_login");
  const router = useRouter();

  async function signOut() {
    await (await loadBrowserClient()).auth.signOut();
    router.push(PANEL_LOGIN);
    router.refresh();
  }

  return (
    <div className="min-h-screen grid place-items-center px-5 py-10 bg-ojo-black">
      <div
        className="card-elevated rounded-3xl p-10 text-center max-w-md"
        data-testid="account-blocked"
      >
        <div className="w-14 h-14 mx-auto rounded-2xl bg-ojo-gold/10 border border-ojo-gold/30 grid place-items-center text-ojo-gold">
          <Lock className="w-6 h-6" aria-hidden />
        </div>
        <h1 className="mt-5 font-display text-2xl text-ojo-cream">
          {t("blocked_title")}
        </h1>
        <p className="mt-3 text-sm text-ojo-cream/70">{t("blocked_body")}</p>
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
