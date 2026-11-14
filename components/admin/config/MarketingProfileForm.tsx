"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Save } from "lucide-react";
import { toast } from "sonner";
import {
  firstFormError,
  formToPayload,
  type ProfileDishOption,
  type ProfileForm,
  type ProfilePayload,
} from "@/lib/marketing-profile-pure";
import {
  updateMarketingProfile,
  updateMarketingProfileStrong,
} from "@/lib/services/marketing-profile";
import { failureMessage } from "@/lib/services/settings";
import { needsStrongAuth } from "@/lib/strong-auth-pure";
import { useFieldErrors } from "@/lib/use-field-errors";
import type { RpcResult } from "@/lib/types";
import StrongAuthDialog from "@/components/admin/StrongAuthDialog";
import MarketingProfileFields from "./MarketingProfileFields";

/**
 * Configuración → Marketing: el perfil de marca con el que escribe la IA
 * (F-344, D87). El aviso del navegador marca el primer campo que la base
 * rechazaría; la base valida todo, no escribe si nada cambió y, si algo
 * cambió, responde `reauth_required`: se abre el cuadro con la contraseña, el
 * código y el motivo (`StrongAuthDialog`), que queda en la bitácora.
 */
export default function MarketingProfileForm({
  initial,
  dishes,
  empty,
}: {
  initial: ProfileForm;
  dishes: ProfileDishOption[];
  /** El perfil guardado está vacío: la IA recibe la nota «perfil vacío». */
  empty: boolean;
}) {
  const t = useTranslations("admin.config.marketing.profile");
  const router = useRouter();
  const errors = useFieldErrors();
  const [form, setForm] = useState<ProfileForm>(initial);
  const [saving, setSaving] = useState(false);
  const [pending, setPending] = useState<ProfilePayload | null>(null);

  function finish(result: RpcResult | null) {
    const changed = (result as { changed?: unknown } | null)?.changed;
    toast.success(
      t(Array.isArray(changed) && changed.length === 0 ? "unchanged" : "saved")
    );
    router.refresh();
  }

  async function save(e: React.FormEvent) {
    e.preventDefault();
    errors.clear();
    const bad = firstFormError(form);
    if (bad) return errors.show(bad.field, t(bad.key, bad.values));
    const payload = formToPayload(form);
    setSaving(true);
    const res = await updateMarketingProfile(payload);
    setSaving(false);
    if (needsStrongAuth(res.result)) return setPending(payload);
    const failure = failureMessage(res);
    if (failure) return toast.error(failure);
    finish(res.result);
  }

  return (
    <>
      <form
        onSubmit={save}
        className="card-elevated rounded-3xl p-5 md:p-6 space-y-5"
        data-testid="marketing-profile-form"
      >
        <div>
          <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
          <p className="mt-1 text-xs text-ojo-cream/70">{t("hint")}</p>
          {empty && (
            <p
              className="mt-3 rounded-xl border border-ojo-gold/40 bg-ojo-gold/10 p-3 text-xs text-ojo-cream/85"
              data-testid="marketing-profile-empty"
            >
              {t("empty_notice")}
            </p>
          )}
        </div>
        <MarketingProfileFields
          form={form}
          dishes={dishes}
          errors={errors}
          onChange={setForm}
        />
        <button
          type="submit"
          disabled={saving}
          className="inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-6 py-3 text-sm font-medium disabled:opacity-50"
          data-testid="marketing-profile-save"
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
            updateMarketingProfileStrong(pending, reason, credentials)
          }
          onDone={finish}
        />
      )}
    </>
  );
}
