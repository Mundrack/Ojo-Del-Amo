"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { FileKey, Loader2, Trash2 } from "lucide-react";
import { toast } from "sonner";
import { cn, formatDate, formatDateKey } from "@/lib/utils";
import { daysUntil, type SigningCertificate } from "@/lib/sri-pure";
import { removeSigningCertificate, uploadSigningCertificate } from "@/lib/services/sri";
import StrongAuthDialog from "@/components/admin/StrongAuthDialog";

const FIELD =
  "w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";

/** Lee el archivo como base64 (sin el prefijo `data:`). */
function toBase64(file: File): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result).split(",")[1] ?? "");
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(file);
  });
}

/**
 * La firma electrónica (.p12) del SRI (H25, docs/22 §4.3). Se carga desde
 * aquí: la Edge Function la abre, revisa el vencimiento y la guarda en
 * Vault. Después solo se ven sus datos; el archivo y la clave nunca vuelven.
 */
export default function CertificateCard({
  legalEntityId,
  certificate,
  warningDays,
  todayKey,
}: {
  legalEntityId: string;
  certificate: SigningCertificate | null;
  warningDays: number;
  todayKey: string;
}) {
  const t = useTranslations("admin.config.invoicing");
  const locale = useLocale();
  const router = useRouter();
  // F-164 (S15): quitar la firma pide la contraseña, el código y el motivo.
  const [removing, setRemoving] = useState(false);
  const [busy, setBusy] = useState(false);
  const left = certificate ? daysUntil(certificate.expires_on, todayKey) : null;

  async function upload(form: HTMLFormElement) {
    const d = new FormData(form);
    const file = d.get("p12");
    if (!(file instanceof File) || file.size === 0) return toast.error(t("cert_pick"));
    setBusy(true);
    const result = await uploadSigningCertificate({
      legal_entity_id: legalEntityId,
      p12_base64: await toBase64(file),
      password: String(d.get("password") ?? ""),
    });
    setBusy(false);
    form.reset();
    if (!result.ok) {
      return toast.error(
        result.message ??
          t(result.error === "not_deployed" ? "cert_not_deployed" : "cert_failed")
      );
    }
    toast.success(
      t("cert_loaded", { date: formatDateKey(result.expires_on ?? "", locale) })
    );
    if (result.ruc_matches === false) toast.warning(t("cert_ruc_mismatch"));
    router.refresh();
  }

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="sri-certificate"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("cert_title")}</h2>
      {certificate ? (
        <div className="flex flex-wrap items-start gap-3">
          <p
            className={cn(
              "flex-1 text-sm",
              left !== null && left < 0
                ? "text-ojo-ember"
                : left !== null && left <= warningDays
                  ? "text-ojo-gold"
                  : "text-ojo-cream/85"
            )}
            data-testid="cert-status"
          >
            {t(left !== null && left < 0 ? "cert_expired" : "cert_status", {
              date: formatDateKey(certificate.expires_on, locale),
              loaded: formatDate(certificate.loaded_at, locale),
            })}
            {certificate.subject && (
              <span className="block text-xs text-ojo-cream/65">
                {certificate.subject}
              </span>
            )}
          </p>
          <button
            type="button"
            disabled={removing}
            onClick={() => setRemoving(true)}
            className="inline-flex items-center gap-1.5 rounded-full border border-ojo-line px-3 py-1.5 text-xs text-ojo-cream/70 hover:border-ojo-ember hover:text-ojo-ember"
          >
            <Trash2 className="w-3.5 h-3.5" /> {t("cert_remove")}
          </button>
        </div>
      ) : (
        <p className="text-sm text-ojo-cream/70">{t("cert_none")}</p>
      )}
      <form
        className="grid gap-3 sm:grid-cols-3"
        onSubmit={(ev) => {
          ev.preventDefault();
          void upload(ev.currentTarget);
        }}
      >
        <input
          name="p12"
          type="file"
          accept=".p12,.pfx,application/x-pkcs12"
          required
          aria-label={t("cert_file")}
          className="text-xs text-ojo-cream/70 self-center"
        />
        <input
          name="password"
          type="password"
          required
          autoComplete="off"
          placeholder={t("cert_password")}
          aria-label={t("cert_password")}
          className={FIELD}
        />
        <button
          type="submit"
          disabled={busy}
          className="inline-flex items-center justify-center gap-2 h-10 rounded-full border border-ojo-gold/50 text-sm text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50"
        >
          {busy ? (
            <Loader2 className="w-4 h-4 animate-spin" />
          ) : (
            <FileKey className="w-4 h-4" />
          )}
          {t(certificate ? "cert_replace" : "cert_upload")}
        </button>
        <p className="sm:col-span-3 text-xs text-ojo-cream/65">{t("cert_hint")}</p>
      </form>
      {removing && (
        <StrongAuthDialog
          open
          onClose={() => setRemoving(false)}
          title={t("strong_cert_title")}
          summary={t("cert_confirm_remove")}
          confirmLabel={t("cert_remove")}
          danger
          run={({ reason, credentials }) =>
            removeSigningCertificate(legalEntityId, reason, credentials)
          }
          onDone={() => {
            toast.success(t("cert_removed"));
            router.refresh();
          }}
        />
      )}
    </section>
  );
}
