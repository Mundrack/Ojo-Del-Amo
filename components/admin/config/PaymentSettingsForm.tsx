"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Save } from "lucide-react";
import { toast } from "sonner";
import {
  failureMessage,
  updatePaymentSettings,
  updatePaymentSettingsStrong,
} from "@/lib/services/settings";
import { needsStrongAuth } from "@/lib/strong-auth-pure";
import { isValidCedulaOrRuc } from "@/lib/validation";
import { useFieldErrors } from "@/lib/use-field-errors";
import StrongAuthDialog from "@/components/admin/StrongAuthDialog";
import ConfigField from "./ConfigField";

export type PaymentFormValues = {
  bank: string;
  account_type: string;
  account_number: string;
  holder_name: string;
  holder_id: string;
  email: string;
  show_holder_id: boolean;
};

type TextKey = Exclude<keyof PaymentFormValues, "show_holder_id">;
const FIELDS: { key: TextKey; required?: boolean; type?: string; max?: number }[] = [
  { key: "bank", required: true, max: 80 },
  { key: "account_type", required: true, max: 40 },
  { key: "account_number", required: true, max: 20 },
  { key: "holder_name", required: true, max: 120 },
  { key: "holder_id", max: 13 },
  { key: "email", type: "email", max: 254 },
];
const ACCOUNT_NUMBER_RE = /^[0-9]{6,20}$/;

/**
 * Configuración → Pagos (H07, DR11): datos para transferencias. La cédula
 * del titular solo se muestra al público si `show_holder_id` está marcado;
 * si la cuenta es personal, conviene dejarlo apagado (minimización). Desde
 * B9.4, el aviso marca el campo que no sirve, va debajo y le da el foco.
 * Desde D56, cambiar el banco, el tipo, el número, el titular o su cédula de
 * una cuenta ya guardada pide la reautenticación fuerte, y desde D97 también
 * guardar la primera: la base responde reauth_required y se abre el cuadro
 * con la contraseña, el código y el motivo.
 */
export default function PaymentSettingsForm({
  initial,
  configured,
}: {
  initial: PaymentFormValues;
  configured: boolean;
}) {
  const t = useTranslations("admin.config.payments");
  const router = useRouter();
  const [v, setV] = useState(initial);
  const [saving, setSaving] = useState(false);
  // Lo que se mandó cuando la base pidió la reautenticación (D56).
  const [pending, setPending] = useState<PaymentFormValues | null>(null);
  const errors = useFieldErrors();

  function done() {
    toast.success(t("saved"));
    router.refresh();
  }

  async function save(e: React.FormEvent) {
    e.preventDefault();
    errors.clear();
    if (!ACCOUNT_NUMBER_RE.test(v.account_number.trim()))
      return errors.show("account_number", t("invalid_account"));
    if (v.holder_id.trim() && !isValidCedulaOrRuc(v.holder_id))
      return errors.show("holder_id", t("invalid_holder_id"));
    setSaving(true);
    const res = await updatePaymentSettings(v);
    setSaving(false);
    if (needsStrongAuth(res.result)) return setPending(v);
    const failure = failureMessage(res);
    if (failure) return toast.error(failure);
    done();
  }

  return (
    <>
      <form onSubmit={save} className="card-elevated rounded-3xl p-5 md:p-6 space-y-4">
        <div>
          <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
          {/* D82 (F-349): sin cuenta la web no ofrece transferencia; se avisa. */}
          {configured ? (
            <p className="mt-1 text-xs text-ojo-cream/70">{t("hint")}</p>
          ) : (
            <p
              role="status"
              className="mt-1 text-xs text-ojo-warn"
              data-testid="payment-account-missing"
            >
              {t("not_configured")}
            </p>
          )}
        </div>
        <div className="grid gap-4 sm:grid-cols-2">
          {FIELDS.map((f) => (
            <ConfigField
              key={f.key}
              id={`pay_${f.key}`}
              label={t(`fields.${f.key}`)}
              required={f.required}
              type={f.type}
              maxLength={f.max}
              value={v[f.key]}
              onChange={(value) => setV((d) => ({ ...d, [f.key]: value }))}
              field={errors.field(f.key)}
              message={errors.message(f.key)}
            />
          ))}
        </div>
        <label className="flex items-start gap-2 text-sm text-ojo-cream/80">
          <input
            type="checkbox"
            checked={v.show_holder_id}
            onChange={(e) => setV((d) => ({ ...d, show_holder_id: e.target.checked }))}
            className="mt-1 accent-ojo-gold"
          />
          <span>
            {t("show_holder_id")}
            <span className="block text-xs text-ojo-cream/65">
              {t("show_holder_id_hint")}
            </span>
          </span>
        </label>
        <button
          type="submit"
          disabled={saving}
          className="inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-6 py-3 text-sm font-medium disabled:opacity-50"
        >
          {saving ? (
            <Loader2 className="w-4 h-4 animate-spin" />
          ) : (
            <Save className="w-4 h-4" />
          )}
          {t("save")}
        </button>
      </form>
      {/* Fuera del formulario: su envío no debe llegar al onSubmit de arriba. */}
      {pending && (
        <StrongAuthDialog
          open
          onClose={() => setPending(null)}
          title={t("strong_title")}
          summary={t("strong_summary")}
          confirmLabel={t("save")}
          run={({ reason, credentials }) =>
            updatePaymentSettingsStrong(pending, reason, credentials)
          }
          onDone={done}
        />
      )}
    </>
  );
}
