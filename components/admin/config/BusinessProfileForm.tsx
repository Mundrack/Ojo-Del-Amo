"use client";

import { useState } from "react";
import dynamic from "next/dynamic";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Save } from "lucide-react";
import { toast } from "sonner";
import type { Json } from "@/lib/database.types";
import {
  failureMessage,
  updateBusinessProfile,
  updateBusinessProfileStrong,
} from "@/lib/services/settings";
import { needsStrongAuth } from "@/lib/strong-auth-pure";
import StrongAuthDialog from "@/components/admin/StrongAuthDialog";
import {
  invalidHourPart,
  isValidBusinessPhone,
  type BusinessHour,
} from "@/lib/business-pure";
import { useFieldErrors } from "@/lib/use-field-errors";
import { isValidRuc } from "@/lib/validation";
import { revalidateBusiness } from "@/app/actions/business";
import BusinessHoursFields, { type HourValue } from "./BusinessHoursFields";
import ConfigField from "./ConfigField";

// MapLibre pesa: el mapa del pin del local se descarga solo en esta pantalla.
const StorePinMap = dynamic(() => import("./StorePinMap"), {
  ssr: false,
  loading: () => (
    <div className="sm:col-span-2 h-56 rounded-xl border border-ojo-line animate-pulse" />
  ),
});

export interface BusinessFormValues {
  trade_name: string;
  legal_name: string;
  ruc: string;
  address_line1: string;
  neighborhood: string;
  city: string;
  region: string;
  country: string;
  country_code: string;
  /** Siempre tres casillas; las vacías no se envían. */
  phones: string[];
  whatsapp: string;
  privacy_email: string;
  founded_year: string;
  facebook_url: string;
  instagram_url: string;
  lat: string;
  lng: string;
  hours_confirmed: boolean;
  hours: HourValue[];
}

type TextKey = Exclude<keyof BusinessFormValues, "phones" | "hours" | "hours_confirmed">;

/** `hint`: el campo lleva debajo su pista (`hints.<campo>`). */
const TEXT_FIELDS: {
  key: TextKey;
  required?: boolean;
  type?: string;
  max?: number;
  hint?: boolean;
}[] = [
  { key: "trade_name", required: true, max: 120 },
  // Revisión del 3-nov (g8): la web decía «Responsable: Persona Natural».
  { key: "legal_name", max: 160, hint: true },
  { key: "ruc", max: 13 },
  { key: "address_line1", required: true, max: 200 },
  { key: "neighborhood", max: 80 },
  { key: "city", required: true, max: 80 },
  { key: "region", max: 80 },
  { key: "country", required: true, max: 80 },
  { key: "country_code", required: true, max: 2 },
  { key: "whatsapp", type: "tel", max: 30 },
  { key: "privacy_email", type: "email", max: 254 },
  { key: "founded_year", type: "number" },
  { key: "facebook_url", type: "url", max: 300 },
  { key: "instagram_url", type: "url", max: 300 },
  { key: "lat", type: "number" },
  { key: "lng", type: "number" },
];

/**
 * Configuración → Negocio (H07). Aviso inmediato en el navegador y la misma
 * regla en `update_business_profile` (regla B12): la base decide. Desde
 * B9.4, el aviso marca el campo que no sirve, va debajo y le da el foco.
 * Desde F-164 (S15), cambiar el RUC o la razón social (los del emisor) pide
 * la reautenticación fuerte: la base responde reauth_required y se abre el
 * cuadro con el motivo.
 */
export default function BusinessProfileForm({
  initial,
}: {
  initial: BusinessFormValues;
}) {
  const t = useTranslations("admin.config.business");
  const router = useRouter();
  const [v, setV] = useState<BusinessFormValues>(initial);
  const [saving, setSaving] = useState(false);
  const [pending, setPending] = useState<{ [key: string]: Json } | null>(null);
  const errors = useFieldErrors();

  const set = (key: TextKey, value: string) => setV((d) => ({ ...d, [key]: value }));

  async function save(e: React.FormEvent) {
    e.preventDefault();
    errors.clear();
    const phones = v.phones.map((p) => p.trim()).filter(Boolean);
    // Se marca el primer teléfono que no sirve; si no hay ninguno, el primero.
    const badPhone =
      phones.length === 0
        ? 0
        : v.phones.findIndex((p) => p.trim() !== "" && !isValidBusinessPhone(p.trim()));
    if (badPhone >= 0) return errors.show(`phone_${badPhone}`, t("invalid_phone"));
    if (v.whatsapp.trim() && !isValidBusinessPhone(v.whatsapp)) {
      return errors.show("whatsapp", t("invalid_phone"));
    }
    if (v.ruc.trim() && !isValidRuc(v.ruc)) return errors.show("ruc", t("invalid_ruc"));
    const hours: BusinessHour[] = v.hours.map((h) => ({
      weekday: h.weekday,
      closed: h.closed,
      opens: h.opens || null,
      closes: h.closes || null,
    }));
    const badHour = hours.find((h) => invalidHourPart(h) !== null);
    if (badHour) {
      const part = invalidHourPart(badHour);
      return errors.show(`hours_${badHour.weekday}_${part}`, t("invalid_hours"));
    }

    setSaving(true);
    const payload = {
      ...v,
      phones,
      hours: hours.map((h) => ({ ...h, opens: h.opens ?? "", closes: h.closes ?? "" })),
    };
    const res = await updateBusinessProfile(payload);
    if (needsStrongAuth(res.result)) {
      setSaving(false);
      return setPending(payload);
    }
    const failure = failureMessage(res);
    if (failure) {
      setSaving(false);
      return toast.error(failure);
    }
    await finish();
  }

  async function finish() {
    await revalidateBusiness();
    setSaving(false);
    toast.success(t("saved"));
    router.refresh();
  }

  return (
    <>
      <form onSubmit={save} className="space-y-6">
        <section className="card-elevated rounded-3xl p-5 md:p-6">
          <h2 className="font-display text-xl text-ojo-cream">{t("identity_title")}</h2>
          <p className="mt-1 text-xs text-ojo-cream/70">{t("identity_hint")}</p>
          <div className="mt-4 grid gap-4 sm:grid-cols-2">
            {TEXT_FIELDS.slice(0, 9).map((f) => (
              <ConfigField
                key={f.key}
                id={f.key}
                label={t(`fields.${f.key}`)}
                required={f.required}
                type={f.type}
                maxLength={f.max}
                hint={f.hint ? t(`hints.${f.key}`) : undefined}
                value={v[f.key]}
                onChange={(value) => set(f.key, value)}
                field={errors.field(f.key)}
                message={errors.message(f.key)}
              />
            ))}
          </div>
        </section>

        <section className="card-elevated rounded-3xl p-5 md:p-6">
          <h2 className="font-display text-xl text-ojo-cream">{t("contact_title")}</h2>
          <p className="mt-1 text-xs text-ojo-cream/70">{t("contact_hint")}</p>
          <div className="mt-4 grid gap-4 sm:grid-cols-2">
            {v.phones.map((phone, i) => (
              <ConfigField
                key={i}
                id={`phone_${i}`}
                label={t("fields.phone_n", { n: i + 1 })}
                type="tel"
                required={i === 0}
                maxLength={30}
                value={phone}
                field={errors.field(`phone_${i}`)}
                message={errors.message(`phone_${i}`)}
                onChange={(value) =>
                  setV((d) => ({
                    ...d,
                    phones: d.phones.map((p, j) => (j === i ? value : p)),
                  }))
                }
              />
            ))}
            {TEXT_FIELDS.slice(9).map((f) => (
              <ConfigField
                key={f.key}
                id={f.key}
                label={t(`fields.${f.key}`)}
                type={f.type}
                maxLength={f.max}
                value={v[f.key]}
                onChange={(value) => set(f.key, value)}
                field={errors.field(f.key)}
                message={errors.message(f.key)}
              />
            ))}
            <StorePinMap
              lat={v.lat}
              lng={v.lng}
              onChange={(lat, lng) => setV((d) => ({ ...d, lat, lng }))}
            />
          </div>
        </section>

        <BusinessHoursFields
          hours={v.hours}
          confirmed={v.hours_confirmed}
          onChange={(hours) => setV((d) => ({ ...d, hours }))}
          onConfirmedChange={(hours_confirmed) =>
            setV((d) => ({ ...d, hours_confirmed }))
          }
          errors={errors}
        />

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
            updateBusinessProfileStrong(pending, reason, credentials)
          }
          onDone={() => void finish()}
        />
      )}
    </>
  );
}
