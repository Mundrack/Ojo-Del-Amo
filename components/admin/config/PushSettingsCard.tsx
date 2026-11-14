"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { CheckCircle2, CircleAlert, KeyRound, Loader2 } from "lucide-react";
import { toast } from "sonner";
import type { PushStatus } from "@/lib/push-pure";
import { preparePushKeys } from "@/lib/services/push";
import {
  failureMessage,
  setAppSetting,
  type ServiceResult,
} from "@/lib/services/settings";

/** Lo que hace un botón de la tarjeta: preparar las claves o mover el interruptor. */
interface CardAction {
  (): Promise<ServiceResult>;
}

/** Una condición para encender los avisos: lista o pendiente. */
function Condition({ ok, label }: { ok: boolean; label: string }) {
  const Icon = ok ? CheckCircle2 : CircleAlert;
  return (
    <li className="flex items-start gap-2 text-sm text-ojo-cream/85">
      <Icon
        className={`w-4 h-4 mt-0.5 flex-none ${ok ? "text-ojo-ok" : "text-ojo-warn"}`}
        aria-hidden
      />
      {label}
    </li>
  );
}

/**
 * Configuración → Avisos (6.9): los avisos con el teléfono bloqueado. Dice
 * qué falta (las claves y el correo de privacidad del negocio), prepara las
 * claves una sola vez (la Edge Function `push-order`, con la sesión del
 * dueño) y enciende o apaga el interruptor con
 * `set_app_setting('push_notifications')`, que la base valida.
 */
export default function PushSettingsCard({ status }: { status: PushStatus | null }) {
  const t = useTranslations("admin.config.notices.push");
  const router = useRouter();
  const [busy, setBusy] = useState(false);

  async function run(action: CardAction, done: string) {
    setBusy(true);
    const failure = failureMessage(await action());
    setBusy(false);
    if (failure) return toast.error(failure);
    toast.success(done);
    router.refresh();
  }

  if (!status)
    return (
      <p role="alert" className="card-elevated rounded-3xl p-5 text-sm text-ojo-ember">
        {t("load_failed")}
      </p>
    );
  const ready = status.keys && status.contact;
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="push-settings"
    >
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("hint")}</p>
      </div>
      <ul className="space-y-1.5">
        <Condition
          ok={status.keys}
          label={t(status.keys ? "keys_ready" : "keys_missing")}
        />
        <Condition
          ok={status.contact}
          label={t(status.contact ? "contact_ready" : "contact_missing")}
        />
      </ul>
      {!status.keys && (
        <button
          type="button"
          onClick={() => void run(preparePushKeys, t("prepared"))}
          disabled={busy}
          className="h-11 px-5 rounded-full border border-ojo-gold text-ojo-gold hover:bg-ojo-gold/10 text-sm inline-flex items-center gap-2 disabled:opacity-50"
        >
          {busy ? (
            <Loader2 className="w-4 h-4 animate-spin" />
          ) : (
            <KeyRound className="w-4 h-4" />
          )}
          {t("prepare")}
        </button>
      )}
      <label className="flex items-center gap-3 text-sm text-ojo-cream">
        <input
          type="checkbox"
          checked={status.switched}
          disabled={busy || (!status.switched && !ready)}
          onChange={(e) => {
            const on = e.target.checked;
            void run(
              () => setAppSetting("push_notifications", { enabled: on }),
              t(on ? "switched_on" : "switched_off")
            );
          }}
          className="h-5 w-5 accent-ojo-gold"
        />
        {t("switch")}
      </label>
      <p className="text-xs text-ojo-cream/70">{t("policy_note")}</p>
      {status.switched && (
        <p className="text-xs text-ojo-cream/70" data-testid="push-live">
          {t("live", { count: status.live })}
        </p>
      )}
    </section>
  );
}
