"use client";

import { useEffect, useState } from "react";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { useFriendlyError } from "@/lib/i18n/use-errors";
import { logError } from "@/lib/log";
import {
  hasAnyConsent,
  type ConsentPurpose,
  type ConsentState,
} from "@/lib/loyalty-pure";
import { useModuleEnabled } from "@/lib/order-flow/use-module-enabled";
import { fetchMyConsents, setMyConsent } from "@/lib/services/loyalty";
import ConsentChoices from "./ConsentChoices";

/**
 * Consentimientos opcionales de la cuenta con sesión (H16), en Mi cuenta y en
 * el checkout: cada casilla da o retira su finalidad al momento con
 * `set_my_consent`. Con `module_clientes` apagado solo aparece si hay algo
 * que retirar (retirar es un derecho y se puede siempre).
 */
export default function LoyaltyConsents({ className = "" }: { className?: string }) {
  const t = useTranslations("loyalty");
  const friendly = useFriendlyError();
  const enabled = useModuleEnabled("module_clientes");
  const [state, setState] = useState<ConsentState | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    let active = true;
    fetchMyConsents().then(({ state: loaded, error }) => {
      if (!active) return;
      if (error) logError("consentimientos", error);
      setState(error ? null : loaded);
    });
    return () => {
      active = false;
    };
  }, []);

  if (!state || (!enabled && !hasAnyConsent(state))) return null;

  async function change(purpose: ConsentPurpose, granted: boolean) {
    // La casilla cambia al tocarla; si la base no lo guarda, vuelve atrás.
    const mark = (value: boolean) =>
      setState((s) => (s ? { ...s, [purpose]: value } : s));
    mark(granted);
    setBusy(true);
    const { result, error } = await setMyConsent(purpose, granted);
    setBusy(false);
    if (error || !result?.ok) {
      mark(!granted);
      const message = result && !result.ok ? result.message : null;
      return toast.error(error ? friendly(error) : (message ?? t("failed")));
    }
    toast.success(t(granted ? "granted" : "withdrawn"));
  }

  return (
    <div className={`rounded-2xl border border-ojo-line/70 p-4 ${className}`}>
      <ConsentChoices
        value={state}
        onChange={change}
        disabled={busy}
        canGrant={enabled}
      />
    </div>
  );
}
