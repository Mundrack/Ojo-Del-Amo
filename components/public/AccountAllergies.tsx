"use client";

import { useEffect, useState } from "react";
import { useTranslations } from "next-intl";
import { Loader2, ShieldAlert } from "lucide-react";
import { toast } from "sonner";
import { ALLERGEN_LABELS } from "@/lib/allergens";
import { useDate } from "@/lib/i18n/use-format";
import { useFriendlyError } from "@/lib/i18n/use-errors";
import { useRejectionMessage } from "@/lib/order-flow/use-rejection-message";
import { NO_ALLERGENS, type MyAllergens } from "@/lib/my-allergens-pure";
import {
  forgetMyAllergens,
  getMyAllergens,
  saveMyAllergens,
} from "@/lib/services/account";
import type { Allergen } from "@/lib/types";
import { cn } from "@/lib/utils";

const ALLERGENS = Object.keys(ALLERGEN_LABELS) as Allergen[];

/**
 * 6.5 (B6.3): «Mis alergias» en Mi cuenta. Solo aparece si el dueño encendió
 * la opción (`get_my_allergens` responde `feature_off` si no); apagada, a quien
 * guardó antes solo le ofrece borrarlas (revocar siempre funciona). Guardar pide la
 * autorización expresa cada vez (es un dato de salud); «Borrar mis alergias»
 * revoca y las borra en el acto. El pedido guiado las abre ya marcadas.
 */
export default function AccountAllergies() {
  const t = useTranslations("account.allergies");
  const ta = useTranslations("allergens");
  const friendly = useFriendlyError();
  const rejectionMessage = useRejectionMessage();
  const date = useDate();
  const [state, setState] = useState<MyAllergens | null>(null);
  const [marked, setMarked] = useState<Allergen[]>([]);
  const [consent, setConsent] = useState(false);
  const [busy, setBusy] = useState<"save" | "forget" | null>(null);

  useEffect(() => {
    let active = true;
    void getMyAllergens().then((r) => {
      if (!active) return;
      setState(r);
      setMarked(r.allergens);
    });
    return () => {
      active = false;
    };
  }, []);

  if (!state || (!state.enabled && !state.savedWhileOff)) return null;

  function toggle(a: Allergen) {
    setMarked((list) => (list.includes(a) ? list.filter((x) => x !== a) : [...list, a]));
  }

  async function save() {
    setBusy("save");
    const { result, error } = await saveMyAllergens(marked, consent);
    setBusy(null);
    if (error || !result?.ok) {
      return void toast.error(
        result && !result.ok
          ? rejectionMessage(result)
          : friendly(error, t("save_failed"))
      );
    }
    setState(await getMyAllergens());
    setConsent(false);
    toast.success(marked.length > 0 ? t("saved") : t("forgotten"));
  }

  async function forget() {
    setBusy("forget");
    const { result, error } = await forgetMyAllergens();
    setBusy(null);
    if (error || !result?.ok) {
      return void toast.error(
        result && !result.ok
          ? rejectionMessage(result)
          : friendly(error, t("save_failed"))
      );
    }
    setMarked([]);
    // Encendido, la sección queda vacía; apagado, ya no hay nada que mostrar.
    setState((current) =>
      current?.enabled ? { ...current, allergens: [], consentedAt: null } : NO_ALLERGENS
    );
    toast.success(t("forgotten"));
  }

  // Apagado, con alergias guardadas de antes: solo borrarlas.
  if (!state.enabled) {
    return (
      <div
        className="rounded-2xl border border-ojo-line p-4 space-y-3"
        data-testid="account-allergies-off"
      >
        <p className="text-sm text-ojo-cream/80">{t("saved_while_off")}</p>
        <button
          type="button"
          onClick={forget}
          disabled={busy !== null}
          className="inline-flex items-center gap-2 rounded-full border border-ojo-danger/50 px-4 py-2 text-sm text-ojo-danger hover:bg-ojo-danger/10 disabled:opacity-50"
          data-testid="account-allergies-forget"
        >
          {busy === "forget" && <Loader2 className="h-4 w-4 animate-spin" aria-hidden />}
          {t("forget")}
        </button>
      </div>
    );
  }

  return (
    <div
      className="rounded-2xl border border-ojo-line p-4 space-y-3"
      data-testid="account-allergies"
    >
      <div className="flex items-start gap-2">
        <ShieldAlert className="mt-0.5 h-5 w-5 flex-none text-ojo-warn" aria-hidden />
        <div>
          <p className="font-display text-lg text-ojo-cream">{t("title")}</p>
          <p className="mt-1 text-xs text-ojo-cream/70">{t("hint")}</p>
        </div>
      </div>
      <div className="flex flex-wrap gap-2">
        {ALLERGENS.map((a) => (
          <button
            key={a}
            type="button"
            onClick={() => toggle(a)}
            aria-pressed={marked.includes(a)}
            className={cn(
              "rounded-full border px-3 py-1.5 text-xs transition",
              marked.includes(a)
                ? "border-ojo-warn bg-ojo-warn/15 text-ojo-warn"
                : "border-ojo-line text-ojo-cream/80 hover:border-ojo-warn/60"
            )}
          >
            {ta(a)}
          </button>
        ))}
      </div>
      {state.consentedAt && (
        <p className="text-xs text-ojo-cream/70">
          {t("since", { date: date(state.consentedAt) })}
        </p>
      )}
      {marked.length > 0 && (
        <label className="flex items-start gap-3 text-xs text-ojo-cream/80">
          <input
            type="checkbox"
            checked={consent}
            onChange={(e) => setConsent(e.target.checked)}
            className="mt-0.5 h-4 w-4 flex-none accent-ojo-gold"
            data-testid="account-allergies-consent"
          />
          <span>{t("consent")}</span>
        </label>
      )}
      <div className="flex flex-wrap gap-2">
        <button
          type="button"
          onClick={save}
          disabled={busy !== null || (marked.length > 0 && !consent)}
          className="inline-flex items-center gap-2 rounded-full bg-ojo-gold px-4 py-2 text-sm font-medium text-ojo-black hover:bg-ojo-gold-soft disabled:opacity-50"
          data-testid="account-allergies-save"
        >
          {busy === "save" && <Loader2 className="h-4 w-4 animate-spin" aria-hidden />}
          {t("save")}
        </button>
        {state.allergens.length > 0 && (
          <button
            type="button"
            onClick={forget}
            disabled={busy !== null}
            className="inline-flex items-center gap-2 rounded-full border border-ojo-danger/50 px-4 py-2 text-sm text-ojo-danger hover:bg-ojo-danger/10 disabled:opacity-50"
            data-testid="account-allergies-forget"
          >
            {busy === "forget" && (
              <Loader2 className="h-4 w-4 animate-spin" aria-hidden />
            )}
            {t("forget")}
          </button>
        )}
      </div>
    </div>
  );
}
