"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { ExternalLink, Loader2, Mail } from "lucide-react";
import {
  INTEGRATION_CONSOLES,
  SMTP_DEFAULTS,
  type EmailMode,
  type IntegrationStatus,
} from "@/lib/integrations-pure";
import IntegrationStatusLine from "@/components/admin/config/integrations/IntegrationStatusLine";
import { FIELD, SUBMIT } from "@/components/admin/config/integrations/AiKeyCard";
import { useIntegration } from "@/components/admin/config/integrations/use-integration";

const MODES: EmailMode[] = ["smtp", "resend"];

/**
 * El correo de salida (las facturas a los clientes): el correo propio del
 * dueño por SMTP (Gmail con una contraseña de aplicación) o un dominio
 * propio en Resend. Uno a la vez; al guardar se prueba la conexión.
 */
export default function EmailCard({ status }: { status: IntegrationStatus | null }) {
  const t = useTranslations("admin.config.integrations");
  const { busy, save, check, remove } = useIntegration("email");
  const [mode, setMode] = useState<EmailMode>(status?.config.mode ?? "smtp");

  function submit(form: HTMLFormElement) {
    const d = new FormData(form);
    const field = (name: string) => String(d.get(name) ?? "").trim();
    const config: Record<string, string | number> =
      mode === "smtp"
        ? {
            mode,
            sender: field("sender"),
            host: field("host"),
            port: Number(field("port")),
          }
        : { mode, sender: field("sender") };
    void save(field("secret"), config).then((ok) => ok && form.reset());
  }

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="integration-email"
    >
      <div className="flex flex-wrap items-start gap-3">
        <div className="flex-1 min-w-0">
          <h2 className="font-display text-xl text-ojo-cream">{t("email_title")}</h2>
          <p className="mt-1 text-xs text-ojo-cream/70">{t("email_hint")}</p>
        </div>
        <a
          href={INTEGRATION_CONSOLES[mode]}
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
      <div
        className="flex flex-wrap gap-2"
        role="radiogroup"
        aria-label={t("email_title")}
      >
        {MODES.map((m) => (
          <button
            key={m}
            type="button"
            role="radio"
            aria-checked={mode === m}
            onClick={() => setMode(m)}
            className={`rounded-full border px-3 py-1.5 text-xs ${
              mode === m
                ? "border-ojo-gold text-ojo-gold"
                : "border-ojo-line text-ojo-cream/70 hover:text-ojo-cream"
            }`}
          >
            {t(`mode_${m}`)}
          </button>
        ))}
      </div>
      <form
        key={mode}
        className="grid gap-3 sm:grid-cols-2"
        onSubmit={(ev) => {
          ev.preventDefault();
          submit(ev.currentTarget);
        }}
      >
        <input
          name="sender"
          type="email"
          required
          maxLength={254}
          defaultValue={status?.config.mode === mode ? (status.config.sender ?? "") : ""}
          placeholder={t("sender_label")}
          aria-label={t("sender_label")}
          className={FIELD}
        />
        <input
          name="secret"
          type="password"
          required
          autoComplete="off"
          spellCheck={false}
          placeholder={t(mode === "smtp" ? "app_password_label" : "resend_key_label")}
          aria-label={t(mode === "smtp" ? "app_password_label" : "resend_key_label")}
          className={FIELD}
        />
        {mode === "smtp" && (
          <>
            <input
              name="host"
              required
              defaultValue={status?.config.host ?? SMTP_DEFAULTS.host}
              aria-label={t("host_label")}
              placeholder={t("host_label")}
              className={FIELD}
            />
            <input
              name="port"
              required
              inputMode="numeric"
              defaultValue={String(status?.config.port ?? SMTP_DEFAULTS.port)}
              aria-label={t("port_label")}
              placeholder={t("port_label")}
              className={FIELD}
            />
          </>
        )}
        <p className="sm:col-span-2 text-xs text-ojo-cream/65">
          {t(mode === "smtp" ? "smtp_hint" : "resend_hint")}
        </p>
        <button type="submit" disabled={busy} className={`${SUBMIT} sm:col-span-2`}>
          {busy ? (
            <Loader2 className="h-4 w-4 animate-spin" />
          ) : (
            <Mail className="h-4 w-4" />
          )}
          {t(status ? "replace" : "save")}
        </button>
      </form>
    </section>
  );
}
