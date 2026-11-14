"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Save } from "lucide-react";
import { toast } from "sonner";
import {
  firstProfileFormError,
  profileFormToPayload,
  type CompetitorProfileForm as Form,
} from "@/lib/competitor-profile-pure";
import { saveCompetitorProfile } from "@/lib/services/competitor-profiles";
import { failureMessage } from "@/lib/services/settings";
import { useFieldErrors } from "@/lib/use-field-errors";
import CompetitorProfileFields from "./CompetitorProfileFields";

/**
 * La ficha de una cuenta de la competencia (D87). El aviso del navegador
 * marca el primer campo que la base rechazaría; la base valida todo con
 * `save_competitor_profile` y su `message` se muestra tal cual. Sin
 * reautenticación: la ficha describe al otro, no cambia lo que publica la
 * marca.
 */
export default function CompetitorProfileForm({
  competitorId,
  name,
  initial,
  today,
  onClose,
}: {
  competitorId: string;
  name: string;
  initial: Form;
  /** Hoy en Quito (AAAA-MM-DD): la fecha nunca es posterior. */
  today: string;
  onClose: () => void;
}) {
  const t = useTranslations("admin.competition.profile");
  const router = useRouter();
  const errors = useFieldErrors();
  const [form, setForm] = useState<Form>(initial);
  const [saving, setSaving] = useState(false);

  async function save(e: React.FormEvent) {
    e.preventDefault();
    errors.clear();
    const bad = firstProfileFormError(form, today);
    if (bad) return errors.show(bad.field, t(bad.key, bad.values));
    setSaving(true);
    const res = await saveCompetitorProfile(profileFormToPayload(competitorId, form));
    setSaving(false);
    const failure = failureMessage(res);
    if (failure) return toast.error(failure);
    const changed = (res.result as { changed?: unknown } | null)?.changed;
    toast.success(
      t(Array.isArray(changed) && changed.length === 0 ? "unchanged" : "saved", { name })
    );
    router.refresh();
    onClose();
  }

  return (
    <form
      onSubmit={save}
      className="rounded-2xl border border-ojo-line p-4 md:p-5 space-y-4"
      data-testid="competitor-profile-form"
    >
      <h3 className="font-display text-lg text-ojo-cream">{t("form_title", { name })}</h3>
      <CompetitorProfileFields form={form} errors={errors} onChange={setForm} />
      <div className="flex flex-wrap gap-3">
        <button
          type="submit"
          disabled={saving}
          className="inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-6 py-3 text-sm font-medium disabled:opacity-50"
          data-testid="competitor-profile-save"
        >
          {saving ? (
            <Loader2 className="w-4 h-4 animate-spin" />
          ) : (
            <Save className="w-4 h-4" />
          )}
          {t("save")}
        </button>
        <button
          type="button"
          onClick={onClose}
          className="rounded-full border border-ojo-line hover:border-ojo-gold px-5 py-3 text-sm text-ojo-cream/85"
        >
          {t("cancel")}
        </button>
      </div>
    </form>
  );
}
