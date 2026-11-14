"use client";

import { useTranslations } from "next-intl";
import { ExternalLink, KeyRound, Loader2 } from "lucide-react";
import { INTEGRATION_CONSOLES, type IntegrationStatus } from "@/lib/integrations-pure";
import IntegrationStatusLine from "@/components/admin/config/integrations/IntegrationStatusLine";
import { FIELD, SUBMIT } from "@/components/admin/config/integrations/AiKeyCard";
import { useIntegration } from "@/components/admin/config/integrations/use-integration";

/**
 * Las claves de las fuentes oficiales (H24): la clave de la API de YouTube
 * y el token de Meta con el ID de la cuenta de Instagram de negocio; desde
 * 3b, el token de PayPhone con el Store ID de la tienda; desde B8.5, la clave
 * de Google AI (Gemini), en Configuración → IA. Al guardar se prueba
 * la conexión; después solo se ven los últimos 4 caracteres y la última
 * prueba.
 */
export default function SourceKeyCard({
  provider,
  status,
}: {
  provider: "youtube" | "meta" | "payphone" | "google";
  status: IntegrationStatus | null;
}) {
  const t = useTranslations("admin.config.integrations");
  const { busy, save, check, remove } = useIntegration(provider);
  // Meta pide el ID de la cuenta de Instagram; PayPhone, el Store ID de la tienda.
  const idField =
    provider === "meta" ? "ig_user_id" : provider === "payphone" ? "store_id" : null;

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid={`integration-${provider}`}
    >
      <div className="flex flex-wrap items-start gap-3">
        <div className="flex-1 min-w-0">
          <h2 className="font-display text-xl text-ojo-cream">
            {t(`${provider}_title`)}
          </h2>
          <p className="mt-1 text-xs text-ojo-cream/70">{t(`${provider}_hint`)}</p>
        </div>
        <a
          href={INTEGRATION_CONSOLES[provider]}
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
          const d = new FormData(form);
          const config: Record<string, string> = idField
            ? { [idField]: String(d.get(idField) ?? "").trim() }
            : {};
          void save(String(d.get("key") ?? ""), config).then((ok) => ok && form.reset());
        }}
      >
        {idField && (
          <input
            name={idField}
            required
            inputMode={idField === "ig_user_id" ? "numeric" : "text"}
            autoComplete="off"
            defaultValue={status?.config[idField] ?? ""}
            placeholder={t(`${idField}_label`)}
            aria-label={t(`${idField}_label`)}
            className={FIELD}
          />
        )}
        <input
          name="key"
          type="password"
          required
          autoComplete="off"
          spellCheck={false}
          placeholder={t(idField ? "token_label" : "key_label")}
          aria-label={t(idField ? "token_label" : "key_label")}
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
