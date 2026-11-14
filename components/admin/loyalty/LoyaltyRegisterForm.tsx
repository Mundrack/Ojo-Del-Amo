"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, UserPlus } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import { registerLoyaltyMember } from "@/lib/services/loyalty";
import ConfigField from "@/components/admin/config/ConfigField";

const EMPTY = { name: "", cedula: "", promotions: false, formSigned: false };

/**
 * Registro en el local (H16): nombre, cédula del programa, promociones
 * (opcional, aparte) y la constancia de que el cliente firmó el formulario,
 * que el local archiva. La base valida la cédula y la guarda como HMAC.
 */
export default function LoyaltyRegisterForm() {
  const t = useTranslations("admin.loyalty");
  const router = useRouter();
  const [v, setV] = useState(EMPTY);
  const [saving, setSaving] = useState(false);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setSaving(true);
    const { result, error } = await registerLoyaltyMember(v);
    setSaving(false);
    if (error) return toast.error(friendlyError(error));
    if (!result?.ok) return toast.error(result?.message ?? t("failed"));
    toast.success(
      t("registered", {
        name: result.member?.name ?? "",
        cedula: result.member?.cedula ?? "",
      })
    );
    setV(EMPTY);
    router.refresh();
  }

  return (
    <form onSubmit={submit} className="card-elevated rounded-3xl p-5 md:p-6 space-y-4">
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("register_title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("register_hint")}</p>
      </div>
      <div className="grid gap-4 sm:grid-cols-2">
        <ConfigField
          id="loyalty-name"
          label={t("name")}
          required
          maxLength={120}
          value={v.name}
          onChange={(name) => setV((d) => ({ ...d, name }))}
        />
        <ConfigField
          id="loyalty-register-cedula"
          label={t("cedula")}
          required
          maxLength={10}
          value={v.cedula}
          onChange={(cedula) => setV((d) => ({ ...d, cedula }))}
          hint={t("cedula_hint")}
        />
      </div>
      <label className="flex items-start gap-2.5 text-xs text-ojo-cream/75 cursor-pointer">
        <input
          type="checkbox"
          checked={v.promotions}
          onChange={(e) => setV((d) => ({ ...d, promotions: e.target.checked }))}
          className="mt-0.5 accent-ojo-gold w-4 h-4 flex-none"
        />
        <span>{t("promotions")}</span>
      </label>
      <label className="flex items-start gap-2.5 text-xs text-ojo-cream/75 cursor-pointer">
        <input
          type="checkbox"
          checked={v.formSigned}
          onChange={(e) => setV((d) => ({ ...d, formSigned: e.target.checked }))}
          className="mt-0.5 accent-ojo-gold w-4 h-4 flex-none"
          data-testid="loyalty-form-signed"
        />
        <span>{t("form_signed")}</span>
      </label>
      <button
        type="submit"
        disabled={saving}
        className="inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-6 py-3 text-sm font-medium disabled:opacity-50"
      >
        {saving ? (
          <Loader2 className="w-4 h-4 animate-spin" />
        ) : (
          <UserPlus className="w-4 h-4" />
        )}
        {t("register")}
      </button>
    </form>
  );
}
