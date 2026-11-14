"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { failureMessage } from "@/lib/services/settings";
import {
  checkIntegration,
  removeIntegrationSecret,
  saveIntegration,
  type IntegrationReply,
} from "@/lib/services/integrations";
import type { IntegrationProvider } from "@/lib/integrations-pure";
import { useConfirm } from "@/lib/use-confirm";

/**
 * Guardar, probar y quitar una integración, con el aviso de cómo quedó la
 * conexión. Los mensajes vienen del servidor tal cual (regla de las RPC).
 */
export function useIntegration(provider: IntegrationProvider) {
  const t = useTranslations("admin.config.integrations");
  const router = useRouter();
  const ask = useConfirm();
  const [busy, setBusy] = useState(false);

  function announce(r: IntegrationReply, prefix: string) {
    if (!r.ok) {
      toast.error(r.message ?? t(r.error === "not_deployed" ? "not_deployed" : "failed"));
      return false;
    }
    const text = `${prefix}${r.message ? ` ${r.message}` : ""}`;
    if (r.connected) toast.success(text);
    else toast.warning(text);
    router.refresh();
    return true;
  }

  async function save(value: string, config?: Record<string, string | number>) {
    setBusy(true);
    const r = await saveIntegration(provider, value, config);
    setBusy(false);
    return announce(r, t("saved"));
  }

  async function check() {
    setBusy(true);
    const r = await checkIntegration(provider);
    setBusy(false);
    announce(r, "");
  }

  async function remove() {
    const ok = await ask({
      message: t("confirm_remove"),
      danger: true,
      okLabel: t("remove"),
    });
    if (!ok) return;
    setBusy(true);
    const r = await removeIntegrationSecret(provider);
    setBusy(false);
    const failure = failureMessage(r);
    if (failure) return void toast.error(failure);
    toast.success(t("removed"));
    router.refresh();
  }

  return { busy, save, check, remove };
}
