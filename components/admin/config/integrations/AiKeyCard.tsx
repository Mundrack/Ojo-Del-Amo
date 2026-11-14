"use client";

import { useTranslations } from "next-intl";
import { ExternalLink, KeyRound, Loader2 } from "lucide-react";
import { INTEGRATION_CONSOLES, type IntegrationStatus } from "@/lib/integrations-pure";
import IntegrationStatusLine from "@/components/admin/config/integrations/IntegrationStatusLine";
import { useIntegration } from "@/components/admin/config/integrations/use-integration";

export const FIELD =
  "h-10 min-w-0 flex-1 rounded-xl border border-ojo-line bg-transparent px-3 text-sm text-ojo-cream focus:border-ojo-gold focus:outline-none";
export const SUBMIT =
  "inline-flex h-10 items-center justify-center gap-2 rounded-full border border-ojo-gold/50 px-4 text-sm text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50";

/**
 * La clave de la IA (Anthropic). Al guardarla se prueba la conexión; si
 * Anthropic la rechaza, no se guarda. Después solo se ven los últimos 4
 * caracteres y la última prueba.
 */
export default function AiKeyCard({ status }: { status: IntegrationStatus | null }) {
  const t = useTranslations("admin.config.integrations");
  const { busy, save, check, remove } = useIntegration("anthropic");

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="integration-anthropic"
    >
      <div className="flex flex-wrap items-start gap-3">
        <div className="flex-1 min-w-0">
          <h2 className="font-display text-xl text-ojo-cream">{t("anthropic_title")}</h2>
          <p className="mt-1 text-xs text-ojo-cream/70">{t("anthropic_hint")}</p>
        </div>
        <a
          href={INTEGRATION_CONSOLES.anthropic}
          target="_blank"
          rel="noopener noreferrer"
          className="inline-flex items-center gap-1 text-xs text-ojo-gold hover:underline"
        >
          {t("open_console")} <ExternalLink className="h-3 w-3" />
        </a>
      </div>
      <IntegrationStatusLine
        status={status}
        busy={busy}
        onCheck={() => void check()}
        onRemove={() => void remove()}
      />
      <form
        className="flex flex-wrap gap-3"
        onSubmit={(ev) => {
          ev.preventDefault();
          const form = ev.currentTarget;
          void save(String(new FormData(form).get("key") ?? "")).then(
            (ok) => ok && form.reset()
          );
        }}
      >
        <input
          name="key"
          type="password"
          required
          autoComplete="off"
          spellCheck={false}
          placeholder={t("key_label")}
          aria-label={t("key_label")}
          className={FIELD}
        />
        <button type="submit" disabled={busy} className={SUBMIT}>
          {busy ? (
            <Loader2 className="h-4 w-4 animate-spin" />
          ) : (
            <KeyRound className="h-4 w-4" />
          )}
          {t(status ? "replace" : "save")}
        </button>
      </form>
    </section>
  );
}
