"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { Download, Save, Trash2, Loader2, ShieldCheck } from "lucide-react";
import { toast } from "sonner";
import { useTranslations } from "next-intl";
import {
  acceptPrivacyPolicy,
  deleteMyAccount,
  exportMyData,
  updateMyProfile,
} from "@/lib/services/account";
import { useFriendlyError } from "@/lib/i18n/use-errors";
import { useDate } from "@/lib/i18n/use-format";
import { isValidCedula, isValidPhone } from "@/lib/validation";
import { PRIVACY_VERSION } from "@/lib/legal";
import { deletionNotice } from "@/lib/account-deletion-pure";
import AccountAllergies from "./AccountAllergies";
import LoyaltyConsents from "./LoyaltyConsents";

/** Cuánto se ve el aviso de las facturas que se conservan (F-369). */
const NOTICE_MS = 12_000;

interface AccountProfile {
  id: string;
  full_name: string | null;
  phone: string | null;
  cedula: string | null;
  consent_version: string | null;
  consent_at: string | null;
}

/**
 * "Mi cuenta": rectificación, acceso/portabilidad y eliminación (LOPDP) desde la propia app. Las RPC `export_my_data` y `delete_my_account`
 * ya existían en la base; esta es su interfaz (docs/12 Fase 4).
 */
export default function AccountPanel({ profile }: { profile: AccountProfile }) {
  const t = useTranslations("account");
  const friendly = useFriendlyError();
  const date = useDate();
  const router = useRouter();
  const [name, setName] = useState(profile.full_name ?? "");
  const [phone, setPhone] = useState(profile.phone ?? "");
  const [cedula, setCedula] = useState(profile.cedula ?? "");
  const [busy, setBusy] = useState<"save" | "export" | "delete" | null>(null);
  const acceptedCurrent = profile.consent_version === PRIVACY_VERSION;

  async function save() {
    if (!name.trim()) return toast.error(t("name_required"));
    if (phone.trim() && !isValidPhone(phone)) return toast.error(t("invalid_phone"));
    if (cedula.trim() && !isValidCedula(cedula)) return toast.error(t("invalid_cedula"));
    setBusy("save");
    const { error } = await updateMyProfile(profile.id, {
      full_name: name.trim(),
      phone: phone.trim() || null,
      cedula: cedula.trim() || null,
    });
    setBusy(null);
    if (error) return toast.error(friendly(error));
    toast.success(t("saved"));
    router.refresh();
  }

  async function acceptPolicy() {
    // consent_at lo fija la base (guard_profile): el navegador no decide la fecha.
    const { error } = await acceptPrivacyPolicy(profile.id, PRIVACY_VERSION);
    if (error) return toast.error(friendly(error));
    toast.success(t("consent_saved"));
    router.refresh();
  }

  async function exportData() {
    setBusy("export");
    const { data, error } = await exportMyData();
    setBusy(null);
    if (error || !data) return toast.error(friendly(error));
    const blob = new Blob([JSON.stringify(data, null, 2)], { type: "application/json" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `mis-datos-${new Date().toISOString().slice(0, 10)}.json`;
    a.click();
    URL.revokeObjectURL(url);
    toast.success(t("downloaded"));
  }

  async function deleteAccount() {
    if (!window.confirm(t("delete_confirm"))) return;
    setBusy("delete");
    // Si la base lo borra, el servicio también cierra la sesión.
    const { result, error } = await deleteMyAccount();
    if (error) {
      setBusy(null);
      return toast.error(friendly(error));
    }
    if (!result?.ok) {
      setBusy(null);
      return toast.error(result?.message ?? t("delete_failed"));
    }
    toast.success(t("deleted"));
    // F-369: si quedan facturas, la base lo dice (se conservan 7 años por
    // obligación tributaria); su aviso va tal cual (C7), y dura más para leerlo.
    const notice = deletionNotice(result);
    if (notice) toast.info(notice, { duration: NOTICE_MS });
    router.push("/");
    router.refresh();
  }

  return (
    <section className="card-elevated rounded-3xl p-6 md:p-8 space-y-6">
      <div>
        <p className="text-[10px] md:text-xs tracking-[0.3em] uppercase text-ojo-gold">
          {t("kicker")}
        </p>
        <h2 className="mt-1 font-display text-2xl md:text-3xl text-ojo-cream">
          {t("title")}
        </h2>
      </div>

      <div className="grid gap-3 sm:grid-cols-3">
        <Field label={t("name")}>
          <input
            value={name}
            onChange={(e) => setName(e.target.value)}
            className="input"
          />
        </Field>
        <Field label={t("phone")}>
          <input
            type="tel"
            value={phone}
            onChange={(e) => setPhone(e.target.value)}
            className="input"
          />
        </Field>
        <Field label={t("cedula")}>
          <input
            inputMode="numeric"
            maxLength={10}
            value={cedula}
            onChange={(e) => setCedula(e.target.value)}
            className="input"
          />
        </Field>
      </div>
      <button
        onClick={save}
        disabled={busy !== null}
        className="inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-5 py-2.5 text-sm font-medium disabled:opacity-50"
      >
        {busy === "save" ? (
          <Loader2 className="w-4 h-4 animate-spin" />
        ) : (
          <Save className="w-4 h-4" />
        )}
        {t("save")}
      </button>

      <div className="rounded-2xl border border-ojo-line/70 p-4 text-sm text-ojo-cream/75 flex items-start gap-3">
        <ShieldCheck className="w-4 h-4 text-ojo-ok flex-none mt-0.5" />
        <div className="space-y-2">
          <p>
            {acceptedCurrent && profile.consent_at
              ? t("consent_info", {
                  version: PRIVACY_VERSION,
                  date: date(profile.consent_at),
                })
              : t("consent_missing", { version: PRIVACY_VERSION })}
          </p>
          {!acceptedCurrent && (
            <button onClick={acceptPolicy} className="text-ojo-gold hover:underline">
              {t("consent_accept")}
            </button>
          )}
        </div>
      </div>

      {/* H16: consentimientos opcionales; cada uno se da y se retira aquí. */}
      <LoyaltyConsents />
      {/* 6.5 (B6.3): solo con la opción encendida por el dueño. */}
      <AccountAllergies />

      <div className="grid gap-3 sm:grid-cols-2">
        <div className="rounded-2xl border border-ojo-line p-4">
          <p className="font-display text-lg text-ojo-cream">{t("download")}</p>
          <p className="mt-1 text-xs text-ojo-cream/70">{t("download_hint")}</p>
          <button
            onClick={exportData}
            disabled={busy !== null}
            className="mt-3 inline-flex items-center gap-2 rounded-full border border-ojo-line hover:border-ojo-gold px-4 py-2 text-sm text-ojo-cream/85 disabled:opacity-50"
          >
            {busy === "export" ? (
              <Loader2 className="w-4 h-4 animate-spin" />
            ) : (
              <Download className="w-4 h-4" />
            )}
            {t("download_button")}
          </button>
        </div>
        <div className="rounded-2xl border border-ojo-danger/30 p-4">
          <p className="font-display text-lg text-ojo-cream">{t("delete")}</p>
          <p className="mt-1 text-xs text-ojo-cream/70">{t("delete_hint")}</p>
          <button
            onClick={deleteAccount}
            disabled={busy !== null}
            className="mt-3 inline-flex items-center gap-2 rounded-full border border-ojo-danger/40 hover:bg-ojo-danger/10 px-4 py-2 text-sm text-ojo-danger disabled:opacity-50"
          >
            {busy === "delete" ? (
              <Loader2 className="w-4 h-4 animate-spin" />
            ) : (
              <Trash2 className="w-4 h-4" />
            )}
            {t("delete_button")}
          </button>
        </div>
      </div>

      <style jsx global>{`
        .input {
          width: 100%;
          height: 3rem;
          padding: 0 1rem;
          background: transparent;
          border: 1px solid var(--ojo-line);
          border-radius: 0.75rem;
          color: var(--ojo-cream);
          transition: border 0.2s;
          font-size: 16px;
        }
        .input:focus {
          outline: none;
          border-color: var(--ojo-gold);
        }
      `}</style>
    </section>
  );
}

function Field({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <label className="block">
      <span className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block">
        {label}
      </span>
      {children}
    </label>
  );
}
